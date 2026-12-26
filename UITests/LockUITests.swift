import XCTest

/// Kilitli klasör ve çalma listeleri. Face ID'nin yerine `--kimlik` geçer.
final class LockUITests: AppTestCase {
    private func type(_ text: String, thenTap button: String, in app: XCUIApplication) {
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText(text)
        alert.buttons[button].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    }

    private func chooseFromMenu(_ action: String, of title: String, in app: XCUIApplication, capturing name: String? = nil) {
        row(title, in: app).press(forDuration: 1.2)
        let button = app.buttons[action]
        XCTAssertTrue(button.waitForExistence(timeout: 5), action)
        if let name { capture(name) }
        button.tap()
    }

    private func leaveAndReturn(_ app: XCUIApplication) {
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
    }

    private func goBack(in app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    func testLockedFolder() throws {
        // Kilitlerken doğrulanır, ilk açışta vazgeçilir, sonra hep doğrulanır.
        let app = launch("--ornek-kayitlar", "--kimlik=101")
        app.tabBars.buttons["Kaydedilenler"].tap()
        XCTAssertTrue(row("İkinci bölüm", in: app).waitForExistence(timeout: 10))
        app.buttons["Sıralama ve klasör"].tap()
        app.buttons["Yeni Klasör"].tap()
        type("Dersler", thenTap: "Kaydet", in: app)
        chooseFromMenu("Klasöre Taşı", of: "İkinci bölüm", in: app)
        XCTAssertTrue(app.navigationBars["Klasöre taşı"].waitForExistence(timeout: 5))
        app.buttons["Dersler"].tap()
        let folder = row("Dersler, Klasör, 1 dosya", in: app)
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        folder.tap()
        XCTAssertTrue(app.navigationBars["Dersler"].waitForExistence(timeout: 5))
        goBack(in: app)
        XCTAssertTrue(folder.waitForExistence(timeout: 5), "Tek Geri ile ana listeye dönülmeli")

        chooseFromMenu("Kilitle", of: "Dersler", in: app)
        let alert = app.alerts["Klasör kilitlensin mi?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        capture("kilitleme-onayi")
        alert.buttons["Kilitle"].tap()
        let locked = row("Dersler, Kilitli klasör", in: app)
        XCTAssertTrue(locked.waitForExistence(timeout: 5))
        capture("kilitli-klasor-satiri")
        try audit(app)

        locked.tap()
        let unlock = app.buttons["Kilidi Aç"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 5))
        XCTAssertFalse(row("İkinci bölüm", in: app).exists)
        capture("kilit-ekrani")
        try audit(app)
        unlock.tap()
        XCTAssertTrue(row("İkinci bölüm", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(unlock.exists)

        // Uygulamadan çıkınca yeniden kilitlenir.
        leaveAndReturn(app)
        XCTAssertTrue(unlock.waitForExistence(timeout: 5))
        XCTAssertFalse(row("İkinci bölüm", in: app).exists)
        unlock.tap()
        XCTAssertTrue(row("İkinci bölüm", in: app).waitForExistence(timeout: 5))
        goBack(in: app)
        XCTAssertTrue(row("Dersler, Klasör, 1 dosya, kilidi açık", in: app).waitForExistence(timeout: 5))

        // Uygulamadan çıkmadan da kilitlenir; açılırken yine kimlik sorulur.
        chooseFromMenu("Şimdi Kilitle", of: "Dersler", in: app, capturing: "simdi-kilitle")
        XCTAssertTrue(locked.waitForExistence(timeout: 5))
        locked.tap()
        XCTAssertTrue(row("İkinci bölüm", in: app).waitForExistence(timeout: 5))
        goBack(in: app)
        XCTAssertTrue(row("Dersler, Klasör, 1 dosya, kilidi açık", in: app).waitForExistence(timeout: 5))

        leaveAndReturn(app)
        XCTAssertTrue(locked.waitForExistence(timeout: 5))
        let field = app.searchFields.firstMatch
        field.tap()
        field.typeText("ikinci")
        XCTAssertTrue(row("Aramaya uyan dosya yok. Kilitli klasörlerin", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(row("İkinci bölüm", in: app).exists)
        capture("kilitli-arama")
    }

    func testLockedPlaylist() throws {
        let app = launch(["--ornek-kayitlar", "--kimlik=1", "--koyu"])
        app.tabBars.buttons["Kaydedilenler"].tap()
        XCTAssertTrue(row("Birinci bölüm", in: app).waitForExistence(timeout: 10))
        chooseFromMenu("Çalma Listesine Ekle", of: "Birinci bölüm", in: app)
        XCTAssertTrue(app.navigationBars["Listeye ekle"].waitForExistence(timeout: 5))
        app.buttons["Yeni Liste"].tap()
        type("Yolculuk", thenTap: "Oluştur ve Ekle", in: app)
        XCTAssertTrue(app.navigationBars["Listeye ekle"].waitForNonExistence(timeout: 5))

        app.tabBars.buttons["Listeler"].tap()
        XCTAssertTrue(row("Yolculuk, 1 dosya", in: app).waitForExistence(timeout: 5))
        chooseFromMenu("Kilitle", of: "Yolculuk", in: app)
        app.alerts["Liste kilitlensin mi?"].buttons["Kilitle"].tap()
        XCTAssertTrue(row("Yolculuk, Kilitli liste", in: app).waitForExistence(timeout: 5))
        capture("kilitli-liste")
        row("Yolculuk, Kilitli liste", in: app).tap()
        XCTAssertTrue(row("Birinci bölüm", in: app).waitForExistence(timeout: 5))
        goBack(in: app)
        XCTAssertTrue(row("Yolculuk, 1 dosya, 1 dakika, kilidi açık", in: app).waitForExistence(timeout: 5))

        chooseFromMenu("Şimdi Kilitle", of: "Yolculuk", in: app)
        XCTAssertTrue(row("Yolculuk, Kilitli liste", in: app).waitForExistence(timeout: 5))

        chooseFromMenu("Oynat", of: "Yolculuk", in: app)
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 15))
        app.buttons["Duraklat"].tap()
        app.buttons["Oynatıcıyı küçült"].tap()
        XCTAssertTrue(row("Yolculuk, 1 dosya, 1 dakika, kilidi açık", in: app).waitForExistence(timeout: 5))

        chooseFromMenu("Kilidi Kaldır", of: "Yolculuk", in: app)
        XCTAssertTrue(row("Yolculuk, 1 dosya, 1 dakika, kilidi açık", in: app).waitForNonExistence(timeout: 5))
        leaveAndReturn(app)
        XCTAssertTrue(row("Yolculuk, 1 dosya, 1 dakika", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(row("Yolculuk, Kilitli liste", in: app).exists)
    }
}
