import XCTest

/// Açılış ekranı, Son Açılanlar ve oynatıcı.
@MainActor
final class HomeUITests: AppTestCase {
    func testNoRecents() throws {
        let app = launch("--bos")
        app.tabBars.buttons["Son Açılanlar"].tap()
        XCTAssertTrue(row("Henüz açılan dosya yok", in: app).waitForExistence(timeout: 10))
        capture("son-acilanlar-bos")
        try audit(app)
    }

    /// Paylaşılan dosyalar açılışta Kaydedilenler'e taşınır, Son Açılanlar'da görünmez.
    func testSharedFilesGoToSaved() throws {
        let app = launch("--ornek-dosyalar")
        let sample = row("Sabah kaydı", in: app)
        XCTAssertTrue(sample.waitForExistence(timeout: 10))

        let complete = NSPredicate(format: "label CONTAINS 'Ses' AND label CONTAINS '1 dakika 12 saniye'")
        expectation(for: complete, evaluatedWith: sample)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.navigationBars["Kaydedilenler"].exists)
        XCTAssertFalse(app.tabBars.buttons["Gelenler"].exists)
        capture("paylasilanlar-kaydedildi")
        try audit(app)
        app.tabBars.buttons["Son Açılanlar"].tap()
        XCTAssertTrue(row("Henüz açılan dosya yok", in: app).waitForExistence(timeout: 5))
    }

    func testDeleteAsksFirst() {
        let app = launch("--ornek-dosyalar")
        let sample = row("Sabah kaydı", in: app)
        XCTAssertTrue(sample.waitForExistence(timeout: 10))

        sample.swipeLeft()
        app.buttons["Sil"].firstMatch.tap()
        let alert = app.alerts["Dosya silinsin mi?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        capture("silme-onayi")
        alert.buttons["Sil"].tap()
        XCTAssertTrue(sample.waitForNonExistence(timeout: 5))
    }

    func testLargeTextInDarkMode() throws {
        let app = launch(["--koyu", "--ornek-dosyalar"] + Self.largeText)
        XCTAssertTrue(row("Sabah kaydı", in: app).waitForExistence(timeout: 10))
        capture("koyu-buyuk-yazi")
        try audit(app)
    }

    func testTextGrowsWithSystemSize() {
        let labels = ["Sabah kaydı", "Uzun adıyla"]

        func heights(_ app: XCUIApplication) -> [String: CGFloat] {
            XCTAssertTrue(row("Sabah kaydı", in: app).waitForExistence(timeout: 10))
            var result: [String: CGFloat] = [:]
            for label in labels {
                let element = row(label, in: app)
                if !element.exists { app.swipeUp() }
                XCTAssertTrue(element.waitForExistence(timeout: 5), label)
                result[label] = element.frame.height
            }
            return result
        }

        let normal = heights(launch("--ornek-dosyalar"))
        let large = heights(launch(["--ornek-dosyalar"] + Self.largeText))
        for label in labels {
            XCTAssertGreaterThan(large[label] ?? 0, (normal[label] ?? .infinity) * 1.4, label)
        }
    }

    // MARK: Oynatıcı

    func testPlayerControls() throws {
        let app = launch("--ornek-dosyalar")
        // Listenin ilk dosyası: Önceki düğmesi her zaman başa döner.
        openPlayer(Self.longTitle, in: app)
        app.buttons["Duraklat"].tap()
        XCTAssertTrue(app.buttons["Oynat"].waitForExistence(timeout: 5))
        XCTAssertTrue(scrubberValue(in: app).hasSuffix("toplam 1 dakika 12 saniye"), scrubberValue(in: app))
        capture("oynatici")
        try auditPlayer(app)

        // Duraklatılmışken konum yalnızca düğmelerle değişir.
        app.buttons["Önceki"].tap()
        XCTAssertTrue(scrubberValue(in: app).hasPrefix("0 saniye"), scrubberValue(in: app))
        app.buttons["15 saniye ileri"].tap()
        app.buttons["15 saniye ileri"].tap()
        app.buttons["15 saniye geri"].tap()
        XCTAssertTrue(scrubberValue(in: app).hasPrefix("15 saniye"), scrubberValue(in: app))
        XCTAssertEqual(app.buttons["Hız"].value as? String, "1 kat")
    }

    func testMiniPlayer() throws {
        let app = launch("--ornek-dosyalar")
        openPlayer("Sabah kaydı", in: app)
        app.buttons["Oynatıcıyı küçült"].tap()
        let miniPlayer = app.buttons["Oynatıcı, Sabah kaydı"]
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Oynatıcıyı küçült"].waitForNonExistence(timeout: 5))
        app.buttons["Duraklat"].tap()
        XCTAssertTrue(app.buttons["Oynat"].waitForExistence(timeout: 5))
        capture("mini-oynatici")
        try audit(app)

        miniPlayer.tap()
        XCTAssertTrue(app.buttons["Oynatıcıyı küçült"].waitForExistence(timeout: 5))
        app.buttons["Oynatıcıyı küçült"].tap()
        app.buttons["Oynatmayı bitir"].tap()
        XCTAssertTrue(miniPlayer.waitForNonExistence(timeout: 5))
    }

    func testPlayerWithLargeText() throws {
        let app = launch(["--ornek-dosyalar"] + Self.largeText)
        openPlayer(Self.longTitle, in: app)
        app.buttons["Duraklat"].tap()
        capture("oynatici-buyuk-yazi")
        try auditPlayer(app)
    }

    func testVideo() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch("--ornek-video")
        openPlayer("Deniz kıyısı", in: app)
        app.buttons["Duraklat"].tap()
        XCTAssertTrue(app.buttons["Oynat"].waitForExistence(timeout: 5))
        capture("video")
        try auditPlayer(app)

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["Oynat"].waitForExistence(timeout: 5))
        sleep(1)
        capture("video-yatay")
        try auditPlayer(app)

        // Oynarken kontroller gizlenir, dokununca geri gelir.
        app.buttons["Oynat"].tap()
        XCTAssertTrue(app.buttons["Duraklat"].waitForNonExistence(timeout: 12))
        capture("video-yatay-kontrolsuz")
        app.buttons["Kontrolleri göster"].tap()
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 5))
    }

    func testOpenMenu() {
        let app = launch("--bos")
        app.tabBars.buttons["Son Açılanlar"].tap()
        app.buttons["Dosya aç"].tap()
        XCTAssertTrue(app.buttons["Dosyalar'dan Aç"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Fotoğraflar'dan Aç"].exists)
        capture("dosya-ac-menusu")
    }
}
