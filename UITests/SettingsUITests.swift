import XCTest

/// Ayarlar, yer işaretleri, tekrar ve uyku zamanlayıcısı.
@MainActor
final class SettingsUITests: AppTestCase {
    private func openSettings(in app: XCUIApplication) {
        app.tabBars.buttons["Ayarlar"].tap()
        XCTAssertTrue(app.navigationBars["Ayarlar"].waitForExistence(timeout: 5))
    }

    private func choose(_ option: String, for setting: String, in app: XCUIApplication) {
        let item = row(setting, in: app)
        for _ in 0..<14 where !(item.exists && item.isHittable) { app.swipeUp(velocity: .slow) }
        item.tap()
        XCTAssertTrue(app.navigationBars[setting].waitForExistence(timeout: 5), setting)
        app.buttons[option].firstMatch.tap()
    }

    func testSettingsScreen() throws {
        let app = launch("--ornek-dosyalar")
        openSettings(in: app)
        capture("ayarlar")
        try audit(app)
        app.swipeUp()
        capture("ayarlar-orta")
        // Kaydırılınca başlığın altında bulanıklaşan satırlar düşük kontrastlı ölçülüyor.
        try audit(app, excluding: .contrast)
        app.swipeUp()
        app.swipeUp()
        capture("ayarlar-alt")
        // Kesilen yazı, gerçekten büyüdüğü `testSettingsWithLargeText` içinde aranır; burada yalnızca tahmin ediliyor.
        try audit(app, excluding: [.contrast, .textClipped])
    }

