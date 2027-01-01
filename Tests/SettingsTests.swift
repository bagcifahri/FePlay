import XCTest
@testable import FePlay

@MainActor
final class SettingsTests: XCTestCase {
    private let suite = "ayar-testleri"
    private var defaults: UserDefaults!
    private var folder: URL!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: folder)
    }

    func testSettingsAreRememberedAndReported() {
        let settings = AppSettings(defaults: defaults)
        var changes = 0
        settings.onChange = { changes += 1 }
        settings.values.skipForward = 42
        settings.values.skipForward = 42
        settings.values.fixedRate = 1.25
        XCTAssertEqual(changes, 2)

        let reopened = AppSettings(defaults: defaults)
        XCTAssertEqual(reopened.values, settings.values)
        XCTAssertEqual(reopened.skipForward, 42)
    }

    /// Yeni bir ayar eklenince ya da kayıt bozulunca eski seçimler gereksiz yere kaybolmamalı.
    func testOldAndBrokenRecords() {
        defaults.set(Data(#"{"skipForward": 30, "silinmisAyar": true}"#.utf8), forKey: AppSettings.key)
        let old = AppSettings(defaults: defaults)
        XCTAssertEqual(old.skipForward, 30)
        XCTAssertEqual(old.skipBackward, 15)

        defaults.set(Data("bozuk".utf8), forKey: AppSettings.key)
        XCTAssertEqual(AppSettings(defaults: defaults).values, SettingsValues())
    }

    func testRateChoices() {
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.values.rates(including: 1), [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3])
        XCTAssertEqual(settings.values.rates(including: 1, isBook: true).suffix(6), [3.75, 4, 4.5, 5, 5.5, 6])
        settings.values.rateStep = 10
        XCTAssertEqual(settings.values.rates(including: 1, isBook: true).last, 6)
        XCTAssertEqual(settings.values.rates(including: 1).prefix(4), [0.25, 0.3, 0.4, 0.5])
        XCTAssertEqual(settings.values.rates(including: 1).count, 29)
        XCTAssertTrue(settings.values.rates(including: 1.25).contains(1.25))
        settings.values.rateStep = 5
        XCTAssertEqual(settings.values.rates(including: 1).prefix(3), [0.25, 0.3, 0.35])
    }

    func testAnnouncementLevels() {
        defer { Announcer.level = .all }
        Announcer.level = .important
        XCTAssertTrue(Announcer.allows(isDetail: false))
        XCTAssertFalse(Announcer.allows(isDetail: true))
        Announcer.level = .none
        XCTAssertFalse(Announcer.allows(isDetail: false))
    }

    func testBookmarksSurviveRestart() throws {
        let item = MediaItem(url: URL(filePath: "/yok/kitap.mp3"))
        let other = MediaItem(url: URL(filePath: "/yok/ders.mp3"))
        let store = BookmarkStore(directory: folder)
        var second = try XCTUnwrap(store.add(at: 90, for: item))
        XCTAssertNotNil(store.add(at: 30, for: item))
        XCTAssertEqual(store.bookmarks(for: item).map(\.name), ["Yer işareti 2", "Yer işareti 1"])

        second.name = "  Önemli yer "
        second.note = "Sınavda çıkar"
        second.time = 10
        store.update(second, for: item)
        second.name = " "
        store.update(second, for: item)

        let reopened = BookmarkStore(directory: folder)
        XCTAssertEqual(reopened.bookmarks(for: item).map(\.name), ["Önemli yer", "Yer işareti 2"])
        XCTAssertEqual(reopened.bookmarks(for: item).first?.note, "Sınavda çıkar")
        XCTAssertTrue(reopened.bookmarks(for: other).isEmpty)
        reopened.remove(second.id, for: item)
        XCTAssertEqual(reopened.bookmarks(for: item).count, 1)
    }

    func testBrokenBookmarksAreMovedAside() throws {
        let file = folder.appending(path: "yer-isaretleri.json")
        try Data("bozuk".utf8).write(to: file)
        let store = BookmarkStore(directory: folder)
        XCTAssertNotNil(store.errorMessage)
        let backup = folder.appending(path: "yer-isaretleri-bozuk.json")
        XCTAssertEqual(try Data(contentsOf: backup), Data("bozuk".utf8))
    }

    func testStorageUsageIgnoresRecords() throws {
        try Data(count: 1000).write(to: folder.appending(path: "a.mp3"))
        try Data(count: 500).write(to: folder.appending(path: "liste.json"))
        XCTAssertEqual(StorageUsage.size(of: folder), 1000)
        XCTAssertEqual(StorageUsage.size(of: nil), 0)
    }

    func testTemporaryCopiesInUseAreKept() throws {
        let source = folder.appending(path: "a.mp3")
        try Data("ses".utf8).write(to: source)
        let playing = try TemporaryCopies.add(source)
        let old = try TemporaryCopies.add(source)
        TemporaryCopies.removeOld(olderThan: -1, except: [playing])
        XCTAssertTrue(FileManager.default.fileExists(atPath: playing.path(percentEncoded: false)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path(percentEncoded: false)))
        try FileManager.default.removeItem(at: playing.deletingLastPathComponent())
    }
}
