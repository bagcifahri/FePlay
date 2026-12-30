import XCTest

/// Kitap okuma ekranı, gerçek bir EPUB ve telefonun gerçek sesiyle.
@MainActor
final class BookUITests: AppTestCase {
    private func openBook(_ arguments: [String] = [], file: String = "kitap.epub") -> XCUIApplication {
        let app = launch(["--bos"] + arguments, files: [file])
        openPlayer("kitap, ", in: app)
        return app
    }

    private func any(_ label: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    func testReadingScreen() throws {
        let app = openBook()
        capture("kitap-okuyor")
        any("Duraklat", in: app).tap()
        XCTAssertTrue(any("Oynat", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(row("Geçen süre", in: app).exists)
        XCTAssertTrue(row("Sayfa 1, toplam", in: app).exists)
        try auditPlayer(app)

        // Kitabın başına dönüp cümle cümle ilerle.
        let back = app.buttons["Önceki cümle"]
        for _ in 0..<8 { back.tap() }
        XCTAssertTrue(any("Birinci Bölüm: Deniz Kıyısı", in: app).waitForExistence(timeout: 5))
        app.buttons["Sonraki cümle"].tap()
        XCTAssertTrue(any("Yaşlı balıkçı o sabah erkenden uyandı.", in: app).waitForExistence(timeout: 5))

        // Dolaşma şekli menüden de seçilir.
        any("Dolaşma şekli", in: app).tap()
        capture("kitap-dolasma")
        app.buttons["Bölüm"].firstMatch.tap()
        app.buttons["Sonraki bölüm"].tap()
        XCTAssertTrue(any("İkinci Bölüm: Fırtına", in: app).waitForExistence(timeout: 5))
        capture("kitap-bolum")
    }

    /// Yalnızca sayfa resimlerinden oluşan PDF açılınca taranır ve okunmaya başlar.
    func testScannedDocument() throws {
        let bounds = CGRect(x: 0, y: 0, width: 420, height: 595)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let page = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            UIColor.white.setFill()
            context.fill(bounds)
            ("Işıklı köyün üstünde ince bir sis vardı. Yaşlı balıkçı, ağır ağır ağlarını topladı." as NSString).draw(
                in: bounds.insetBy(dx: 40, dy: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 14)]
            )
        }
        let file = FileManager.default.temporaryDirectory.appending(path: "tarama.pdf")
        try UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: file) { context in
            for _ in 0..<2 {
                context.beginPage()
                page.draw(in: bounds)
            }
        }
        let app = launch(["--bos"], made: [file])
        let item = row("tarama", in: app)
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.tap()
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 60), "taranan belge başlamadı")
        any("Duraklat", in: app).tap()
        let back = app.buttons["Önceki cümle"]
        for _ in 0..<5 { back.tap() }
        XCTAssertTrue(any("Işıklı köyün üstünde ince bir sis vardı.", in: app).waitForExistence(timeout: 5))
        capture("kitap-tarama")
    }

    func testSearchAndBookmark() throws {
        let app = openBook()
        any("Duraklat", in: app).tap()
        app.buttons["Belgede ara"].tap()
        let field = app.textFields["Aranacak söz"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("zumrut\n")
        let result = row("Yaşlı adam, zümrüt yeşili", in: app)
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        capture("kitap-arama")
        try audit(app, excluding: [.contrast, .textClipped])
        result.tap()
        XCTAssertTrue(app.navigationBars["Belgede ara"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(row("Yaşlı adam, zümrüt yeşili", in: app).waitForExistence(timeout: 5))

        app.buttons["Yer işareti ekle"].tap()
        app.buttons["Yer işaretleri"].tap()
        let bookmark = row("Yer işareti 1", in: app)
        XCTAssertTrue(bookmark.waitForExistence(timeout: 5))
        XCTAssertTrue(bookmark.label.contains("zümrüt"), bookmark.label)
        app.buttons["Bitti"].tap()

        // Son sonuçlar yeniden aramadan durur.
        app.buttons["Belgede ara"].tap()
        XCTAssertTrue(row("Yaşlı adam, zümrüt yeşili", in: app).waitForExistence(timeout: 5))
        app.buttons["Bitti"].tap()

        // Kalınan yer listede görünür.
        app.buttons["Oynatıcıyı küçült"].tap()
        XCTAssertTrue(app.buttons["Oynatıcı, kitap"].waitForExistence(timeout: 5))
        capture("kitap-listede")
    }

    func testBookSettings() throws {
        let app = openBook()
        any("Duraklat", in: app).tap()
        app.buttons["Bu dosyanın ayarları"].tap()
        XCTAssertTrue(app.navigationBars["Dosyaya özel ayarlar"].waitForExistence(timeout: 5))
        XCTAssertFalse(row("Ekolayzer", in: app).exists)
        capture("kitap-ayarlari")
        try audit(app, excluding: [.contrast, .textClipped])
        row("Okuma hızı", in: app).tap()
        let rate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '1,5 kat, dakikada'")).firstMatch
        XCTAssertTrue(rate.waitForExistence(timeout: 5))
        capture("kitap-hizlari")
        rate.tap()
        XCTAssertTrue(row("Okuma hızı, 1,5 kat, dakikada", in: app).waitForExistence(timeout: 5))
        row("Cümleler arasında bekle", in: app).tap()
        app.buttons["0,5 saniye"].firstMatch.tap()
        XCTAssertTrue(row("Cümleler arasında bekle, 0,5 saniye, bu dosyaya özel", in: app).waitForExistence(timeout: 5))
        row("Okuma sesi", in: app).tap()
        XCTAssertTrue(app.navigationBars["Okuma sesi"].waitForExistence(timeout: 5))
        XCTAssertTrue(row("Türkçe", in: app).waitForExistence(timeout: 20))
        capture("kitap-sesleri")
        try audit(app, excluding: [.contrast, .textClipped])
    }

    func testLargeText() throws {
        let app = openBook(Self.largeText, file: "kitap.pdf")
        any("Duraklat", in: app).tap()
        capture("kitap-buyuk-yazi")
        try auditPlayer(app)
        app.swipeUp()
        capture("kitap-buyuk-yazi-alt")
    }

    func testUnreadableBookTellsWhy() throws {
        let app = launch("--bos", "--bos-kitap")
        let item = row("Boş belge", in: app)
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.tap()
        XCTAssertTrue(row("Bu belgede okunacak yazı yok", in: app).waitForExistence(timeout: 10))
        capture("kitap-acilamadi")
    }
}
