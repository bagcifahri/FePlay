import XCTest
@testable import FePlay

@MainActor
final class FileSettingsTests: XCTestCase {
    /// Uygulamanın bütününe ait oldukları için dosyaya özel yapılamayanlar.
    private static let appWide: Set = ["announcements", "theme", "accent", "temporaryDays", "bookRate"]

    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: folder)
    }

    /// Yeni bir ayar eklenince dosyaya özel olup olmayacağına burada karar verilir.
    func testEverySettingIsEitherPerFileOrAppWide() throws {
        var values = SettingsValues()
        values.fixedRate = 1
        values.bookVoice = "ses"
        let all = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(values)) as? [String: Any])
        XCTAssertEqual(FileSettings.allNames.union(Self.appWide), Set(all.keys))
        XCTAssertTrue(FileSettings.allNames.isDisjoint(with: Self.appWide))
    }

    func testOnlyChosenSettingsDiffer() {
        var general = SettingsValues()
        var own = FileSettings()
        XCTAssertTrue(own.isEmpty)
        own.set(\.skipForward, to: 15)
        XCTAssertTrue(own.contains(\.skipForward))
        XCTAssertFalse(own.contains(\.skipBackward))

        // Genel ayarla aynı değer de seçilebilir; genel ayar değişince dosyanınki kalır.
        general.skipForward = 60
        general.skipBackward = 60
        XCTAssertEqual(own.applied(to: general).skipForward, 15)
        XCTAssertEqual(own.applied(to: general).skipBackward, 60)
        own.remove(\.skipForward)
        XCTAssertEqual(own, FileSettings())
        XCTAssertEqual(own.applied(to: general), general)
    }

    func testStoreSurvivesRestart() {
        let store = FileSettingsStore(directory: folder)
        var changes = 0
        store.onChange = { changes += 1 }
        store.update("a.mp3|1") {
            $0.set(\.fixedRate, to: 1.5)
            $0.set(\.equalizer, to: EqualizerSettings(preset: .music, boost: .high))
        }
        store.update("a.mp3|1") { $0.set(\.fixedRate, to: 1.5) }
        store.update("b.mp3|2") { $0.set(\.hasHaptics, to: true) }
        store.reset("b.mp3|2")
        XCTAssertEqual(changes, 3)

        let reopened = FileSettingsStore(directory: folder)
        XCTAssertEqual(reopened.all, store.all)
        XCTAssertEqual(reopened.settings(for: "a.mp3|1").applied(to: SettingsValues()).equalizer.preset, .music)
        XCTAssertFalse(reopened.hasOwn("b.mp3|2"))
    }

    func testUnknownAndBrokenRecords() throws {
        let file = folder.appending(path: "dosya-ayarlari.json")
        let values = Data(#"{"skipForward": 5, "gelecekAyar": 1}"#.utf8).base64EncodedString()
        try Data(#"{"a|1": {"own": ["skipForward", "gelecekAyar"], "values": "\#(values)"}}"#.utf8).write(to: file)
        let store = FileSettingsStore(directory: folder)
        XCTAssertNil(store.errorMessage)
        var expected = FileSettings()
        expected.set(\.skipForward, to: 5)
        XCTAssertEqual(store.settings(for: "a|1"), expected)

        try Data("bozuk".utf8).write(to: file)
        XCTAssertNotNil(FileSettingsStore(directory: folder).errorMessage)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: "dosya-ayarlari-bozuk.json").path(percentEncoded: false)))
    }

    func testEditorChangesTheFileOrTheGeneralSettings() {
        let defaults = UserDefaults(suiteName: "dosya-ayari-testleri")!
        defaults.removePersistentDomain(forName: "dosya-ayari-testleri")
        let general = AppSettings(defaults: defaults)
        let store = FileSettingsStore(directory: folder)
        let editor = SettingsEditor(general: general, file: (store, "a|1"))

        XCTAssertEqual(editor.generalChoice(\.skipForward)?.isUsed, true)
        editor.binding(\.skipForward).wrappedValue = 45
        XCTAssertEqual(editor.values.skipForward, 45)
        XCTAssertEqual(general.skipForward, 15)
        XCTAssertEqual(editor.generalChoice(\.skipForward)?.isUsed, false)
        editor.generalChoice(\.skipForward)?.use()
        XCTAssertFalse(store.hasOwn("a|1"))

        SettingsEditor(general: general).binding(\.skipForward).wrappedValue = 30
        XCTAssertEqual(editor.values.skipForward, 30)
        XCTAssertNil(SettingsEditor(general: general).generalChoice(\.skipForward))
    }

    func testSummaryTellsWhereTheValueComesFrom() {
        let text: (Int) -> String = { "\($0) saniye" }
        XCTAssertEqual(GeneralChoice.summary(text, of: 5, general: nil), "5 saniye")
        XCTAssertEqual(GeneralChoice.summary(text, of: 15, general: GeneralChoice(value: 15, isUsed: true) {}), "Genel ayar: 15 saniye")
        XCTAssertEqual(GeneralChoice.summary(text, of: 5, general: GeneralChoice(value: 15, isUsed: false) {}), "5 saniye, bu dosyaya özel")
    }
}
