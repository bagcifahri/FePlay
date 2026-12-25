import XCTest
@testable import FePlay

@MainActor
final class BackupTests: XCTestCase {
    /// Yedeği alınan ve geri yüklenen iki ayrı telefon gibi davranır.
    @MainActor
    private struct Phone {
        let settings: AppSettings
        let fileSettings: FileSettingsStore
        let library: LibraryStore
        let playlists: PlaylistStore
        let bookmarks: BookmarkStore
        let positions: PositionStore
        let manager: BackupManager

        init(_ name: String, in root: URL) {
            let defaults = UserDefaults(suiteName: "yedek-\(name)")!
            defaults.removePersistentDomain(forName: "yedek-\(name)")
            let folder = root.appending(path: name)
            settings = AppSettings(defaults: defaults)
            fileSettings = FileSettingsStore(directory: folder)
            library = LibraryStore(directory: folder.appending(path: "Kaydedilenler"), defaults: defaults)
            playlists = PlaylistStore(directory: folder)
            bookmarks = BookmarkStore(directory: folder)
            positions = PositionStore(defaults: defaults)
            manager = BackupManager(
                settings: settings, fileSettings: fileSettings, library: library, playlists: playlists,
                bookmarks: bookmarks, positions: positions
            )
        }
    }

    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: root)
        Backup.removeLeftovers()
    }

    private func source(_ name: String) throws -> MediaItem {
        let url = root.appending(path: name)
        try Data(name.utf8).write(to: url)
        return MediaItem(url: url)
    }

    /// İki dosyası, bir klasörü, bir yer işareti ve değişmiş ayarları olan telefon.
    private func filledPhone() async throws -> Phone {
        let phone = Phone("eski", in: root)
        for name in ["ders.mp3", "kitap.mp3"] { await phone.library.save(try source(name), duration: 1000) }
        phone.library.rename(phone.library.items[0].id, to: "Birinci ders")
        let folder = try XCTUnwrap(phone.library.addFolder("Dersler"))
        phone.library.put([phone.library.items[0].id], in: folder.id)
        phone.library.sort = .name
        let list = try XCTUnwrap(phone.playlists.add("Yolculuk"))
        phone.playlists.add(phone.library.items.map(\.id).reversed(), to: list.id)
        let item = phone.library.mediaItem(for: phone.library.items[0])
        phone.bookmarks.add(at: 30, for: item)
        phone.positions.save(400, duration: 1000, for: item)
        phone.fileSettings.update(item.fingerprint) { $0.set(\.skipForward, to: 7) }
        phone.settings.values.skipForward = 45
        phone.settings.values.accent = .green
        return phone
    }

    func testFullBackupMovesEverythingToANewPhone() async throws {
        let old = try await filledPhone()
        let url = try await old.manager.create(includingFiles: true)
        XCTAssertNil(old.manager.status)

        let new = Phone("yeni", in: root)
        let report = try await new.manager.restore(from: url)
        XCTAssertEqual(report, BackupManager.Report(added: 2, missing: 0))
        let list = try XCTUnwrap(new.playlists.playlist(named: "Yolculuk"))
        XCTAssertEqual(new.playlists.items(in: list.id, from: new.library).map(\.title), ["kitap", "Birinci ders"])
        XCTAssertEqual(Set(new.library.items.map(\.title)), ["Birinci ders", "kitap"])
        XCTAssertEqual(new.library.folders.map(\.name), ["Dersler"])
        XCTAssertEqual(new.library.sort, .name)
        XCTAssertEqual(new.settings.values, old.settings.values)

        let saved = try XCTUnwrap(new.library.items.first { $0.title == "Birinci ders" })
        XCTAssertEqual(saved.folderID, new.library.folders.first?.id)
        XCTAssertEqual(try Data(contentsOf: new.library.url(for: saved)), Data("ders.mp3".utf8))
        let item = new.library.mediaItem(for: saved)
        XCTAssertEqual(new.bookmarks.bookmarks(for: item).map(\.time), [30])
        XCTAssertEqual(new.positions.position(for: item), 400)
        XCTAssertEqual(new.fileSettings.settings(for: item.fingerprint).applied(to: SettingsValues()).skipForward, 7)
    }

    /// Kilitli klasörün dosyaları, geri yüklenince de kilitli kalır.
    func testLocksAreRestored() async throws {
        let old = try await filledPhone()
        old.library.setLocked(true, folder: try XCTUnwrap(old.library.folders.first).id)
        old.playlists.setLocked(true, try XCTUnwrap(old.playlists.playlists.first).id)
        let url = try await old.manager.create(includingFiles: true)

        let empty = Phone("yeni", in: root)
        _ = try await empty.manager.restore(from: url)
        XCTAssertEqual(empty.library.folders.map(\.isLocked), [true])
        XCTAssertEqual(empty.playlists.playlists.map(\.isLocked), [true])

        // Aynı adda, kilitsiz bir klasör ve liste zaten varsa onlar da kilitlenir.
        let other = Phone("diger", in: root)
        other.library.addFolder("dersler")
        other.playlists.add("yolculuk")
        _ = try await other.manager.restore(from: url)
        XCTAssertEqual(other.library.folders.map(\.isLocked), [true])
        XCTAssertEqual(other.playlists.playlists.map(\.isLocked), [true])
    }

    func testRestoringTwiceAddsNothingAndKeepsNewerChanges() async throws {
        let phone = try await filledPhone()
        let url = try await phone.manager.create(includingFiles: true)
        let item = phone.library.items[0]
        phone.library.rename(item.id, to: "Yeni ad")
        phone.library.renameFolder(try XCTUnwrap(item.folderID), to: "Eski dersler")
        phone.positions.save(700, duration: 1000, for: phone.library.mediaItem(for: item))

        let report = try await phone.manager.restore(from: url)
        XCTAssertEqual(report, BackupManager.Report(added: 0, missing: 0))
        XCTAssertEqual(phone.library.items.map(\.title), ["Yeni ad", "kitap"])
        XCTAssertEqual(phone.library.folders.map(\.name), ["Eski dersler"])
        XCTAssertEqual(phone.bookmarks.bookmarks(for: phone.library.mediaItem(for: item)).count, 1)
        XCTAssertEqual(phone.positions.position(for: phone.library.mediaItem(for: item)), 700)
    }

    /// Dosyalar elle yeniden eklenmişse kayıtların yedeği ad ve klasörlerini geri getirir.
    func testRecordsOnlyBackup() async throws {
        let old = try await filledPhone()
        let url = try await old.manager.create(includingFiles: false)
        XCTAssertEqual(url.pathExtension, "json")

        let new = Phone("yeni", in: root)
        await new.library.save(try source("ders.mp3"), duration: 1000)
        let report = try await new.manager.restore(from: url)
        XCTAssertEqual(report, BackupManager.Report(added: 0, missing: 1))
        XCTAssertEqual(new.library.items.map(\.title), ["Birinci ders"])
        XCTAssertEqual(new.library.items.first?.folderID, new.library.folders.first?.id)
        XCTAssertEqual(new.settings.skipForward, 45)
    }

    func testDamagedBackups() async throws {
        let old = try await filledPhone()
        let url = try await old.manager.create(includingFiles: true)
        let id = old.library.items[1].id.uuidString
        try FileManager.default.removeItem(at: url.appending(path: "Dosyalar/\(id)"))
        let new = Phone("yeni", in: root)
        let report = try await new.manager.restore(from: url)
        XCTAssertEqual(report, BackupManager.Report(added: 1, missing: 1))

        // Yedek olmayan ya da daha yeni bir yedek hiçbir şeyi değiştirmez.
        let before = new.settings.values
        for text in ["bozuk", #"{"version": 99}"#, #"{"version": 1}"#] {
            let file = root.appending(path: "yedek-denemesi.json")
            try Data(text.utf8).write(to: file)
            do {
                _ = try await new.manager.restore(from: file)
                XCTFail("Kabul edilmemeliydi: \(text)")
            } catch {
                XCTAssertTrue(error is Backup.Failure, text)
            }
            XCTAssertNil(new.manager.status)
        }
        XCTAssertEqual(new.settings.values, before)
        XCTAssertEqual(new.library.items.count, 1)
    }

    func testFileNamesCannotLeaveTheFolder() {
        for name in ["", ".", "..", "../liste.json", "a/b.mp3"] { XCTAssertFalse(LibraryFiles.isPlainName(name), name) }
        XCTAssertTrue(LibraryFiles.isPlainName("Ders 1.mp3"))
    }

    func testReportText() {
        XCTAssertEqual(
            BackupSection.detail(BackupManager.Report(added: 3, missing: 1)),
            "3 dosya eklendi. 1 dosya yedekte bulunamadı ya da kopyalanamadı. Yer işaretleri ve ayarlar güncellendi."
        )
    }
}
