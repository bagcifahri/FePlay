import AVFoundation
import Foundation
import Observation
import SwiftUI

struct SavedItem: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    /// Diskteki özgün ad; hiç değişmez.
    let fileName: String
    let size: Int64
    let addedAt: Date
    /// Kullanıcının gördüğü ve değiştirebildiği ad.
    var title: String
    var duration: Double?
    /// `nil` ise dosya ana listededir.
    var folderID: UUID?

    init(id: UUID = UUID(), fileName: String, size: Int64, addedAt: Date = .now, title: String? = nil, duration: Double? = nil) {
        self.id = id
        self.fileName = fileName
        self.size = size
        self.addedAt = addedAt
        self.title = title ?? (fileName as NSString).deletingPathExtension
        self.duration = duration
    }

    var kind: MediaItem.Kind { MediaItem.Kind(fileExtension: (fileName as NSString).pathExtension) }
    var fingerprint: String { MediaItem.fingerprint(fileName: fileName, size: size) }
}

struct SavedFolder: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
}

enum SavedSort: String, CaseIterable, Identifiable {
    case manual, name, newest

    var id: Self { self }
    var title: String {
        switch self {
        case .manual: "Kendi sıram"
        case .name: "Ada göre"
        case .newest: "En yeni eklenen"
        }
    }
}

/// Kullanıcının "Kaydedilenlere ekle" dediği dosyalar, klasörleri ve sırası.
@MainActor
@Observable
final class LibraryStore {
    enum MoveStep { case up, down, top }

    private struct Contents: Codable {
        var items: [SavedItem]
        var folders: [SavedFolder]
    }

    nonisolated static let sortKey = "kaydedilenler-sirasi"

    /// Kullanıcının kendi sırasıyla bütün dosyalar.
    private(set) var items: [SavedItem] = []
    private(set) var folders: [SavedFolder] = []
    var sort: SavedSort { didSet { defaults.set(sort.rawValue, forKey: Self.sortKey) } }
    var errorMessage: String?
    /// Kopyalanması süren dosyalar.
    private var saving: Set<String> = []
    /// Adı ve boyutu kayıtlı bir dosyayla aynı olsa da içeriği farklı çıkan dosyalar.
    private var different: Set<URL> = []

    @ObservationIgnored private let files: LibraryFiles
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let listFile: URL

    nonisolated static var defaultDirectory: URL { .applicationSupportDirectory.appending(path: "Kaydedilenler", directoryHint: .isDirectory) }

    init(directory: URL = LibraryStore.defaultDirectory, defaults: UserDefaults = .standard) {
        files = LibraryFiles(directory: directory)
        self.defaults = defaults
        listFile = directory.appending(path: "liste.json")
        sort = defaults.string(forKey: Self.sortKey).flatMap { SavedSort(rawValue: $0) } ?? .manual
        load()
    }

    // MARK: Okuma

    func url(for item: SavedItem) -> URL { files.url(item.id, item.fileName) }
    func mediaItem(for item: SavedItem) -> MediaItem { MediaItem(url: url(for: item), title: item.title, isListed: true) }
    func folder(_ id: UUID?) -> SavedFolder? { folders.first { $0.id == id } }
    func isSaved(_ item: MediaItem) -> Bool { isSaved(item.fingerprint, at: item.url) }
    func isSaved(_ fingerprint: String, at url: URL? = nil) -> Bool {
        if let url, different.contains(url) { return false }
        return items.contains { $0.fingerprint == fingerprint }
    }
    func isSaving(_ fingerprint: String) -> Bool { saving.contains(fingerprint) }
    func count(in folderID: UUID) -> Int { items.count(where: { $0.folderID == folderID }) }

    /// Ekranda görünecek dosyalar. Ana listede arama, klasörlerin içine de bakar.
    func visible(in folderID: UUID?, search: String = "") -> [SavedItem] {
        let query = search.trimmingCharacters(in: .whitespaces)
        let matches = items.filter { item in
            if query.isEmpty { return item.folderID == folderID }
            return (folderID == nil || item.folderID == folderID) && item.title.localizedStandardContains(query)
        }
        return switch sort {
        case .manual: matches
        case .name: matches.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .newest: matches.sorted { $0.addedAt > $1.addedAt }
        }
    }

