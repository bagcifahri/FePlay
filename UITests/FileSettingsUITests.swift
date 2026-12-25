import XCTest

/// Dosyaya özel ayarlar ve zaman çubuğunun sürüklenmesi.
@MainActor
final class FileSettingsUITests: AppTestCase {
    private func openFromMenu(_ title: String, in app: XCUIApplication) {
        let item = row(title, in: app)
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.press(forDuration: 1.2)
        let button = app.buttons["Dosyaya Özel Ayarlar"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(app.navigationBars["Dosyaya özel ayarlar"].waitForExistence(timeout: 5))
    }

    func testOwnSettingsOnlyAffectTheirFile() throws {
        let app = launch("--ornek-dosyalar")
        openFromMenu("Sabah kaydı", in: app)
        capture("dosya-ayarlari")
        try audit(app, excluding: .contrast)

        row("İleri sarma süresi, Genel ayar: 15 saniye", in: app).tap()
        XCTAssertTrue(app.navigationBars["İleri sarma süresi"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Genel ayar: 15 saniye"].isSelected)
        XCTAssertFalse(app.buttons["15 saniye"].isSelected)
        capture("dosya-ayari-secme")
        app.buttons["30 saniye"].firstMatch.tap()
        XCTAssertTrue(row("İleri sarma süresi, 30 saniye, bu dosyaya özel", in: app).waitForExistence(timeout: 5))
        app.buttons["Bitti"].tap()
        let marked = NSPredicate(format: "label BEGINSWITH 'Sabah kaydı' AND label CONTAINS 'özel ayarlı'")
        XCTAssertTrue(app.descendants(matching: .any).matching(marked).firstMatch.waitForExistence(timeout: 5))
        capture("ozel-ayarli-dosya")

        openPlayer(Self.longTitle, in: app)
        app.buttons["Duraklat"].tap()
        XCTAssertTrue(app.buttons["15 saniye ileri"].exists)
        XCTAssertEqual(app.buttons["Bu dosyanın ayarları"].value as? String, "Genel ayarlar")
        app.buttons["Sonraki"].tap()
        XCTAssertTrue(app.buttons["30 saniye ileri"].waitForExistence(timeout: 10))
        let button = app.buttons["Bu dosyanın ayarları"]
        XCTAssertEqual(button.value as? String, "Özel ayar var")
        capture("oynatici-ozel-ayar")

        // Oynatıcıdan da açılır; genel ayarlara dönünce oynatıcı hemen uyar.
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(app.navigationBars["Dosyaya özel ayarlar"].waitForExistence(timeout: 5))
        capture("oynatici-dosya-ayarlari")
        let reset = app.buttons["Bu Dosyada Genel Ayarlara Dön"]
        for _ in 0..<14 where !(reset.exists && reset.isHittable) { app.swipeUp(velocity: .slow) }
        capture("dosya-ayarlari-alt")
        reset.tap()
        let alert = app.alerts["Dosyaya özel ayarlar silinsin mi?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Genel Ayarlara Dön"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        app.buttons["Bitti"].tap()
        XCTAssertTrue(app.buttons["15 saniye ileri"].waitForExistence(timeout: 5))
    }

    func testEqualizerForOneFile() throws {
        let app = launch("--ornek-dosyalar")
        openPlayer("Sabah kaydı", in: app)
        app.buttons["Ekolayzer"].tap()
        XCTAssertTrue(app.navigationBars["Ekolayzer"].waitForExistence(timeout: 5))
        let toggle = app.switches["Yalnızca bu dosyada"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        // Satırın ortası değil, anahtarın kendisi açar.
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        app.buttons["Konuşma"].tap()
        capture("ekolayzer-dosyaya-ozel")
        app.buttons["Bitti"].tap()
        XCTAssertTrue(app.navigationBars["Ekolayzer"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Ekolayzer"].value as? String, "Konuşma, bu dosyaya özel")
    }

    func testLargeText() throws {
        let app = launch(["--ornek-dosyalar"] + Self.largeText)
        openFromMenu("Sabah kaydı", in: app)
        capture("dosya-ayarlari-buyuk")
        try audit(app, excluding: .contrast)
    }

    /// Çubuk nereye bırakılırsa oraya gidilir.
    func testDraggingTheScrubber() {
        let app = launch("--ornek-dosyalar")
        openPlayer(Self.longTitle, in: app)
        app.buttons["Duraklat"].tap()
        XCTAssertTrue(app.buttons["Oynat"].waitForExistence(timeout: 5))
        app.buttons["Önceki"].tap()
        let scrubber = row("Zaman çubuğu", in: app)
        let start = scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.3))
        start.press(forDuration: 0.2, thenDragTo: scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        sleep(1)
        capture("cubuk-suruklendi")
        let value = scrubberValue(in: app)
        let seconds = Int(value.prefix { $0.isNumber }) ?? 0
        XCTAssertTrue((25...47).contains(seconds), value)
        // Seçilen yere gerçekten gidildi: sarma düğmesi oradan sayar.
        app.buttons["15 saniye geri"].tap()
        let earlier = Int(scrubberValue(in: app).prefix { $0.isNumber }) ?? 0
        XCTAssertEqual(earlier, seconds - 15)
    }
}
