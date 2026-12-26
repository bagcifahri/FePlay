import XCTest

/// Kaydedilenler: ekleme, düzenleme, klasörler, sıralama.
final class SavedUITests: AppTestCase {
    private func openSaved(in app: XCUIApplication) {
        app.tabBars.buttons["Kaydedilenler"].tap()
        XCTAssertTrue(app.navigationBars["Kaydedilenler"].waitForExistence(timeout: 5))
    }

    private func launchWithSavedFiles(_ arguments: [String] = []) -> XCUIApplication {
        let app = launch(["--ornek-kayitlar"] + arguments)
        openSaved(in: app)
        XCTAssertTrue(row("Birinci bölüm", in: app).waitForExistence(timeout: 10))
        return app
    }

    private func chooseFromMenu(_ action: String, of title: String, in app: XCUIApplication) {
        row(title, in: app).press(forDuration: 1.2)
        let button = app.buttons[action]
        XCTAssertTrue(button.waitForExistence(timeout: 5), action)
        button.tap()
    }

    private func type(_ text: String, thenTap button: String, in app: XCUIApplication) {
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText(text)
        alert.buttons[button].tap()
        // Ardından bir hata uyarısı gelebilir; yalnızca ad sorusunun kapanması beklenir.
        XCTAssertTrue(alert.textFields.firstMatch.waitForNonExistence(timeout: 5))
    }

    private func isAbove(_ first: String, _ second: String, in app: XCUIApplication) -> Bool {
        row(first, in: app).frame.minY < row(second, in: app).frame.minY
    }

