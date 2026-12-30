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
    /// Kitabın adında kaybolmuş Türkçe harf olup olmadığına bakıldı mı?
    var isTitleChecked: Bool?
    /// 0.14.0'a kadar bozulabilen ada yeniden bakıldı mı?
    var isTitleRechecked: Bool?
    /// `nil` ise dosya ana listededir.
    var folderID: UUID?

    init(id: UUID = UUID(), fileName: String, size: Int64, addedAt: Date = .now, title: String? = nil, duration: Double? = nil) {
        self.id = id
        self.fileName = fileName
        self.size = size
        self.addedAt = addedAt
        self.title = (title ?? (fileName as NSString).deletingPathExtension).withWholeLetters
        self.duration = duration
    }

    var kind: MediaItem.Kind { MediaItem.Kind(fileExtension: (fileName as NSString).pathExtension) }
    var fingerprint: String { MediaItem.fingerprint(fileName: fileName, size: size) }
    /// Dosyanın adıyla duran, Türkçe harfi olmayan ve daha bakılmamış ya da eski sürümde yanlış düzeltilmiş olabilecek kitap.
    var needsTitleCheck: Bool {
        guard kind == .book, isTitleRechecked != true else { return false }
        if isTitleChecked == true { return BookTitle.needsRecheck(title, original: originalTitle) }
        return title == originalTitle && BookTitle.needsRepair(title)
    }
    var originalTitle: String { (fileName as NSString).deletingPathExtension }

    /// Kitabın yazısına bakılarak düzeltilmiş ad.
    func checkedTitle(from book: Book) async -> String {
        let (title, original, isChecked) = (title, originalTitle, isTitleChecked == true)
        return await Task.detached {
            isChecked ? BookTitle.rechecked(title, original: original, from: book) : BookTitle.repaired(title, from: book) ?? title
        }.value
    }
}

struct SavedFolder: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    /// 0.9.0'dan önceki kayıtlarda yok; `isLocked` kullanılır.
    var locked: Bool?

    var isLocked: Bool {
        get { locked == true }
        set { locked = newValue ? true : nil }
    }
}

enum SavedSort: String, Codable, CaseIterable, Identifiable {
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
    enum MoveStep {
        case up, down, top

        /// Yeni sıra; taşınacak yer yoksa `nil`.
        func target(from index: Int, count: Int) -> Int? {
            let target = switch self {
            case .up: index - 1
            case .down: index + 1
            case .top: 0
            }
            return target != index && (0..<count).contains(target) ? target : nil
        }
    }

    private struct VisibleQuery: Equatable {
        let folderID: UUID?
        let search: String
        let sort: SavedSort
        let hidden: Set<UUID>
    }

    private struct Contents: Codable {
        var items: [SavedItem]
        var folders: [SavedFolder]
    }

    nonisolated static let sortKey = "kaydedilenler-sirasi"

    /// Kullanıcının kendi sırasıyla bütün dosyalar.
    private(set) var items: [SavedItem] = [] {
        didSet {
            fingerprints = nil
            lastVisible = nil
        }
    }
    private(set) var folders: [SavedFolder] = []
    var sort: SavedSort { didSet { defaults.set(sort.rawValue, forKey: Self.sortKey) } }
    var errorMessage: String?
    /// Kopyalanması süren dosyalar.
    private var saving: Set<String> = []
    /// Adı ve boyutu kayıtlı bir dosyayla aynı olsa da içeriği farklı çıkan dosyalar.
    private var different: Set<URL> = []

    // Büyük kitaplıkta her satır için bütün liste taranmasın diye; liste değişince yeniden kurulur.
    @ObservationIgnored private var fingerprints: Set<String>?
    @ObservationIgnored private var lastVisible: (query: VisibleQuery, items: [SavedItem])?

    @ObservationIgnored let files: LibraryFiles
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
    func mediaItem(for item: SavedItem) -> MediaItem { MediaItem(url: url(for: item), title: item.title, size: item.size, isListed: true) }
    /// Adres, Kaydedilenler'deki bir kopyayı mı gösteriyor?
    func contains(_ url: URL) -> Bool { items.contains { self.url(for: $0) == url } }
    func folder(_ id: UUID?) -> SavedFolder? { folders.first { $0.id == id } }
    func isSaved(_ item: MediaItem) -> Bool { isSaved(item.fingerprint, at: item.url) }
    func isSaved(_ fingerprint: String, at url: URL? = nil) -> Bool {
        if let url, different.contains(url) { return false }
        // Hazır küme kullanılsa da ekran, listenin değiştiğini izlemeli.
        let items = items
        if fingerprints == nil { fingerprints = Set(items.map(\.fingerprint)) }
        return fingerprints?.contains(fingerprint) == true
    }
    func isSaving(_ fingerprint: String) -> Bool { saving.contains(fingerprint) }
    func count(in folderID: UUID) -> Int { items.count(where: { $0.folderID == folderID }) }