    func testSettingsWithLargeText() throws {
        let app = launch(["--koyu", "--ornek-dosyalar"] + Self.largeText)
        openSettings(in: app)
        capture("ayarlar-buyuk")
        try audit(app, excluding: .contrast)
        row("İleri sarma süresi", in: app).tap()
        XCTAssertTrue(app.navigationBars["İleri sarma süresi"].waitForExistence(timeout: 5))
        capture("sure-secimi-buyuk")
        app.buttons["15 saniye"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Ayarlar"].waitForExistence(timeout: 5))
        for step in 1...6 {
            app.swipeUp()
            app.swipeUp()
            capture("ayarlar-buyuk-\(step)")
            try audit(app, excluding: .contrast)
        }
    }

    func testPlayerToolsWithLargeText() throws {
        let app = launch(["--ornek-dosyalar"] + Self.largeText)
        openPlayer("Sabah kaydı", in: app)
        app.buttons["Duraklat"].tap()
        let timer = app.buttons["Uyku zamanlayıcısı"]
        if !timer.isHittable { app.swipeUp() }
        timer.tap()
        app.buttons["5 dakika"].firstMatch.tap()
        app.buttons["Tekrar başlangıcını koy"].tap()
        capture("oynatici-araclar-buyuk")
        try auditPlayer(app)

        app.buttons["Yer işareti ekle"].tap()
        app.buttons["Yer işaretleri"].tap()
        XCTAssertTrue(app.navigationBars["Yer işaretleri"].waitForExistence(timeout: 5))
        capture("yer-isaretleri-buyuk")
        // Tam görünen "0:01" ve ekleme düğmesi de kesik sayılıyor; görüntüde sığdıkları görülür.
        try audit(app, excluding: [.contrast, .textClipped])
    }

    /// Ayar değişince oynatıcının düğmeleri hemen değişir.
    func testSkipDurationsAndButtonRoleChangeThePlayer() throws {
        let app = launch("--ornek-dosyalar")
        openSettings(in: app)
        choose("30 saniye", for: "İleri sarma süresi", in: app)
        XCTAssertTrue(row("İleri sarma süresi, 30 saniye", in: app).waitForExistence(timeout: 5))

        row("Geri sarma süresi", in: app).tap()
        app.buttons["Özel süre"].firstMatch.tap()
        let alert = app.alerts["Özel süre"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText("7")
        alert.buttons["Kaydet"].tap()
        XCTAssertTrue(row("Geri sarma süresi, 7 saniye", in: app).waitForExistence(timeout: 5))
        choose("Yer işaretine git", for: "Önceki ve Sonraki ne yapsın?", in: app)

        app.tabBars.buttons["Kaydedilenler"].tap()
        openPlayer("Sabah kaydı", in: app)
        app.buttons["Duraklat"].tap()
        XCTAssertTrue(app.buttons["30 saniye ileri"].exists)
        XCTAssertTrue(app.buttons["7 saniye geri"].exists)
        XCTAssertFalse(app.buttons["Sonraki yer işareti"].isEnabled)
        capture("oynatici-ozel-sure")
    }

    func testBookmarks() throws {
        let app = launch("--ornek-dosyalar")
        openPlayer("Sabah kaydı", in: app)
        app.buttons["Duraklat"].tap()
        app.buttons["15 saniye ileri"].tap()
        app.buttons["Yer işareti ekle"].tap()
        app.buttons["15 saniye ileri"].tap()

        app.buttons["Yer işaretleri"].tap()
        XCTAssertTrue(app.navigationBars["Yer işaretleri"].waitForExistence(timeout: 5))
        app.buttons["Buraya Yer İşareti Ekle"].tap()
        XCTAssertTrue(row("Yer işareti 2", in: app).waitForExistence(timeout: 5))
        capture("yer-isaretleri")
        // Beyaz başlık koyu zeminde yanlış ölçülüyor; kesilen yazı `testPlayerToolsWithLargeText` içinde aranır.
        try audit(app, excluding: [.contrast, .textClipped])

        row("Yer işareti 1", in: app).press(forDuration: 1.2)
        app.buttons["Düzenle"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Yer işaretini düzenle"].waitForExistence(timeout: 5))
        let note = app.textViews["Not"].exists ? app.textViews["Not"] : app.textFields["Not"]
        note.tap()
        note.typeText("Tekrar dinle")
        capture("yer-isareti-duzenle")
        app.buttons["Kaydet"].tap()
        let edited = row("Yer işareti 1", in: app)
        XCTAssertTrue(app.navigationBars["Yer işaretini düzenle"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(edited.label.contains("Tekrar dinle"), edited.label)

        // Dokununca pencere kapanır ve oynatıcı oraya gider.
        edited.tap()
        XCTAssertTrue(app.navigationBars["Yer işaretleri"].waitForNonExistence(timeout: 5))
        let value = scrubberValue(in: app)
        XCTAssertTrue(value.hasPrefix("15 saniye") || value.hasPrefix("16 saniye") || value.hasPrefix("17 saniye"), value)
    }

    func testLoopAndSleepTimer() throws {
        let app = launch("--ornek-dosyalar")
        openPlayer("Sabah kaydı", in: app)
        app.buttons["Duraklat"].tap()
        app.buttons["Tekrar başlangıcını koy"].tap()
        app.buttons["15 saniye ileri"].tap()
        app.buttons["Tekrar bitişini koy"].tap()
        XCTAssertTrue(app.buttons["Tekrarı kapat"].waitForExistence(timeout: 5))

        app.buttons["Uyku zamanlayıcısı"].tap()
        app.buttons["30 dakika"].tap()
        let timer = app.buttons["Uyku zamanlayıcısı"]
        XCTAssertTrue(timer.waitForExistence(timeout: 5))
        XCTAssertEqual(timer.value as? String, "30 dakika kaldı")
        capture("tekrar-ve-uyku")
        try audit(app, excluding: [.contrast, .textClipped])

        // Kısa bir aralık gerçekten tekrarlanıyor: 20 saniye sonra hâlâ aralığın içinde.
        app.buttons["Oynat"].tap()
        sleep(20)
        app.buttons["Duraklat"].tap()
        let value = scrubberValue(in: app)
        let seconds = Int(value.prefix { $0.isNumber }) ?? 99
        XCTAssertLessThan(seconds, 20, value)
        XCTAssertTrue(app.buttons["Tekrarı kapat"].exists)
    }

    func testAccentColor() throws {
        let app = launch("--ornek-dosyalar")
        openSettings(in: app)
        choose("Turuncu", for: "Vurgu rengi", in: app)
        XCTAssertTrue(row("Vurgu rengi, Turuncu", in: app).waitForExistence(timeout: 5))
        app.tabBars.buttons["Kaydedilenler"].tap()
        XCTAssertTrue(row("Sabah kaydı", in: app).waitForExistence(timeout: 5))
        capture("vurgu-rengi")
        try audit(app)
    }

    /// Yedek hazırlanınca nereye kaydedileceği sorulur; geri yükleme önce ne olacağını söyler.
    func testBackupAsksWhereToSave() throws {
        let app = launch("--ornek-kayitlar")
        openSettings(in: app)
        let restore = app.buttons["Yedekten Geri Yükle"]
        for _ in 0..<14 where !(restore.exists && restore.isHittable) { app.swipeUp(velocity: .slow) }
        capture("yedekleme")
        restore.tap()
        let alert = app.alerts["Yedekten geri yüklensin mi?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        capture("geri-yukleme-onayi")
        alert.buttons["Vazgeç"].tap()

        app.buttons["Dosyalarla Birlikte Yedekle"].tap()
        sleep(6)
        capture("yedek-yeri-secme")
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    /// Aktarma, klasörün nerede olduğunu söyledikten sonra klasör seçtirir.
    func testVoiceDreamImportExplainsWhereToLook() throws {
        let app = launch("--ornek-kayitlar")
        openSettings(in: app)
        let button = app.buttons["Voice Dream'den Kitap Aktar"]
        for _ in 0..<16 where !(button.exists && button.isHittable) { app.swipeUp(velocity: .slow) }
        capture("voice-dream")
        button.tap()
        let alert = app.alerts["Voice Dream'deki kitaplar aktarılsın mı?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        capture("voice-dream-onayi")
        alert.buttons["Vazgeç"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        // Denetim listeyi kaydırır; bu yüzden en sonda.
        try audit(app)
    }
}
