import XCTest

/// Uygulamayı açma, ekran görüntüsü ve Apple'ın erişilebilirlik denetimi.
@MainActor
class AppTestCase: XCTestCase {
    func launch(_ arguments: String...) -> XCUIApplication {
        launch(arguments)
    }

    /// `files`: `Tests/Ornekler` içindeki dosyalar, `made`: testin kendi oluşturdukları; paylaşılmış gibi eklenir.
    func launch(_ arguments: [String], files: [String] = [], made: [URL] = []) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        let samples = files.compactMap { Bundle(for: AppTestCase.self).path(forResource: $0, ofType: nil) }
        XCTAssertEqual(samples.count, files.count, "örnek dosya bulunamadı")
        let paths = samples + made.map { $0.path(percentEncoded: false) }
        if !paths.isEmpty { app.launchEnvironment["ORNEK_DOSYALAR"] = paths.joined(separator: "\n") }
        app.launchArguments = ["-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"] + arguments
        app.launch()
        return app
    }

    func capture(_ name: String) {
        dismissSystemBanner()
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func row(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", text))
            .firstMatch
    }

    /// Başka bir uygulama "Birlikte Aç" ile iki dosya yollamış gibi davranır; `--disaridan-ac` ister.
    func sendFiles() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("app.feplay.test.disaridan-ac" as CFString), nil, nil, true
        )
    }

    static let largeText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]

    /// Yazı boyutu denetimi burada kapalı: liste satırlarında, yazı büyüdüğü hâlde uyarı veriyor.
    /// Büyümeyi `testTextGrowsWithSystemSize` doğrudan ölçer.
    func audit(_ app: XCUIApplication, excluding extra: XCUIAccessibilityAuditType = []) throws {
        dismissSystemBanner()
        let tabBar = app.tabBars.firstMatch
        let hasTabBar = tabBar.exists
        let bottom = hasTabBar ? tabBar.frame.minY : app.frame.maxY
        try app.performAccessibilityAudit(for: .all.subtracting(.dynamicType).subtracting(extra)) { issue in
            let element = issue.element
            switch issue.auditType {
            case .textClipped:
                // Sistemin başlık çubuğu (öğe bildirilmiyor) ile oynatıcının dosya adı ve sırası.
                // İkisi de kaydırılan alanda satır atlayarak büyüyor; "oynatici-buyuk-yazi" görüntüsünde görülür.
                guard let label = element?.label else { return true }
                // "Dersler" klasör seçme satırı; büyük yazıda sığdığı "klasore-tasi-buyuk" görüntüsünde görülür.
                return label.hasPrefix("Sıradaki yeri") || label == Self.longTitle || label == "Dersler"
            case .contrast:
                // Sistem, sekme çubuğunun altına giren yazıyı soldurur; kaydırınca netleşir.
                // Çubuğun arkasında tamamen kalan öğe hiç bildirilmiyor.
                guard let element else { return hasTabBar }
                // Sekme çubuğu yoksa: ekranın altında yarım kalan yazı.
                return element.frame.maxY > bottom - 24
            default:
                return false
            }
        }
    }

    static let longTitle = "Uzun adıyla satıra sığmayan bir röportajın ikinci bölümü"

    /// Test telefonunun kendi bildirimleri ekranı kapatıp denetimi yanıltmasın.
    func dismissSystemBanner() {
        let banner = XCUIApplication(bundleIdentifier: "com.apple.springboard").otherElements["NotificationShortLookView"]
        guard banner.exists else { return }
        banner.swipeUp()
        _ = banner.waitForNonExistence(timeout: 10)
    }

    func openPlayer(_ title: String, in app: XCUIApplication) {
        let item = row(title, in: app)
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.tap()
        XCTAssertTrue(app.buttons["Duraklat"].waitForExistence(timeout: 15), "Dosya kendiliğinden başlamadı")
    }

    func scrubberValue(in app: XCUIApplication) -> String {
        row("Zaman çubuğu", in: app).value as? String ?? ""
    }

    /// Oynatıcının renkleri sabit: koyu zeminde beyaz, en az 5:1. Denetim bunu rastgele yanlış ölçüyor.
    func auditPlayer(_ app: XCUIApplication) throws {
        try audit(app, excluding: .contrast)
    }
}