    var lockedFolders: Set<UUID> { Set(folders.filter(\.isLocked).map(\.id)) }

    /// Ekranda görünecek dosyalar. Ana listede arama, `hidden` dışındaki klasörlerin içine de bakar.
    func visible(in folderID: UUID?, search: String = "", hiding hidden: Set<UUID> = []) -> [SavedItem] {
        let query = search.trimmingCharacters(in: .whitespaces)
        let items = items
        let key = VisibleQuery(folderID: folderID, search: query, sort: sort, hidden: hidden)
        if let lastVisible, lastVisible.query == key { return lastVisible.items }
        let matches = items.filter { item in
            if query.isEmpty { return item.folderID == folderID }
            if let id = item.folderID, hidden.contains(id) { return false }
            return (folderID == nil || item.folderID == folderID) && item.title.matches(search: query)
        }
        let visible = switch sort {
        case .manual: matches
        case .name: matches.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .newest: matches.sorted { $0.addedAt > $1.addedAt }
        }
        lastVisible = (key, visible)
        return visible
    }

    // MARK: Ekleme

    /// Kayıtlı görünen dosyanın içeriğine de bakar. Aynı ad ve boyutta başka bir dosya kayıtlı sanılmasın.
    /// Dosya kayıtlıysa kaydının kimliğini döner.
    @discardableResult
    func verify(_ fingerprint: String, at url: URL) async -> UUID? {
        let candidates = items.filter { $0.fingerprint == fingerprint }.map { (id: $0.id, url: self.url(for: $0), size: $0.size) }
        guard !candidates.isEmpty else { return nil }
        if let same = candidates.first(where: { $0.url == url }) { return same.id }
        let id = await Task.detached {
            // Okunamayan dosyanın farklı olduğu söylenemez.
            candidates.first { $0.url.hasSameContents(as: url, size: $0.size) ?? true }?.id
        }.value
        if id != nil { different.remove(url) } else { different.insert(url) }
        return id
    }