    // MARK: Ekleme

    /// Kayıtlı görünen dosyanın içeriğine de bakar. Aynı ad ve boyutta başka bir dosya kayıtlı sanılmasın.
    func verify(_ fingerprint: String, at url: URL) async {
        let candidates = items.filter { $0.fingerprint == fingerprint }
        guard let size = candidates.first?.size else { return }
        let saved = candidates.map { self.url(for: $0) }
        guard !saved.contains(url) else { return }
        let isSame = await Task.detached {
            // Okunamayan dosyanın farklı olduğu söylenemez.
            saved.contains { $0.hasSameContents(as: url, size: size) ?? true }
        }.value
        if isSame { different.remove(url) } else { different.insert(url) }
    }

    /// Dosyanın kopyasını saklar. Zaten kayıtlıysa bir şey yapmaz.
    func save(_ item: MediaItem, duration: Double? = nil) async {
        await verify(item.fingerprint, at: item.url)
        guard !isSaved(item), saving.insert(item.fingerprint).inserted else { return }
        let background = BackgroundTime()
        defer {
            saving.remove(item.fingerprint)
            background.end()
        }
        let id = UUID()
        do {
            let size = try await Task.detached(priority: .userInitiated) { [files] in
                try files.add(copying: item.url, id: id)
            }.value
            var saved = SavedItem(id: id, fileName: item.url.lastPathComponent, size: size, title: item.title, duration: duration)
            if duration == nil { saved.duration = await Self.duration(of: url(for: saved)) }
            items.append(saved)
            different.remove(item.url)
            persist()
            Announcer.say("Kaydedilenlere eklendi")
        } catch {
            errorMessage = "\(item.title) kaydedilemedi. \(error.localizedDescription)"
        }
    }

    /// Süresi bilinmeyen dosyaları tamamlar.
    func loadMissingDurations() async {
        var didChange = false
        for item in items where item.duration == nil {
            guard
                let duration = await Self.duration(of: url(for: item)),
                let index = items.firstIndex(where: { $0.id == item.id })
            else { continue }
            items[index].duration = duration
            didChange = true
        }
        if didChange { persist() }
    }

    private static func duration(of url: URL) async -> Double? {
        guard let duration = try? await AVURLAsset(url: url).load(.duration), duration.isNumeric else { return nil }
        return duration.seconds
    }

    // MARK: Düzenleme

