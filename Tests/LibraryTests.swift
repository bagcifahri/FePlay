import XCTest
@testable import FePlay

@MainActor
final class LibraryTests: XCTestCase {
    private var root: URL!
    private var defaults: UserDefaults!
    private var directory: URL { root.appending(path: "Kaydedilenler") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: "kaydedilenler-testleri")
        defaults.removePersistentDomain(forName: "kaydedilenler-testleri")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func makeStore() -> LibraryStore { LibraryStore(directory: directory, defaults: defaults) }

    private func source(_ name: String) throws -> MediaItem {
        let url = root.appending(path: name)
        try Data(name.utf8).write(to: url)
        return MediaItem(url: url)
    }

    private func filledStore(_ names: String...) async throws -> LibraryStore {
        let store = makeStore()
        for name in names { await store.save(try source(name), duration: 10) }
        return store
    }

    private func titles(_ store: LibraryStore, in folder: UUID? = nil, search: String = "") -> [String] {
        store.visible(in: folder, search: search).map(\.title)
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

    func testSavingCopiesOnceAndSurvivesRestart() async throws {
        let item = try source("Ders 1.mp3")
        var store = makeStore()
        XCTAssertFalse(store.isSaved(item))
        await store.save(item, duration: 90)
        await store.save(item, duration: 90)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertTrue(exists(item.url), "özgün dosya yerinde kalmalı")

        try FileManager.default.removeItem(at: item.url)
        store = makeStore()
        let saved = try XCTUnwrap(store.items.first)
        XCTAssertEqual(saved.title, "Ders 1")
        XCTAssertEqual(saved.duration, 90)
        XCTAssertEqual(try Data(contentsOf: store.url(for: saved)), Data("Ders 1.mp3".utf8))
        // Kalınan konum özgün dosyadan kopyaya geçer.
        XCTAssertEqual(store.mediaItem(for: saved).fingerprint, item.fingerprint)
        XCTAssertTrue(store.mediaItem(for: saved).isListed)
        XCTAssertTrue(store.contains(store.url(for: saved)))
        XCTAssertFalse(store.contains(item.url))
    }

    func testSearchKnowsTurkishLetters() async throws {
        let store = try await filledStore("İkinci bölüm.mp3", "Işık.mp3".decomposedStringWithCanonicalMapping)
        for search in ["ikinci", "İKİNCİ", "IKINCI", "bolum"] { XCTAssertEqual(titles(store, search: search), ["İkinci bölüm"], search) }
        for search in ["ışık", "isik", "IŞIK", "Işı"] { XCTAssertEqual(titles(store, search: search), ["Işık"], search) }
        XCTAssertEqual(titles(store, search: "üçüncü"), [])
    }

    func testBookTitlesGetTheirTurkishLettersOnce() async throws {
        let url = root.appending(path: "Ates bocegi.txt")
        try Data("ATEŞ BÖCEĞİ\n\nBu kitapta bir çocuk, ninesinden dinlediği masalları anlatıyor. Güneş batınca herkes susardı.".utf8).write(to: url)
        var store = makeStore()
        await store.save(MediaItem(url: url), quietly: true)
        XCTAssertEqual(titles(store), ["Ates bocegi"])
        await store.loadMissingDurations()
        XCTAssertEqual(titles(store), ["Ateş böceği"])
        XCTAssertGreaterThan(try XCTUnwrap(store.items.first?.duration), 0)
        XCTAssertEqual(store.items.first?.fileName, "Ates bocegi.txt")

        // Kullanıcının verdiği ad, dosya adıyla aynı olsa da kalır.
        store.rename(try XCTUnwrap(store.items.first).id, to: "Ates bocegi")
        store = makeStore()
        await store.loadMissingDurations()
        XCTAssertEqual(titles(store), ["Ates bocegi"])
    }

    /// 0.14.0'da "krıstın" olmuş ad kendiliğinden düzelir; bir kez bakılır.
    func testWronglyRepairedTitleIsCorrected() async throws {
        let url = root.appending(path: "kristin.txt")
        try Data("KRISTIN\n\nBu kitapta bir çocuk, ninesinden dinlediği masalları anlatıyor. Güneş batınca Kristin herkesi susturdu.".utf8).write(to: url)
        var store = makeStore()
        await store.save(MediaItem(url: url), quietly: true)
        let list = directory.appending(path: "liste.json")
        let old = try String(contentsOf: list, encoding: .utf8)
            .replacingOccurrences(of: "\"title\":\"kristin\"", with: "\"title\":\"krıstın\",\"isTitleChecked\":true")
        try Data(old.utf8).write(to: list)
        store = makeStore()
        XCTAssertEqual(titles(store), ["krıstın"])
        await store.loadMissingDurations()
        XCTAssertEqual(titles(store), ["kristin"])
        XCTAssertEqual(store.items.first?.needsTitleCheck, false)
    }

    func testSameNameAndSizeWithOtherContentsIsNotSaved() async throws {
        let store = try await filledStore("a.mp3")
        let folder = root.appending(path: "başka")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let other = folder.appending(path: "a.mp3")
        try Data("A.mp3".utf8).write(to: other)
        let item = MediaItem(url: other)
        await store.verify(item.fingerprint, at: item.url)
        XCTAssertFalse(store.isSaved(item))

        await store.save(item, duration: 10)
        XCTAssertEqual(store.items.count, 2)
        await store.verify(item.fingerprint, at: item.url)
        XCTAssertTrue(store.isSaved(item))
    }

    func testFailedSaveLeavesNothingBehind() async throws {
        let store = makeStore()
        await store.save(MediaItem(url: root.appending(path: "yok.mp3")))
        XCTAssertNotNil(store.errorMessage)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertFalse(store.isSaving("yok.mp3|0"))
        XCTAssertTrue(((try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []).isEmpty)
    }

    func testRenamingKeepsFileInPlaceAndIsUsedWhenSharing() async throws {
        var store = try await filledStore("a.mp3")
        let item = try XCTUnwrap(store.items.first)
        let place = store.url(for: item)
        store.rename(item.id, to: "  Yeni / ad 1.5 ")
        store.rename(item.id, to: "   ")
        store = makeStore()
        XCTAssertEqual(titles(store), ["Yeni / ad 1.5"])
        XCTAssertEqual(store.url(for: store.items[0]), place)
        XCTAssertTrue(exists(place))

        let shared = await store.prepareForSharing(store.items)
        XCTAssertEqual(shared?.map(\.lastPathComponent), ["Yeni - ad 1.5.mp3"])
        XCTAssertEqual(try shared.map { try Data(contentsOf: $0[0]) }, Data("a.mp3".utf8))

        store.rename(item.id, to: String(repeating: "ş", count: 500))
        let long = await store.prepareForSharing(store.items)
        XCTAssertNotNil(long, "çok uzun ad paylaşmayı bozmamalı")
    }

    func testOrdering() async throws {
        var store = try await filledStore("c.mp3", "a.mp3", "b.mp3", "d.mp3")
        XCTAssertEqual(titles(store), ["c", "a", "b", "d"])

        store.move(store.visible(in: nil), from: IndexSet(integer: 3), to: 0)
        XCTAssertEqual(titles(store), ["d", "c", "a", "b"])
        XCTAssertEqual(store.move(store.items[2].id, .up, in: store.visible(in: nil)), 1)
        XCTAssertEqual(titles(store), ["d", "a", "c", "b"])
        XCTAssertEqual(store.move(store.items[0].id, .down, in: store.visible(in: nil)), 1)
        XCTAssertEqual(titles(store), ["a", "d", "c", "b"])
        XCTAssertEqual(store.move(store.items[3].id, .top, in: store.visible(in: nil)), 0)
        XCTAssertEqual(titles(store), ["b", "a", "d", "c"])
        XCTAssertNil(store.move(store.items[0].id, .up, in: store.visible(in: nil)))
        XCTAssertNil(store.move(store.items[3].id, .down, in: store.visible(in: nil)))

        // Ada göre sıralıyken taşımak, görünen sırayı kullanıcının sırası yapar.
        store.sort = .name
        XCTAssertEqual(titles(store), ["a", "b", "c", "d"])
        let visible = store.visible(in: nil)
        store.move(visible[1].id, .up, in: visible)
        store = makeStore()
        XCTAssertEqual(store.sort, .manual)
        XCTAssertEqual(titles(store), ["b", "a", "c", "d"])
    }

    func testFolders() async throws {
        var store = try await filledStore("a.mp3", "b.mp3", "c.mp3", "d.mp3")
        let folder = try XCTUnwrap(store.addFolder("Dersler"))
        XCTAssertNil(store.addFolder("dersler"))
        XCTAssertNotNil(store.errorMessage)
        XCTAssertNil(store.addFolder("  "))
        store.renameFolder(folder.id, to: "Dersler 2")

        let (a, c) = (store.items[0].id, store.items[2].id)
        store.put([a, c], in: folder.id)
        XCTAssertEqual(titles(store), ["b", "d"])
        XCTAssertEqual(titles(store, in: folder.id), ["a", "c"])
        XCTAssertEqual(titles(store, search: "A"), ["a"], "ana listede arama klasörlere de bakar")
        XCTAssertEqual(store.count(in: folder.id), 2)

        // Klasörde sıralama, ana listenin sırasını değiştirmez.
        store.move(c, .top, in: store.visible(in: folder.id))
        XCTAssertEqual(titles(store, in: folder.id), ["c", "a"])
        XCTAssertEqual(titles(store), ["b", "d"])

        store = makeStore()
        XCTAssertEqual(store.folders.map(\.name), ["Dersler 2"])
        store.deleteFolder(folder.id)
        XCTAssertEqual(Set(titles(store)), ["a", "b", "c", "d"])
    }

    func testDeleting() async throws {
        var store = try await filledStore("a.mp3", "b.mp3")
        let item = store.items[0]
        store.delete([item.id])
        XCTAssertFalse(exists(store.url(for: item)))
        store = makeStore()
        XCTAssertEqual(titles(store), ["b"])
    }

    func testBrokenListLosesNoFiles() async throws {
        var store = try await filledStore("b.mp3", "a.mp3")
        let partial = directory.appending(path: "\(UUID().uuidString).yarim")
        try FileManager.default.createDirectory(at: partial, withIntermediateDirectories: true)
        try Data("bozuk".utf8).write(to: directory.appending(path: "liste.json"))

        store = makeStore()
        XCTAssertEqual(titles(store), ["a", "b"])
        XCTAssertFalse(exists(partial))
        XCTAssertNotNil(store.errorMessage)
        XCTAssertTrue(exists(directory.appending(path: "liste-bozuk.json")))

        // Diskten silinen dosya listeden de düşer.
        store.rename(store.items[0].id, to: "A")
        try FileManager.default.removeItem(at: store.url(for: store.items[1]))
        XCTAssertEqual(titles(makeStore()), ["A"])
    }

    /// Hazır tutulan liste ve küme, her değişiklikten sonra yenilenmeli.
    func testCachedListsFollowChanges() async throws {
        let store = try await filledStore("b.mp3", "a.mp3")
        let item = store.mediaItem(for: store.items[0])
        XCTAssertTrue(store.isSaved(item.fingerprint))
        XCTAssertEqual(titles(store), ["b", "a"])
        store.sort = .name
        XCTAssertEqual(titles(store), ["a", "b"])
        store.rename(store.items[0].id, to: "0")
        XCTAssertEqual(titles(store), ["0", "a"])
        store.delete([store.items[0].id])
        XCTAssertEqual(titles(store), ["a"])
        XCTAssertFalse(store.isSaved(item.fingerprint))
    }

    func testLargeLibraryStaysFast() async throws {
        let folder = directory
        let items = (0..<2000).map { SavedItem(fileName: "Dosya \($0).mp3", size: Int64($0)) }
        for item in items {
            let place = folder.appending(path: item.id.uuidString)
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            try Data().write(to: place.appending(path: item.fileName))
        }
        struct Contents: Encodable {
            let items: [SavedItem]
            let folders: [SavedFolder]
        }
        try JSONEncoder().encode(Contents(items: items, folders: [])).write(to: folder.appending(path: "liste.json"))

        let store = makeStore()
        XCTAssertEqual(store.items.count, 2000)
        // Listenin her satırı "kaydedildi mi" diye sorar; ekran çizilirken hepsi göz açıp kapayana dek bitmeli.
        let start = ContinuousClock.now
        for item in items { XCTAssertTrue(store.isSaved(item.fingerprint)) }
        for _ in 0..<100 { XCTAssertEqual(store.visible(in: nil).count, 2000) }
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(1))
    }
}