    func testSaveFromPlayerSurvivesRestart() throws {
        var app = launch("--bos", "--disaridan-ac")
        openSaved(in: app)
        XCTAssertTrue(row("Henüz kaydedilen dosya yok", in: app).waitForExistence(timeout: 5))
        capture("kaydedilenler-bos")
        try audit(app)

        app.tabBars.buttons["Son Açılanlar"].tap()
        sendFiles()
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 15), "Oynatıcı açılmadı")
        app.buttons["Duraklat"].tap()
        app.buttons["Kaydedilenlere ekle"].tap()
        // Dışarıdan açılan dosyanın kendisi değil, kopyası silinir.
        XCTAssertTrue(app.buttons["Kaydedilenlerden sil"].waitForExistence(timeout: 10))
        capture("oynatici-kaydedildi")
        app.buttons["Oynatıcıyı küçült"].tap()
        let recent = NSPredicate(format: "label BEGINSWITH 'Gelen kayıt, ' AND label CONTAINS 'kaydedildi'")
        XCTAssertTrue(app.descendants(matching: .any).matching(recent).firstMatch.waitForExistence(timeout: 10))

        openSaved(in: app)
        XCTAssertTrue(row("Gelen kayıt, ", in: app).waitForExistence(timeout: 5))
        app.terminate()

        // Dosya ve süresi hatırlanır.
        app = launch()
        let saved = row("Gelen kayıt, ", in: app)
        XCTAssertTrue(app.navigationBars["Kaydedilenler"].waitForExistence(timeout: 10))
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        XCTAssertTrue(saved.label.contains("1 dakika 5 saniye"), saved.label)
        openPlayer("Gelen kayıt, ", in: app)
        XCTAssertTrue(app.buttons["Sil"].exists)
        XCTAssertFalse(app.buttons["Kaydedilenlere ekle"].exists)
    }

    /// Oynatıcı kapanmadan silinir; sıradaki dosyaya geçilir, dosya kalmayınca listeye dönülür.
    func testDeleteFromPlayer() throws {
        let app = launchWithSavedFiles()
        openPlayer("Birinci bölüm", in: app)
        app.buttons["Duraklat"].tap()
        capture("oynatici-sil")
        let alert = app.alerts["Dosya silinsin mi?"]
        app.buttons["Sil"].tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        capture("oynatici-silme-onayi")
        alert.buttons["Vazgeç"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Birinci bölüm"].exists)

        for next in ["İkinci bölüm", "Üçüncü bölüm"] {
            app.buttons["Sil"].tap()
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            alert.buttons["Sil"].tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts[next].waitForExistence(timeout: 10), next)
            XCTAssertTrue(app.buttons["Oynatıcıyı küçült"].exists)
        }
        capture("oynatici-sildikten-sonra")
        app.buttons["Sil"].tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Sil"].tap()
        XCTAssertTrue(app.buttons["Oynatıcıyı küçült"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(row("Henüz kaydedilen dosya yok", in: app).waitForExistence(timeout: 5))
        capture("oynaticidan-hepsi-silindi")
    }

    func testProgressAndFileInfo() throws {
        let app = launchWithSavedFiles()
        openPlayer("İkinci bölüm", in: app)
        app.buttons["Duraklat"].tap()
        app.buttons["15 saniye ileri"].tap()
        app.buttons["Oynatıcıyı küçült"].tap()
        capture("satirda-kalinan-yer-calarken")
        // Küçük oynatıcıda da aynı ad yazar; kapanınca konum satırda kalmalı.
        app.buttons["Oynatmayı bitir"].tap()
        XCTAssertTrue(app.buttons["Oynatmayı bitir"].waitForNonExistence(timeout: 5))
        let item = row("İkinci bölüm, ", in: app)
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        let progress = NSPredicate(format: "label CONTAINS 'saniye, toplam 1 dakika 1 saniye, yüzde '")
        expectation(for: progress, evaluatedWith: item)
        waitForExpectations(timeout: 10)
        XCTAssertFalse(item.label.contains("kB") || item.label.contains("MB"), item.label)
        capture("satirda-kalinan-yer")
        try audit(app)

        chooseFromMenu("Dosya Bilgisi", of: "İkinci bölüm", in: app)
        XCTAssertTrue(app.navigationBars["Dosya bilgisi"].waitForExistence(timeout: 5))
        for line in ["Tür, Ses", "Format, WAV", "Büyüklük, ", "Süre, 1 dakika 1 saniye", "Kalınan yer, "] {
            XCTAssertTrue(row(line, in: app).waitForExistence(timeout: 5), line)
        }
        capture("dosya-bilgisi")
        try audit(app, excluding: .contrast)
        let codec = row("Ses kodlaması, PCM", in: app)
        for _ in 0..<6 where !codec.exists { app.swipeUp() }
        XCTAssertTrue(codec.waitForExistence(timeout: 10))
        capture("dosya-bilgisi-alt")
        app.buttons["Bitti"].tap()
        XCTAssertTrue(app.navigationBars["Dosya bilgisi"].waitForNonExistence(timeout: 5))
    }

    func testFileInfoWithLargeText() throws {
        let app = launchWithSavedFiles(Self.largeText)
        chooseFromMenu("Dosya Bilgisi", of: "Birinci bölüm", in: app)
        XCTAssertTrue(app.navigationBars["Dosya bilgisi"].waitForExistence(timeout: 5))
        capture("dosya-bilgisi-buyuk")
        try audit(app, excluding: .contrast)
    }

    func testRenameAndMoveToFolder() throws {
        let app = launchWithSavedFiles()
        capture("kaydedilenler")
        try audit(app)

        chooseFromMenu("Yeniden Adlandır", of: "Birinci bölüm", in: app)
        type(" yeni", thenTap: "Kaydet", in: app)
        XCTAssertTrue(row("Birinci bölüm yeni", in: app).waitForExistence(timeout: 5))

        app.buttons["Sıralama ve klasör"].tap()
        app.buttons["Yeni Klasör"].tap()
        type("Dersler", thenTap: "Kaydet", in: app)
        XCTAssertTrue(row("Dersler, Boş klasör", in: app).waitForExistence(timeout: 5))

        // Aynı ad ikinci kez kabul edilmez ve nedeni söylenir.
        app.buttons["Sıralama ve klasör"].tap()
        app.buttons["Yeni Klasör"].tap()
        type("Dersler", thenTap: "Kaydet", in: app)
        XCTAssertTrue(app.alerts["Bir sorun oluştu"].waitForExistence(timeout: 5))
        app.alerts.buttons["Tamam"].tap()

        chooseFromMenu("Klasöre Taşı", of: "İkinci bölüm", in: app)
        XCTAssertTrue(app.navigationBars["Klasöre taşı"].waitForExistence(timeout: 5))
        capture("klasore-tasi")
        try audit(app)
        app.buttons["Dersler"].tap()
        XCTAssertTrue(row("Dersler, Klasör, 1 dosya", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(row("İkinci bölüm", in: app).waitForNonExistence(timeout: 5))
        capture("kaydedilenler-klasorlu")

        row("Dersler", in: app).tap()
        XCTAssertTrue(app.navigationBars["Dersler"].waitForExistence(timeout: 5))
        XCTAssertTrue(row("İkinci bölüm", in: app).waitForExistence(timeout: 5))
    }

    func testReorderWithMenuAndByDragging() {
        let app = launchWithSavedFiles()
        XCTAssertTrue(isAbove("Birinci bölüm", "İkinci bölüm", in: app))
        chooseFromMenu("Yukarı Taşı", of: "İkinci bölüm", in: app)
        sleep(1)
        XCTAssertTrue(isAbove("İkinci bölüm", "Birinci bölüm", in: app))

        app.buttons["Düzenle"].tap()
        sleep(1)
        let last = row("Üçüncü bölüm", in: app).frame
        let first = row("İkinci bölüm", in: app).frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let handle = app.frame.width - 40
        origin.withOffset(CGVector(dx: handle, dy: last.midY))
            .press(
                forDuration: 1,
                thenDragTo: origin.withOffset(CGVector(dx: handle, dy: first.minY)),
                withVelocity: .slow,
                thenHoldForDuration: 1
            )
        sleep(1)
        capture("siralama")
        XCTAssertTrue(isAbove("Üçüncü bölüm", "İkinci bölüm", in: app))
    }

    func testSelectAndDelete() throws {
        let app = launchWithSavedFiles()
        app.buttons["Düzenle"].tap()
        XCTAssertFalse(app.buttons["Sil"].isEnabled)
        row("Birinci bölüm", in: app).tap()
        row("Üçüncü bölüm", in: app).tap()
        XCTAssertTrue(app.staticTexts["2 dosya seçildi"].waitForExistence(timeout: 5))
        capture("coklu-secim")
        try audit(app)

        app.buttons["Paylaş"].tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 15))
        capture("paylasma")
        app.terminate()

        let again = launchWithSavedFiles()
        again.buttons["Düzenle"].tap()
        row("Birinci bölüm", in: again).tap()
        row("Üçüncü bölüm", in: again).tap()
        again.buttons["Sil"].tap()
        let alert = again.alerts["2 dosya silinsin mi?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Sil"].tap()
        XCTAssertTrue(row("Birinci bölüm", in: again).waitForNonExistence(timeout: 5))
        XCTAssertTrue(row("İkinci bölüm", in: again).exists)
    }

    func testSearchAndLargeText() throws {
        let app = launchWithSavedFiles(["--koyu"] + Self.largeText)
        capture("kaydedilenler-koyu-buyuk")
        // Son satır sekme çubuğunun altında solar ve düşük kontrastlı ölçülür.
        // Aynı satırın koyu renkleri `testLargeTextInDarkMode` içinde ölçülüyor.
        try audit(app, excluding: .contrast)

        chooseFromMenu("Klasöre Taşı", of: "Birinci bölüm", in: app)
        XCTAssertTrue(app.navigationBars["Klasöre taşı"].waitForExistence(timeout: 5))
        capture("klasore-tasi-buyuk")
        app.buttons["Vazgeç"].tap()

        let field = app.searchFields.firstMatch
        field.tap()
        field.typeText("ikinci")
        XCTAssertTrue(row("Birinci bölüm", in: app).waitForNonExistence(timeout: 5))
        XCTAssertTrue(row("İkinci bölüm", in: app).exists)
    }
}