    /// Boş ad kabul edilmez; eski ad kalır.
    func rename(_ id: UUID, to name: String) {
        guard let name = Self.cleaned(name), let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].title = name
        persist()
    }

    /// Silinemeyen dosya listede kalır.
    func delete(_ ids: Set<UUID>) {
        var failure: String?
        items.removeAll { item in
            guard ids.contains(item.id) else { return false }
            do {
                try files.remove(item.id)
                return true
            } catch {
                failure = "\(item.title) silinemedi. \(error.localizedDescription)"
                return false
            }
        }
        persist()
        if let failure { errorMessage = failure }
    }

    /// Ekrandaki sıra, taşımadan sonra kullanıcının kendi sırası olur.
    func move(_ visible: [SavedItem], from source: IndexSet, to destination: Int) {
        var order = visible.map(\.id)
        order.move(fromOffsets: source, toOffset: destination)
        let current = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var next = order.compactMap { current[$0] }.makeIterator()
        let moved = Set(order)
        // Başka klasörlerdeki dosyaların yeri değişmez.
        items = items.map { moved.contains($0.id) ? next.next() ?? $0 : $0 }
        if sort != .manual { sort = .manual }
        persist()
    }

    /// Dosyanın yeni sırasını döner; taşınacak yer yoksa `nil`.
    @discardableResult
    func move(_ id: UUID, _ step: MoveStep, in visible: [SavedItem]) -> Int? {
        guard let index = visible.firstIndex(where: { $0.id == id }) else { return nil }
        let target = switch step {
        case .up: index - 1
        case .down: index + 1
        case .top: 0
        }
        guard target != index, visible.indices.contains(target) else { return nil }
        move(visible, from: IndexSet(integer: index), to: target > index ? target + 1 : target)
        return target
    }

    /// Dosyaları görünen adlarıyla paylaşmaya hazırlar.
    func prepareForSharing(_ items: [SavedItem]) async -> [URL]? {
        do {
            return try await Task.detached(priority: .userInitiated) { [files] in
                try files.prepareForSharing(items)
            }.value
        } catch {
            errorMessage = "Paylaşma hazırlanamadı. \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: Klasörler

    @discardableResult
    func addFolder(_ name: String) -> SavedFolder? {
        guard let name = Self.cleaned(name), isFree(name) else { return nil }
        let folder = SavedFolder(id: UUID(), name: name)
        folders.append(folder)
        sortFolders()
        persist()
        return folder
    }

    func renameFolder(_ id: UUID, to name: String) {
        guard
            let name = Self.cleaned(name), isFree(name, except: id),
            let index = folders.firstIndex(where: { $0.id == id })
        else { return }
        folders[index].name = name
        sortFolders()
        persist()
    }

    func folder(named name: String) -> SavedFolder? {
        folders.first { $0.name.localizedCaseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame }
    }

    /// Aynı adlı iki klasör, VoiceOver'da birbirinden ayırt edilemez.
    private func isFree(_ name: String, except id: UUID? = nil) -> Bool {
        guard let existing = folder(named: name), existing.id != id else { return true }
        errorMessage = "\(existing.name) adında bir klasör zaten var."
        return false
    }

    /// Klasörü siler; içindeki dosyalar ana listeye döner.
    func deleteFolder(_ id: UUID) {
        for index in items.indices where items[index].folderID == id { items[index].folderID = nil }
        folders.removeAll { $0.id == id }
        persist()
    }

    func put(_ ids: Set<UUID>, in folderID: UUID?) {
        for index in items.indices where ids.contains(items[index].id) { items[index].folderID = folderID }
        persist()
    }

    private func sortFolders() {
        folders.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Disk

    private func load() {
        LibraryFiles.removeSharedCopies()
        if files.removePartialCopies() {
            errorMessage = "Son kaydetme işlemi yarıda kaldı. Kaydettiğin dosya listede yoksa yeniden kaydet."
        }
        if FileManager.default.fileExists(atPath: listFile.path(percentEncoded: false)) {
            do {
                let contents = try JSONDecoder().decode(Contents.self, from: Data(contentsOf: listFile))
                items = contents.items
                folders = contents.folders
            } catch {
                // Okunamayan liste atılmaz, kenara konur. Dosyalar aşağıda diskten yeniden bulunur.
                let backup = listFile.deletingLastPathComponent().appending(path: "liste-bozuk.json")
                try? FileManager.default.removeItem(at: backup)
                try? FileManager.default.moveItem(at: listFile, to: backup)
                errorMessage = "Kaydedilenler listesi okunamadı. Dosyaların duruyor, ama adları, sırası ve klasörleri sıfırlandı."
                NSLog("FePlay: Kaydedilenler listesi okunamadı: %@", String(describing: error))
            }
        }
        items.removeAll { !files.exists($0) }
        items += files.unlisted(known: Set(items.map(\.id)))
        let known = Set(folders.map(\.id))
        for index in items.indices {
            if let folderID = items[index].folderID, !known.contains(folderID) { items[index].folderID = nil }
        }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(Contents(items: items, folders: folders)).write(to: listFile, options: .atomic)
        } catch {
            errorMessage = "Kaydedilenler listesi yazılamadı. \(error.localizedDescription)"
        }
    }

    /// Paylaşırken dosya adı da olacağı için uzunluğu sınırlıdır.
    private static func cleaned(_ name: String) -> String? {
        var name = name.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        while name.utf8.count > 200 { name.removeLast() }
        return name.isEmpty ? nil : name
    }
}