    /// Dosyanın kopyasını saklar. Zaten kayıtlıysa bir şey yapmaz. Kaydın kimliğini, kaydedilemediyse `nil` döner.
    /// `quietly`: duyuru yapmaz ve süreyi beklemez; süre sonra `loadMissingDurations` ile tamamlanır.
    @discardableResult
    func save(_ item: MediaItem, duration: Double? = nil, quietly: Bool = false) async -> UUID? {
        if let id = await verify(item.fingerprint, at: item.url), items.contains(where: { $0.id == id }) { return id }
        guard !isSaved(item), saving.insert(item.fingerprint).inserted else { return nil }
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
            if duration == nil, !quietly { saved = await Self.inspected(saved, at: url(for: saved)) }
            items.append(saved)
            different.remove(item.url)
            persist()
            if !quietly { Announcer.say("Kaydedilenlere eklendi") }
            return id
        } catch {
            errorMessage = "\(item.title) kaydedilemedi. \(error.localizedDescription)"
            return nil
        }
    }

    /// Süresi bilinmeyen dosyaları ve adına bakılmamış kitapları tamamlar.
    func loadMissingDurations() async {
        var didChange = false
        for item in items where item.duration == nil || item.needsTitleCheck {
            let inspected = await Self.inspected(item, at: url(for: item))
            guard inspected != item, let index = items.firstIndex(where: { $0.id == item.id }) else { continue }
            items[index].duration = inspected.duration
            items[index].isTitleChecked = inspected.isTitleChecked
            items[index].isTitleRechecked = inspected.isTitleRechecked
            // Bu sırada kullanıcı adı değiştirmiş olabilir.
            if items[index].title == item.title { items[index].title = inspected.title }
            didChange = true
        }
        if didChange { persist() }
    }

    /// Dosyanın içinden öğrenilenlerle: süresi, kitapsa düzeltilmiş adı.
    private static func inspected(_ item: SavedItem, at url: URL) async -> SavedItem {
        var item = item
        guard item.kind == .book else {
            let duration = await MediaProbe.duration(of: url)
            if let duration, duration > 0 { item.duration = duration }
            return item
        }
        guard let book = try? await BookReader.read(url) else { return item }
        item.duration = book.duration
        if item.needsTitleCheck {
            item.title = await item.checkedTitle(from: book)
            item.isTitleChecked = true
            item.isTitleRechecked = true
        }
        return item
    }

    /// Kullanıcının kendi verdiği ada dokunmaz; o zaman `false` döner.
    func repairTitle(_ id: UUID, to title: String) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].needsTitleCheck else { return false }
        items[index].title = title
        items[index].isTitleChecked = true
        items[index].isTitleRechecked = true
        persist()
        return true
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
        guard
            let index = visible.firstIndex(where: { $0.id == id }),
            let target = step.target(from: index, count: visible.count)
        else { return nil }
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

    func setLocked(_ isLocked: Bool, folder id: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].isLocked = isLocked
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
        setFolder(nil) { $0.folderID == id }
        folders.removeAll { $0.id == id }
        persist()
    }

    func put(_ ids: Set<UUID>, in folderID: UUID?) {
        setFolder(folderID) { ids.contains($0.id) }
        persist()
    }

    private func setFolder(_ folderID: UUID?, where isIncluded: (SavedItem) -> Bool) {
        items = items.map { item in
            guard isIncluded(item) else { return item }
            var item = item
            item.folderID = folderID
            return item
        }
    }

    private func sortFolders() {
        folders.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Yedek

    /// Yedekteki dosyalardan burada olmayanları ekler. Zaten kayıtlı olanlar yedekteki adını ve klasörünü alır;
    /// ama burada adı değiştirilmiş ya da klasöre konmuşsa o korunur. `directory` yoksa yedekte dosya yoktur.
    /// `ids`, yedekteki kimliklerin buradaki karşılığıdır.
    func restore(
        _ backup: [SavedItem], folders backupFolders: [SavedFolder], from directory: URL?,
        progress: (Int, Int) -> Void
    ) async -> (report: BackupManager.Report, ids: [UUID: UUID]) {
        var report = BackupManager.Report()
        var ids: [UUID: UUID] = [:]
        var folderIDs: [UUID: UUID] = [:]
        for folder in backupFolders {
            // Klasörün adı yedekten sonra değişmiş olabilir; aynı kimlik iki kez eklenmemeli.
            if let existing = self.folder(folder.id) ?? self.folder(named: folder.name) {
                folderIDs[folder.id] = existing.id
                // Kilitli klasörün dosyaları kilitsiz bir klasöre düşmesin.
                if folder.isLocked { setLocked(true, folder: existing.id) }
            } else {
                folders.append(folder)
                folderIDs[folder.id] = folder.id
            }
        }
        sortFolders()

        for (index, item) in backup.enumerated() {
            progress(index + 1, backup.count)
            // Ad yedekten gelir; başka bir klasörü gösteremez.
            guard LibraryFiles.isPlainName(item.fileName) else {
                report.missing += 1
                continue
            }
            let title = Self.cleaned(item.title)
            let folderID = item.folderID.flatMap { folderIDs[$0] }
            let source = directory.map { LibraryFiles(directory: $0).url(item.id, item.fileName) }
            if let id = await match(item, at: source) {
                guard let index = items.firstIndex(where: { $0.id == id }) else { continue }
                ids[item.id] = id
                var existing = items[index]
                if let title, existing.title == existing.originalTitle { existing.title = title }
                if existing.folderID == nil { existing.folderID = folderID }
                if existing != items[index] { items[index] = existing }
                continue
            }
            guard let source else {
                report.missing += 1
                continue
            }
            let id = items.contains { $0.id == item.id } ? UUID() : item.id
            do {
                let size = try await Task.detached(priority: .userInitiated) { [files] in
                    try files.add(copying: source, id: id)
                }.value
                var added = SavedItem(
                    id: id, fileName: item.fileName, size: size, addedAt: item.addedAt, title: title, duration: item.duration
                )
                added.folderID = folderID
                items.append(added)
                ids[item.id] = id
                // İş yarıda kesilirse eklenenlerin adı ve klasörü kaybolmasın.
                persist()
                report.added += 1
            } catch {
                NSLog("FePlay: yedekteki dosya eklenemedi: %@", String(describing: error))
                report.missing += 1
            }
        }
        persist()
        return (report, ids)
    }

    /// Yedekteki dosyanın buradaki karşılığı. Yedekte dosyanın kendisi yoksa ad ve boyut yeterli sayılır.
    private func match(_ item: SavedItem, at source: URL?) async -> UUID? {
        let candidates = items.filter { $0.fingerprint == item.fingerprint }.map { (id: $0.id, url: url(for: $0)) }
        guard !candidates.isEmpty, let source else { return candidates.first?.id }
        return await Task.detached {
            candidates.first { $0.url.hasSameContents(as: source, size: item.size) ?? true }?.id
        }.value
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
                items = contents.items.map { item in
                    var item = item
                    item.title = item.title.withWholeLetters
                    return item
                }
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
        setFolder(nil) { $0.folderID.map { !known.contains($0) } ?? false }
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
    nonisolated static func cleaned(_ name: String) -> String? {
        var name = name.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        while name.utf8.count > 200 { name.removeLast() }
        return name.isEmpty ? nil : name
    }
}
