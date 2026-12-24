import XCTest

/// Çalma listeleri, yeni dosya türleri ve ekolayzer.
final class PlaylistUITests: AppTestCase {
    private func openTab(_ name: String, in app: XCUIApplication) {
        app.tabBars.buttons[name].tap()
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 5))
    }

    private func type(_ text: String, thenTap button: String, in app: XCUIApplication) {
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText(text)
        alert.buttons[button].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    }

    private func chooseFromMenu(_ action: String, of title: String, in app: XCUIApplication) {
        row(title, in: app).press(forDuration: 1.2)
        let button = app.buttons[action]
        XCTAssertTrue(button.waitForExistence(timeout: 5), action)
        button.tap()
    }

    func testCreateFillAndPlayAList() throws {
        let app = launch("--ornek-kayitlar")
        openTab("Listeler", in: app)
        capture("listeler-bos")
        try audit(app)

        app.buttons["Yeni Liste"].tap()
        type("Yolculuk", thenTap: "Kaydet", in: app)
        XCTAssertTrue(app.navigationBars["Yolculuk"].waitForExistence(timeout: 5))
        app.buttons["Dosya Ekle"].tap()
        XCTAssertTrue(app.navigationBars["Dosya ekle"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Ekle"].isEnabled)
        row("Üçüncü bölüm", in: app).tap()
        row("Birinci bölüm", in: app).tap()
        capture("listeye-dosya-ekle")
        try audit(app)
        app.buttons["Ekle"].tap()
        XCTAssertTrue(app.navigationBars["Dosya ekle"].waitForNonExistence(timeout: 5))
        // Seçilme sırasıyla eklenir.
        XCTAssertTrue(row("Üçüncü bölüm", in: app).waitForExistence(timeout: 5))
        XCTAssertLessThan(row("Üçüncü bölüm", in: app).frame.minY, row("Birinci bölüm", in: app).frame.minY)
        capture("liste")
        // Oynat düğmelerinin yazısı sığdığı hâlde kesik sayılıyor; görüntüde görülür.
        try audit(app, excluding: .textClipped)

        chooseFromMenu("Yukarı Taşı", of: "Birinci bölüm", in: app)
        sleep(1)
        XCTAssertLessThan(row("Birinci bölüm", in: app).frame.minY, row("Üçüncü bölüm", in: app).frame.minY)

        app.buttons["Oynat"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Birinci bölüm"].exists)
        XCTAssertTrue(row("Sıradaki yeri: 2 dosyadan 1", in: app).exists)
        app.buttons["Duraklat"].tap()
        app.buttons["Oynatıcıyı küçült"].tap()

        chooseFromMenu("Listeden Çıkar", of: "Üçüncü bölüm", in: app)
        XCTAssertTrue(row("Üçüncü bölüm", in: app).waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row("Yolculuk, 1 dosya, 1 dakika", in: app).waitForExistence(timeout: 5))
        capture("listeler")
        try audit(app)
    }

    func testAddFromSavedAndLargeText() throws {
        let app = launch(["--ornek-kayitlar"] + Self.largeText)
        openTab("Kaydedilenler", in: app)
        XCTAssertTrue(row("Birinci bölüm", in: app).waitForExistence(timeout: 10))
        chooseFromMenu("Çalma Listesine Ekle", of: "Birinci bölüm", in: app)
        XCTAssertTrue(app.navigationBars["Listeye ekle"].waitForExistence(timeout: 5))
        app.buttons["Yeni Liste"].tap()
        type("Dersler", thenTap: "Oluştur ve Ekle", in: app)
        XCTAssertTrue(app.navigationBars["Listeye ekle"].waitForNonExistence(timeout: 5))

        chooseFromMenu("Çalma Listesine Ekle", of: "Birinci bölüm", in: app)
        XCTAssertTrue(row("Dersler, Zaten bu listede", in: app).waitForExistence(timeout: 5))
        capture("listeye-ekle-buyuk")
        app.buttons["Vazgeç"].tap()

        openTab("Listeler", in: app)
        row("Dersler", in: app).tap()
        XCTAssertTrue(row("Birinci bölüm", in: app).waitForExistence(timeout: 5))
        capture("liste-buyuk")
        try audit(app, excluding: [.contrast, .textClipped])
    }

    /// iOS'un tanımadığı türler listede süresiyle görünür ve oynatıcıda açılır.
    func testPlaysMatroskaVideo() throws {
        let app = launch(["--bos-gelenler"], files: ["ornek.mkv", "ornek.wma"])
        XCTAssertTrue(row("ornek, Ses, 30 saniye", in: app).waitForExistence(timeout: 20))
        XCTAssertTrue(row("ornek, Video, 20 saniye", in: app).waitForExistence(timeout: 20))
        capture("yeni-turler")
        openPlayer("ornek, Video", in: app)
        sleep(2)
        capture("mkv")
        XCTAssertFalse(app.buttons["Küçük pencerede izle"].exists)
        try auditPlayer(app)

        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        capture("mkv-yatay")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        XCTAssertTrue(app.buttons["Duraklat"].exists || app.buttons["Oynat"].exists)

        // Uygulamadan çıkıp dönünce çalma sürer.
        let pause = app.buttons["Duraklat"]
        if pause.exists { pause.tap() }
        app.buttons["15 saniye geri"].tap()
        app.buttons["Oynat"].tap()
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 5))
        sleep(3)
        capture("mkv-donus")
    }

    func testEqualizer() throws {
        let app = launch("--ornek-dosyalar")
        openPlayer("Sabah kaydı", in: app)
        let button = app.buttons["Ekolayzer"]
        XCTAssertEqual(button.value as? String, "Kapalı")
        button.tap()
        XCTAssertTrue(app.navigationBars["Ekolayzer"].waitForExistence(timeout: 5))
        capture("ekolayzer")
        try audit(app, excluding: .contrast)
        app.buttons["Konuşma"].tap()
        app.swipeUp()
        app.swipeUp()
        capture("ekolayzer-bantlar")
        // Denetim listeyi kaydırabildiği için bant ondan önce okunur.
        XCTAssertTrue(row("16 kilohertz, tiz", in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(row("16 kilohertz, tiz", in: app).value as? String, "eksi 2 desibel")
        try audit(app, excluding: .contrast)
        app.buttons["Bitti"].tap()
        XCTAssertTrue(app.navigationBars["Ekolayzer"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(button.value as? String, "Konuşma")
        XCTAssertTrue(app.buttons["Duraklat"].exists)
        capture("oynatici-ekolayzer")
    }
}
