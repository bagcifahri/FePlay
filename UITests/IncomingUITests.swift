import XCTest

/// Paylaşım ekranı ve başka uygulamadan açılan dosyalar.
@MainActor
final class IncomingUITests: AppTestCase {
    func testShareScreen() throws {
        let app = launch("--bos-gelenler", "--paylasim-ekrani")
        XCTAssertTrue(row("Dosya eklendi", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(row("Notlar.txt, Ses ya da video dosyası değil", in: app).exists)
        XCTAssertTrue(app.buttons["Bitti"].exists)
        XCTAssertTrue(app.buttons["Şimdi Oynat"].exists)
        capture("paylasim-sonucu")
        try audit(app)

        app.buttons["Klasör, Seçilmedi"].tap()
        XCTAssertTrue(app.navigationBars["Klasör seç"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Klasör seçme"].isSelected)
        XCTAssertTrue(app.buttons["Günlük, kilitli"].exists)
        capture("paylasim-klasor")
        try audit(app)
        app.buttons["Dersler"].tap()
        XCTAssertTrue(app.buttons["Klasör, Dersler"].waitForExistence(timeout: 5))

        app.buttons["Çalma listeleri, Seçilmedi"].tap()
        XCTAssertTrue(app.navigationBars["Çalma listesi seç"].waitForExistence(timeout: 5))
        app.buttons["Spor"].tap()
        app.buttons["Yolculuk"].tap()
        XCTAssertTrue(app.buttons["Yolculuk"].isSelected)
        capture("paylasim-listeler")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["Çalma listeleri, Spor ve Yolculuk"].waitForExistence(timeout: 5))
        let place = "Dersler klasörüne, ayrıca Spor ve Yolculuk listelerine eklenecek"
        let result = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", place)).firstMatch
        XCTAssertTrue(result.exists)
        capture("paylasim-secildi")
    }

    func testShareScreenWithLargeText() throws {
        let app = launch(["--koyu", "--bos-gelenler", "--paylasim-ekrani"] + Self.largeText)
        XCTAssertTrue(row("Dosya eklendi", in: app).waitForExistence(timeout: 10))
        capture("paylasim-sonucu-buyuk")
        // Diğer denetimler yazı boyutunu değiştirip ekranı kaydırıyor; karşıtlık o zaman yanlış ölçülüyor.
        try audit(app, excluding: .all.subtracting(.contrast))
        try audit(app, excluding: .contrast)
    }

    /// Gerçek paylaşma menüsünden eklentiye, oradan "Şimdi Oynat" ile oynatıcıya.
    func testPlayNowFromTheShareSheet() throws {
        let app = launch("--ornek-kayitlar")
        app.tabBars.buttons["Kaydedilenler"].tap()
        let sample = row("Birinci bölüm", in: app)
        XCTAssertTrue(sample.waitForExistence(timeout: 10))
        sample.press(forDuration: 1.2)
        app.buttons["Paylaş"].firstMatch.tap()

        let target = app.cells["FePlay"].firstMatch
        let isListed = target.waitForExistence(timeout: 20)
        sleep(2)
        capture("paylasma-menusu")
        try XCTSkipUnless(isListed, "Test telefonu FePlay'i paylaşma menüsünde göstermedi")
        target.tap()

        let play = app.buttons["Şimdi Oynat"]
        XCTAssertTrue(play.waitForExistence(timeout: 20), "Paylaşım penceresi açılmadı")
        capture("paylasim-penceresi")
        play.tap()
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 20), "Oynatıcı açılmadı")
        XCTAssertTrue(row("Birinci bölüm", in: app).exists)
        capture("simdi-oynat")
        app.buttons["Oynatıcıyı küçült"].tap()
        XCTAssertTrue(app.buttons["Oynatıcı, Birinci bölüm"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Şimdi Oynat"].exists)
    }

    /// Paylaşırken seçilen klasör: dosya oraya gider, Gelenler'de kalmaz ve "Şimdi Oynat" yine çalar.
    func testChooseAFolderInTheShareSheet() throws {
        let app = launch("--ornek-kayitlar")
        app.tabBars.buttons["Kaydedilenler"].tap()
        let sample = row("Birinci bölüm", in: app)
        XCTAssertTrue(sample.waitForExistence(timeout: 10))
        app.buttons["Sıralama ve klasör"].tap()
        app.buttons["Yeni Klasör"].tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText("Dersler")
        alert.buttons["Kaydet"].tap()
        XCTAssertTrue(row("Dersler, Boş klasör", in: app).waitForExistence(timeout: 5))

        sample.press(forDuration: 1.2)
        app.buttons["Paylaş"].firstMatch.tap()
        let target = app.cells["FePlay"].firstMatch
        try XCTSkipUnless(target.waitForExistence(timeout: 20), "Test telefonu FePlay'i paylaşma menüsünde göstermedi")
        sleep(2)
        target.tap()

        let folders = app.buttons["Klasör, Seçilmedi"]
        XCTAssertTrue(folders.waitForExistence(timeout: 20), "Klasör seçimi görünmedi")
        folders.tap()
        XCTAssertTrue(app.navigationBars["Klasör seç"].waitForExistence(timeout: 5))
        app.buttons["Dersler"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Klasör, Dersler"].waitForExistence(timeout: 5))
        capture("paylasim-penceresi-klasor")
        app.buttons["Şimdi Oynat"].tap()
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 20), "Oynatıcı açılmadı")
        app.buttons["Oynatıcıyı küçült"].tap()
        XCTAssertTrue(row("Dersler, Klasör, 1 dosya", in: app).waitForExistence(timeout: 10))
        app.tabBars.buttons["Gelenler"].tap()
        XCTAssertTrue(row("Henüz dosya yok", in: app).waitForExistence(timeout: 10))
    }

    /// Ekranda açık bir pencere varken bile dosya oynatıcıda açılmalı.
    func testIncomingFilesOpenOverASheet() {
        let app = launch("--ornek-kayitlar", "--disaridan-ac")
        app.tabBars.buttons["Kaydedilenler"].tap()
        let sample = row("Birinci bölüm", in: app)
        XCTAssertTrue(sample.waitForExistence(timeout: 10))
        sample.press(forDuration: 1.2)
        app.buttons["Klasöre Taşı"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Klasöre taşı"].waitForExistence(timeout: 5))

        sendFiles()
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 15), "Oynatıcı açılmadı")
        XCTAssertTrue(row("Gelen kayıt", in: app).exists)
        XCTAssertTrue(app.buttons["Sonraki"].isEnabled, "İkinci dosya sıraya girmedi")
        capture("disaridan-acilan")

        // Pencereler doğru kapandıysa oynatıcı küçülüp yeniden açılabilir ve dosya Son Açılanlar'dadır.
        app.buttons["Oynatıcıyı küçült"].tap()
        let miniPlayer = app.buttons["Oynatıcı, Gelen kayıt"].firstMatch
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Klasöre taşı"].exists)
        app.tabBars.buttons["Gelenler"].tap()
        XCTAssertTrue(row("Gelen kayıt, Ses", in: app).waitForExistence(timeout: 5))
        miniPlayer.tap()
        XCTAssertTrue(app.buttons["Oynatıcıyı küçült"].waitForExistence(timeout: 5))
    }

    /// Araya dosya girince kapanan silme onayı, sonra yeniden sorulabilmeli.
    func testIncomingFilesReplaceAnOpenAlert() {
        let app = launch("--ornek-dosyalar", "--disaridan-ac")
        let sample = row("Sabah kaydı", in: app)
        XCTAssertTrue(sample.waitForExistence(timeout: 10))
        let alert = app.alerts["Dosya silinsin mi?"]

        sample.swipeLeft()
        app.buttons["Sil"].firstMatch.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        sendFiles()
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 15), "Oynatıcı açılmadı")
        app.buttons["Oynatıcıyı küçült"].tap()
        XCTAssertTrue(app.buttons["Oynatıcıyı küçült"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(alert.exists)

        sample.swipeLeft()
        app.buttons["Sil"].firstMatch.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Silme onayı yeniden açılmadı")
        alert.buttons["Sil"].tap()
        XCTAssertTrue(sample.waitForNonExistence(timeout: 5))
    }

    private func sendFiles() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("app.feplay.test.disaridan-ac" as CFString), nil, nil, true
        )
    }
}
