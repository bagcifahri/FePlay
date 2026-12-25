import XCTest
@testable import FePlay

/// Paylaşırken seçilen yere taşıma.
@MainActor
final class ShareDeliveryTests: XCTestCase {
    private let suite = "teslim-testleri"
    private var root: URL!
    private var desk: ShareDesk!
    private var inbox: InboxStore!
    private var library: LibraryStore!
    private var playlists: PlaylistStore!

    override func setUp() async throws {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        desk = ShareDesk(directory: root)
        inbox = InboxStore(inbox: try Inbox(directory: root.appending(path: "Gelenler")))
        library = LibraryStore(directory: root.appending(path: "Kaydedilenler"), defaults: defaults)
        playlists = PlaylistStore(directory: root)
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: root)
    }

    private func delivery(inUse: @escaping (URL) -> Bool = { _ in false }) -> ShareDelivery {
        ShareDelivery(desk: desk, inbox: inbox, library: library, playlists: playlists, isInUse: inUse)
    }

    @discardableResult
    private func receive(_ name: String) throws -> URL {
        let file = root.appending(path: name)
        try Data(name.utf8).write(to: file)
        return try XCTUnwrap(inbox.inbox).add(copying: file)
    }

    private func request(_ names: [String], folder: UUID? = nil, lists: [UUID] = []) throws {
        try desk.save(ShareDestination(fileNames: names, folderID: folder, playlistIDs: lists), for: UUID())
        // İstekler yazıldıkları sırayla işlenir.
        Thread.sleep(forTimeInterval: 0.02)
    }

    func testMovesFilesToTheChosenFolderAndLists() async throws {
        for name in ["a.mp3", "b.mp3", "c.mp3"] { try receive(name) }
        let folder = try XCTUnwrap(library.addFolder("Dersler"))
        let list = try XCTUnwrap(playlists.add("Yolculuk"))
        try request(["b.mp3", "a.mp3"], folder: folder.id, lists: [list.id])
        let delivery = delivery()
        // Açılış ile "Şimdi Oynat" aynı anda çağırabilir.
        async let first: Void = delivery.deliver()
        async let second: Void = delivery.deliver()
        _ = await (first, second)

        XCTAssertEqual(inbox.items.map(\.name), ["c"])
        XCTAssertEqual(library.items.map(\.title), ["b", "a"])
        XCTAssertEqual(library.count(in: folder.id), 2)
        XCTAssertEqual(playlists.playlist(list.id)?.itemIDs, library.items.map(\.id))
        XCTAssertEqual(delivery.delivered["a.mp3"], library.items.last?.id)
        XCTAssertTrue(desk.requests().isEmpty)
    }

    /// Yalnızca liste seçilirse dosya Kaydedilenler'in ana listesine girer. Aynı dosya iki kez paylaşılabilir.
    func testSameFileSharedTwiceBeforeOpeningTheApp() async throws {
        try receive("a.mp3")
        let folder = try XCTUnwrap(library.addFolder("Dersler"))
        let list = try XCTUnwrap(playlists.add("Yolculuk"))
        try request(["a.mp3"], lists: [list.id])
        try request(["a.mp3"], folder: folder.id)
        await delivery().deliver()
        XCTAssertEqual(library.items.count, 1)
        XCTAssertEqual(library.items.first?.folderID, folder.id)
        XCTAssertEqual(playlists.playlist(list.id)?.itemIDs, library.items.map(\.id))
        XCTAssertTrue(inbox.items.isEmpty)
    }

    func testAlreadySavedFileIsMovedNotCopied() async throws {
        let id = await library.save(MediaItem(url: try receive("a.mp3")), duration: 5)
        let folder = try XCTUnwrap(library.addFolder("Dersler"))
        try request(["a.mp3"], folder: folder.id)
        await delivery().deliver()
        XCTAssertEqual(library.items.map(\.id), [try XCTUnwrap(id)])
        XCTAssertEqual(library.items.first?.folderID, folder.id)
    }

    func testDeletedPlacesAndMissingFilesLeaveTheInboxAlone() async throws {
        try receive("a.mp3")
        let folder = try XCTUnwrap(library.addFolder("Dersler"))
        try request(["a.mp3"], folder: UUID(), lists: [UUID()])
        try request(["yok.mp3"], folder: folder.id)
        await delivery().deliver()
        XCTAssertEqual(inbox.items.map(\.name), ["a"])
        XCTAssertTrue(library.items.isEmpty)
        XCTAssertTrue(desk.requests().isEmpty)
    }

    func testPlayingFileIsNotRemovedFromTheInbox() async throws {
        try receive("a.mp3")
        let folder = try XCTUnwrap(library.addFolder("Dersler"))
        try request(["a.mp3"], folder: folder.id)
        await delivery { $0.lastPathComponent == "a.mp3" }.deliver()
        XCTAssertEqual(inbox.items.map(\.name), ["a"])
        XCTAssertEqual(library.count(in: folder.id), 1)
    }

    func testTargetsReachTheExtension() throws {
        let folder = try XCTUnwrap(library.addFolder("Dersler"))
        library.setLocked(true, folder: folder.id)
        let list = try XCTUnwrap(playlists.add("Yolculuk"))
        delivery().publishTargets()
        XCTAssertEqual(desk.targets(), ShareTargets(
            folders: [ShareTarget(id: folder.id, name: "Dersler", isLocked: true)],
            playlists: [ShareTarget(id: list.id, name: "Yolculuk", isLocked: false)]
        ))
    }
}
