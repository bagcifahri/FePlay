import Foundation
import Observation
import SwiftUI

/// Kaydedilenler'deki dosyalardan, kendi sırasıyla. Bir dosya birden çok listede bulunabilir.
struct Playlist: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var itemIDs: [UUID]
    /// 0.9.0'dan önceki kayıtlarda yok; `isLocked` kullanılır.
    var locked: Bool?

    init(id: UUID = UUID(), name: String, itemIDs: [UUID] = [], isLocked: Bool = false) {
        self.id = id
        self.name = name
        self.itemIDs = itemIDs
        self.isLocked = isLocked
    }

    var isLocked: Bool {
        get { locked == true }
        set { locked = newValue ? true : nil }
    }
}

/// Çalma listeleri. Dosyaların kendisi `LibraryStore`dadır; burada yalnızca kimlikleri tutulur.
@MainActor
@Observable
final class PlaylistStore {
    /// Ada göre sıralı.
    private(set) var playlists: [Playlist] = []
    var errorMessage: String?
    @ObservationIgnored private let file: URL

    init(directory: URL = .applicationSupportDirectory) {
        file = directory.appending(path: "calma-listeleri.json")
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
        do {
            playlists = try JSONDecoder().decode([Playlist].self, from: Data(contentsOf: file))
        } catch {
            // Okunamayan dosyanın üzerine yazılmaz, kenara konur.
            let backup = directory.appending(path: "calma-listeleri-bozuk.json")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: file, to: backup)
            errorMessage = "Çalma listeleri okunamadı. Dosyaların Kaydedilenler'de duruyor."
            NSLog("FePlay: çalma listeleri okunamadı: %@", String(describing: error))
        }
    }

    func playlist(_ id: UUID) -> Playlist? { playlists.first { $0.id == id } }

    func playlist(named name: String) -> Playlist? {
        playlists.first { $0.name.localizedCaseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame }
    }

    /// Listedeki dosyalar. Kaydedilenler'de artık bulunmayanlar ve `hidden` klasörlerindekiler atlanır.
    func items(in id: UUID, from library: LibraryStore, hiding hidden: Set<UUID> = []) -> [SavedItem] {
        guard let playlist = playlist(id), !playlist.itemIDs.isEmpty else { return [] }
        let items = Dictionary(library.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return playlist.itemIDs.compactMap { items[$0] }.filter { item in
            item.folderID.map { !hidden.contains($0) } ?? true
        }
    }

    // MARK: Listeler

    @discardableResult
    func add(_ name: String) -> Playlist? {
        guard let name = LibraryStore.cleaned(name), isFree(name) else { return nil }
        let playlist = Playlist(name: name)
        playlists.append(playlist)
        sortAndPersist()
        return playlist
    }

    /// Boş ad kabul edilmez; eski ad kalır.
    func rename(_ id: UUID, to name: String) {
        guard
            let name = LibraryStore.cleaned(name), isFree(name, except: id),
            let index = playlists.firstIndex(where: { $0.id == id })
        else { return }
        playlists[index].name = name
        sortAndPersist()
    }

    func setLocked(_ isLocked: Bool, _ id: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[index].isLocked = isLocked
        persist()
    }

    func delete(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        persist()
    }

    /// Aynı adlı iki liste, VoiceOver'da birbirinden ayırt edilemez.
    private func isFree(_ name: String, except id: UUID? = nil) -> Bool {
        guard let existing = playlist(named: name), existing.id != id else { return true }
        errorMessage = "\(existing.name) adında bir çalma listesi zaten var."
        return false
    }

    // MARK: Listenin dosyaları

    /// Listenin sonuna ekler. Listede zaten olanlar atlanır; eklenenlerin sayısını döner.
    @discardableResult
    func add(_ itemIDs: [UUID], to id: UUID) -> Int {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return 0 }
        var known = Set(playlists[index].itemIDs)
        let new = itemIDs.filter { known.insert($0).inserted }
        guard !new.isEmpty else { return 0 }
        playlists[index].itemIDs += new
        persist()
        return new.count
    }

    func remove(_ itemIDs: Set<UUID>, from id: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[index].itemIDs.removeAll { itemIDs.contains($0) }
        persist()
    }

    /// Dosya uygulamadan silindi.
    func removeEverywhere(_ itemIDs: Set<UUID>) {
        guard playlists.contains(where: { !itemIDs.isDisjoint(with: $0.itemIDs) }) else { return }
        for index in playlists.indices { playlists[index].itemIDs.removeAll { itemIDs.contains($0) } }
        persist()
    }

    /// `visible`: ekranda görünen dosyalar, görünen sırasıyla. Görünmeyenlerin yeri değişmez.
    func move(_ visible: [UUID], from source: IndexSet, to destination: Int, in id: UUID) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        var order = visible
        order.move(fromOffsets: source, toOffset: destination)
        let moved = Set(order)
        var next = order.makeIterator()
        playlists[index].itemIDs = playlists[index].itemIDs.map { moved.contains($0) ? next.next() ?? $0 : $0 }
        persist()
    }

    /// Dosyanın yeni sırasını döner; taşınacak yer yoksa `nil`.
    func move(_ itemID: UUID, _ step: LibraryStore.MoveStep, visible: [UUID], in id: UUID) -> Int? {
        guard let index = visible.firstIndex(of: itemID), let target = step.target(from: index, count: visible.count) else { return nil }
        move(visible, from: IndexSet(integer: index), to: target > index ? target + 1 : target, in: id)
        return target
    }

    // MARK: Yedek

    /// Yedekteki listeleri ekler; aynı liste buradaysa yalnızca eksik dosyaları tamamlanır.
    /// `ids`, yedekteki dosyaların buradaki kimlikleridir.
    func merge(_ others: [Playlist], ids: [UUID: UUID]) {
        for other in others {
            guard let name = LibraryStore.cleaned(other.name) else { continue }
            let itemIDs = other.itemIDs.compactMap { ids[$0] }
            if let existing = playlist(other.id) ?? playlist(named: name) {
                add(itemIDs, to: existing.id)
                if other.isLocked { setLocked(true, existing.id) }
            } else {
                playlists.append(Playlist(id: other.id, name: name, isLocked: other.isLocked))
                add(itemIDs, to: other.id)
            }
        }
        sortAndPersist()
    }

    // MARK: Disk

    private func sortAndPersist() {
        playlists.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        persist()
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(playlists).write(to: file, options: .atomic)
        } catch {
            errorMessage = "Çalma listeleri kaydedilemedi. \(error.localizedDescription)"
        }
    }
}
