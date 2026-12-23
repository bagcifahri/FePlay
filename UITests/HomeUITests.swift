import XCTest

/// Ekranları gezer, Apple'ın erişilebilirlik denetimini çalıştırır ve ekran görüntüsü alır.
@MainActor
final class HomeUITests: XCTestCase {
    private func launch(_ arguments: String...) -> XCUIApplication {
        launch(arguments)
    }

    private func launch(_ arguments: [String]) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"] + arguments
        app.launch()
        return app
    }

    private func capture(_ name: String) {
        dismissSystemBanner()
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func row(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", text))
            .firstMatch
    }

    private static let largeText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]

    /// Yazı boyutu denetimi burada kapalı: liste satırlarında, yazı büyüdüğü hâlde uyarı veriyor.
    /// Büyümeyi `testTextGrowsWithSystemSize` doğrudan ölçer.
    private func audit(_ app: XCUIApplication, excluding extra: XCUIAccessibilityAuditType = []) throws {
        dismissSystemBanner()
        let speedFrame = app.buttons["Hız"].exists ? app.buttons["Hız"].frame : nil
        try app.performAccessibilityAudit(for: .all.subtracting(.dynamicType).subtracting(extra)) { issue in
            let element = issue.element
            switch issue.auditType {
            case .contrast:
                // Koyu zeminde beyaz yazı, yaklaşık 12:1. Denetim düğmenin yarı saydam zeminini yanlış ölçüyor.
                return speedFrame != nil && element?.frame == speedFrame
            case .textClipped:
                // Sistemin başlık çubuğu (öğe bildirilmiyor) ile oynatıcının dosya adı ve sırası.
                // İkisi de kaydırılan alanda satır atlayarak büyüyor; "oynatici-buyuk-yazi" görüntüsünde görülür.
                guard let label = element?.label else { return true }
                return label.hasPrefix("Sıradaki yeri") || label == Self.longTitle
            default:
                return false
            }
        }
    }

    private static let longTitle = "Uzun adıyla satıra sığmayan bir röportajın ikinci bölümü"

    /// Test telefonunun kendi bildirimleri ekranı kapatıp denetimi yanıltmasın.
    private func dismissSystemBanner() {
        let banner = XCUIApplication(bundleIdentifier: "com.apple.springboard").otherElements["NotificationShortLookView"]
        guard banner.exists else { return }
        banner.swipeUp()
        _ = banner.waitForNonExistence(timeout: 10)
    }

    func testEmptyInbox() throws {
        let app = launch("--bos-gelenler")
        XCTAssertTrue(row("Henüz dosya yok", in: app).waitForExistence(timeout: 10))
        capture("bos-gelenler")
        try audit(app)
    }

    func testRowReadsNameKindAndDuration() throws {
        let app = launch("--ornek-dosyalar")
        let sample = row("Sabah kaydı", in: app)
        XCTAssertTrue(sample.waitForExistence(timeout: 10))

        let complete = NSPredicate(format: "label CONTAINS 'Ses' AND label CONTAINS '1 dakika 12 saniye'")
        expectation(for: complete, evaluatedWith: sample)
        waitForExpectations(timeout: 10)
        capture("gelenler")
        try audit(app)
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

        app.swipeUp()
        XCTAssertTrue(row("Paylaşım alanı", in: app).isHittable)
        capture("koyu-buyuk-yazi-alt")
        // Kaydırınca başlığın altında bulanıklaşan satır düşük kontrastlı ölçülüyor.
        try audit(app, excluding: .contrast)
    }

    func testTextGrowsWithSystemSize() {
        let labels = ["Gelenler", "Sabah kaydı", "Kurulum denetimi", "Paylaşım alanı", "Sürüm"]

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

    private func openPlayer(_ title: String, in app: XCUIApplication) {
        let item = row(title, in: app)
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.tap()
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 15), "Dosya kendiliğinden başlamadı")
    }

    private func scrubberValue(in app: XCUIApplication) -> String {
        row("Zaman çubuğu", in: app).value as? String ?? ""
    }

    func testPlayerControls() throws {
        let app = launch("--ornek-dosyalar")
        // Listenin ilk dosyası: Önceki düğmesi her zaman başa döner.
        openPlayer(Self.longTitle, in: app)
        app.buttons["Duraklat"].tap()
        XCTAssertTrue(app.buttons["Oynat"].waitForExistence(timeout: 5))
        XCTAssertTrue(scrubberValue(in: app).hasSuffix("toplam 1 dakika 12 saniye"), scrubberValue(in: app))
        capture("oynatici")
        try audit(app)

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
        try audit(app)
    }

    func testVideo() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch("--ornek-video")
        openPlayer("Deniz kıyısı", in: app)
        app.buttons["Duraklat"].tap()
        XCTAssertTrue(app.buttons["Oynat"].waitForExistence(timeout: 5))
        capture("video")
        try audit(app)

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["Oynat"].waitForExistence(timeout: 5))
        sleep(1)
        capture("video-yatay")
        try audit(app)

        // Oynarken kontroller gizlenir, dokununca geri gelir.
        app.buttons["Oynat"].tap()
        XCTAssertTrue(app.buttons["Duraklat"].waitForNonExistence(timeout: 12))
        capture("video-yatay-kontrolsuz")
        app.buttons["Kontrolleri göster"].tap()
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 5))
    }

    func testOpenMenu() {
        let app = launch("--bos-gelenler")
        app.buttons["Dosya aç"].tap()
        XCTAssertTrue(app.buttons["Dosyalar'dan Aç"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Fotoğraflar'dan Aç"].exists)
        capture("dosya-ac-menusu")
    }
}
