import XCTest

/// Ekranları gezer, Apple'ın erişilebilirlik denetimini çalıştırır ve ekran görüntüsü alır.
@MainActor
final class HomeUITests: XCTestCase {
    private func launch(_ arguments: String...) -> XCUIApplication {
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

    func testEmptyInbox() throws {
        let app = launch("--bos-gelenler")
        XCTAssertTrue(row("Henüz dosya yok", in: app).waitForExistence(timeout: 10))
        capture("bos-gelenler")
        try app.performAccessibilityAudit()
    }

    func testRowReadsNameKindAndDuration() throws {
        let app = launch("--ornek-dosyalar")
        let sample = row("Sabah kaydı", in: app)
        XCTAssertTrue(sample.waitForExistence(timeout: 10))

        let complete = NSPredicate(format: "label CONTAINS 'Ses' AND label CONTAINS '1 dakika 12 saniye'")
        expectation(for: complete, evaluatedWith: sample)
        waitForExpectations(timeout: 10)
        capture("gelenler")
        try app.performAccessibilityAudit()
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
        let app = launch("--koyu", "--ornek-dosyalar", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL")
        XCTAssertTrue(row("Sabah kaydı", in: app).waitForExistence(timeout: 10))
        capture("koyu-buyuk-yazi")
        try app.performAccessibilityAudit()

        app.swipeUp()
        XCTAssertTrue(row("Paylaşım alanı", in: app).isHittable)
        capture("koyu-buyuk-yazi-alt")
        try app.performAccessibilityAudit()
    }
}
