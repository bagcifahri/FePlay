import XCTest
@testable import FePlay

@MainActor
final class PlaylistTests: XCTestCase {
    private var root: URL!
    private let defaults = UserDefaults(suiteName: "liste-testleri")!

    override func setUp() async throws {
        defaults.removePersistentDomain(forName: "liste-testleri")
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: root)
    }

    private func library(_ names: String...) async throws -> LibraryStore {
        let library = LibraryStore(directory: root.appending(path: "Kaydedilenler"), defaults: defaults)
        for name in names {
            let url = root.appending(path: "\(name).mp3")
            try Data(name.utf8).write(to: url)
            await library.save(MediaItem(url: url), duration: 60)
        }
        return library
    }

    func testListsKeepTheirOwnOrderAndSurviveRestart() async throws {
        let library = try await library("a", "b", "c")
        let ids = library.items.map(\.id)
        let store = PlaylistStore(directory: root)
        let list = try XCTUnwrap(store.add("  Yolculuk "))
        XCTAssertEqual(list.name, "Yolculuk")
        XCTAssertEqual(store.add(ids, to: list.id), 3)
        XCTAssertEqual(store.add([ids[1]], to: list.id), 0, "aynı dosya listeye iki kez girmez")
        XCTAssertEqual(store.move(ids[2], .top, visible: ids, in: list.id), 0)
        XCTAssertNil(store.move(ids[2], .up, visible: [ids[2], ids[0], ids[1]], in: list.id))
        XCTAssertEqual(store.move(ids[2], .down, visible: [ids[2], ids[0], ids[1]], in: list.id), 1)

        let reopened = PlaylistStore(directory: root)
        XCTAssertEqual(reopened.items(in: list.id, from: library).map(\.title), ["a", "c", "b"])
        XCTAssertEqual(library.items.map(\.title), ["a", "b", "c"], "Kaydedilenler'in sırası değişmez")
    }

    func testNames() {
        let store = PlaylistStore(directory: root)
        let first = store.add("Müzik")
        XCTAssertNil(store.add("  "))
        XCTAssertNil(store.errorMessage)
        XCTAssertNil(store.add("müzik"))
        XCTAssertNotNil(store.errorMessage)
        store.add("Dersler")
        XCTAssertEqual(store.playlists.map(\.name), ["Dersler", "Müzik"])
        store.rename(first!.id, to: "Akşam")
        XCTAssertEqual(store.playlists.map(\.name), ["Akşam", "Dersler"])
        store.delete(first!.id)
        XCTAssertEqual(store.playlists.map(\.name), ["Dersler"])
    }

    func testRemovedAndMissingFilesAreSkipped() async throws {
        let library = try await library("a", "b", "c")
        let ids = library.items.map(\.id)
        let store = PlaylistStore(directory: root)
        let one = try XCTUnwrap(store.add("Bir")), two = try XCTUnwrap(store.add("İki"))
        store.add([ids[0], UUID(), ids[1]], to: one.id)
        store.add(ids, to: two.id)
        XCTAssertEqual(store.items(in: one.id, from: library).count, 2)
        store.remove([ids[1]], from: one.id)
        XCTAssertEqual(store.items(in: one.id, from: library).map(\.id), [ids[0]])
        XCTAssertEqual(store.items(in: two.id, from: library).count, 3)
        store.removeEverywhere([ids[0]])
        XCTAssertTrue(store.items(in: one.id, from: library).isEmpty)
        XCTAssertEqual(store.playlist(two.id)?.itemIDs, [ids[1], ids[2]])
    }

    /// Kilitli klasördeki dosya listede gizlenir; görünenler sıralanınca onun yeri değişmez.
    func testFilesInLockedFoldersAreHiddenAndKeepTheirPlace() async throws {
        let library = try await library("a", "b", "c")
        let ids = library.items.map(\.id)
        let folder = try XCTUnwrap(library.addFolder("Gizli"))
        library.put([ids[1]], in: folder.id)
        library.setLocked(true, folder: folder.id)
        let store = PlaylistStore(directory: root)
        let list = try XCTUnwrap(store.add("Liste"))
        store.add(ids, to: list.id)
        let visible = store.items(in: list.id, from: library, hiding: library.lockedFolders)
        XCTAssertEqual(visible.map(\.title), ["a", "c"])
        XCTAssertEqual(store.items(in: list.id, from: library).count, 3)
        XCTAssertEqual(store.move(ids[2], .up, visible: visible.map(\.id), in: list.id), 0)
        XCTAssertEqual(store.playlist(list.id)?.itemIDs, [ids[2], ids[1], ids[0]])
        XCTAssertEqual(PlaylistsView.detail(visible, hiddenCount: 1), "2 dosya, 2 dakika, 1 dosya kilitli klasörde")
        XCTAssertEqual(PlaylistsView.detail([], hiddenCount: 1), "1 dosya kilitli klasörde")
    }

    func testMergeMapsFilesAndCompletesExistingLists() {
        let (old, new, extra) = (UUID(), UUID(), UUID())
        let store = PlaylistStore(directory: root)
        let mine = store.add("Müzik")!
        store.add([extra], to: mine.id)
        let backup = [
            Playlist(name: "müzik", itemIDs: [old]), Playlist(name: "Dersler", itemIDs: [old, UUID()]),
        ]
        store.merge(backup, ids: [old: new])
        store.merge(backup, ids: [old: new])
        XCTAssertEqual(store.playlists.map(\.name), ["Dersler", "Müzik"])
        XCTAssertEqual(store.playlists.map(\.itemIDs), [[new], [extra, new]])
    }

    func testUnreadableFileIsSetAside() throws {
        try Data("bozuk".utf8).write(to: root.appending(path: "calma-listeleri.json"))
        let store = PlaylistStore(directory: root)
        XCTAssertNotNil(store.errorMessage)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appending(path: "calma-listeleri-bozuk.json").path))
        XCTAssertNotNil(store.add("Yeni"))
    }

    func testListDetail() async throws {
        let library = try await library("a", "b")
        XCTAssertEqual(PlaylistsView.detail(library.items), "2 dosya, 2 dakika")
        XCTAssertEqual(PlaylistsView.detail([]), "Boş liste")
        XCTAssertEqual(PlaylistsView.detail([SavedItem(fileName: "x.mkv", size: 1)]), "1 dosya")
    }
}
