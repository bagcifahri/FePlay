import LocalAuthentication
import XCTest
@testable import FePlay

@MainActor
final class LockTests: XCTestCase {
    private let suite = "kilit-testleri"
    private var defaults: UserDefaults!
    private var root: URL!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: root)
    }

    func testOpensOnlyAfterConfirmation() async {
        var answer: LAError? = LAError(.userCancel)
        var questions = 0
        let lock = ContentLock { _ in
            questions += 1
            if let answer { throw answer }
        }
        var isOpen = await lock.open()
        XCTAssertFalse(isOpen)
        XCTAssertFalse(lock.isOpen)
        XCTAssertNil(lock.errorMessage, "vazgeçmek hata değildir")

        answer = LAError(.passcodeNotSet)
        isOpen = await lock.open()
        XCTAssertFalse(isOpen)
        XCTAssertNotNil(lock.errorMessage)

        answer = nil
        isOpen = await lock.open()
        XCTAssertTrue(isOpen)
        _ = await lock.open()
        XCTAssertEqual(questions, 3, "açıkken yeniden sorulmaz")
        lock.close()
        XCTAssertFalse(lock.isOpen)
        isOpen = await lock.confirm("deneme")
        XCTAssertTrue(isOpen)
        XCTAssertFalse(lock.isOpen, "onay almak kilidi açmaz")
    }

    /// Ekran iki kez hazırlansa da vazgeçen kullanıcıya hemen yeniden sorulmaz; düğme ise hep sorar.
    func testDoesNotAskAgainRightAfterRefusal() async {
        var questions = 0
        let lock = ContentLock { _ in
            questions += 1
            if questions == 1 { throw LAError(.userCancel) }
        }
        await lock.openAutomatically()
        await lock.openAutomatically()
        XCTAssertEqual(questions, 1)
        XCTAssertFalse(lock.isOpen)
        await lock.open()
        XCTAssertTrue(lock.isOpen)
    }

    func testOnlyOneQuestionAtATime() async {
        var questions = 0
        let lock = ContentLock { _ in
            questions += 1
            try await Task.sleep(for: .milliseconds(200))
        }
        async let first = lock.open()
        async let second = lock.open()
        let results = await [first, second]
        XCTAssertEqual(results.count(where: { $0 }), 1)
        XCTAssertEqual(questions, 1)
        XCTAssertTrue(lock.isOpen)
    }

    func testSearchSkipsLockedFoldersAndLockSurvivesRestart() async throws {
        let directory = root.appending(path: "Kaydedilenler")
        let library = LibraryStore(directory: directory, defaults: defaults)
        for name in ["ders 1", "ders 2"] {
            let url = root.appending(path: "\(name).mp3")
            try Data(name.utf8).write(to: url)
            await library.save(MediaItem(url: url), duration: 60)
        }
        let folder = try XCTUnwrap(library.addFolder("Gizli"))
        library.put([library.items[1].id], in: folder.id)
        XCTAssertEqual(library.visible(in: nil, search: "ders", hiding: library.lockedFolders).count, 2)

        library.setLocked(true, folder: folder.id)
        XCTAssertEqual(library.visible(in: nil, search: "ders", hiding: library.lockedFolders).map(\.title), ["ders 1"])
        // Kilit açılınca aynı arama hepsini bulur.
        XCTAssertEqual(library.visible(in: nil, search: "ders").count, 2)
        library.renameFolder(folder.id, to: "Özel")

        let reopened = LibraryStore(directory: directory, defaults: defaults)
        XCTAssertEqual(reopened.folders.map(\.isLocked), [true])
        reopened.setLocked(false, folder: folder.id)
        XCTAssertTrue(reopened.lockedFolders.isEmpty)
    }

    /// 0.9.0'dan önce kaydedilen klasör ve listelerde kilit bilgisi yoktur.
    func testOlderRecordsAreUnlocked() throws {
        let id = UUID().uuidString
        let folder = try JSONDecoder().decode(SavedFolder.self, from: Data(#"{"id":"\#(id)","name":"Dersler"}"#.utf8))
        XCTAssertFalse(folder.isLocked)
        let list = try JSONDecoder().decode(Playlist.self, from: Data(#"{"id":"\#(id)","name":"Yolculuk","itemIDs":[]}"#.utf8))
        XCTAssertFalse(list.isLocked)
        let locked = Playlist(name: "Gizli", isLocked: true)
        XCTAssertEqual(try JSONDecoder().decode(Playlist.self, from: JSONEncoder().encode(locked)), locked)
    }
}
