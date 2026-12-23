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
        try app.performAccessibilityAudit(for: .all.subtracting(.dynamicType).subtracting(extra))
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
}
