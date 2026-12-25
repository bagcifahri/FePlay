import SwiftUI
import XCTest
@testable import FePlay

/// VoiceOver'la ilgili, ekran testlerinin yapamadığı denetimler.
@MainActor
final class VoiceOverTests: XCTestCase {
    /// İki parmakla Z: VoiceOver hareketi odaktaki öğeden yukarı doğru, biri karşılayana dek taşır.
    func testEscapeClosesPlayerFromAnywhere() async throws {
        enableAccessibility()
        let defaults = UserDefaults(suiteName: "voiceover-testleri")!
        defaults.removePersistentDomain(forName: "voiceover-testleri")
        let engine = FakeEngine()
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let player = PlayerController(
            engine: engine, session: FakeSession(), settings: AppSettings(defaults: defaults),
            fileSettings: FileSettingsStore(directory: folder), bookmarks: BookmarkStore(directory: folder), defaults: defaults
        )
        player.open([MediaItem(url: URL(filePath: "/yok/a.mp3"))])
        engine.becomeReady()
        let library = LibraryStore(directory: folder, defaults: defaults)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: PlayerView(player: player, library: library))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))

        let host = try XCTUnwrap(controllers(under: window.rootViewController!).first { "\(type(of: $0))".contains("EscapeController") })
        let views = descendants(of: host.view)
        let elements = views.flatMap { accessibilityElements(in: $0) }
        print("FePlay: Z hareketi \(views.count) görünümde ve \(elements.count) erişilebilir öğede deneniyor")

        for start in (views as [NSObject]) + elements {
            player.isPresented = true
            performEscape(from: start)
            XCTAssertFalse(player.isPresented, "Z hareketi karşılanmadı: \(type(of: start)) \(start.accessibilityLabel ?? "")")
        }
    }

    /// VoiceOver ile sürüklerken parmağın kalkışı her zaman bildirilmez; seçilen yere yine de gidilmeli.
    func testScrubberGoesWhereItWasDragged() async throws {
        let defaults = UserDefaults(suiteName: "voiceover-testleri")!
        defaults.removePersistentDomain(forName: "voiceover-testleri")
        let engine = FakeEngine()
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let player = PlayerController(
            engine: engine, session: FakeSession(), settings: AppSettings(defaults: defaults),
            fileSettings: FileSettingsStore(directory: folder), bookmarks: BookmarkStore(directory: folder), defaults: defaults
        )
        player.open([MediaItem(url: URL(filePath: "/yok/a.mp3"))])
        engine.becomeReady()

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Scrubber(player: player))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))
        let slider = try XCTUnwrap(descendants(of: window).compactMap { $0 as? UISlider }.first)
        XCTAssertEqual(slider.maximumValue, 1000)

        // Hareket yarıda kesildi (dokunuş iptal edildi).
        slider.value = 300
        slider.sendActions(for: .valueChanged)
        XCTAssertEqual(engine.seeks, [])
        XCTAssertEqual(slider.accessibilityValue, TimeText.spoken(300))
        slider.sendActions(for: .touchCancel)
        XCTAssertEqual(engine.seeks, [300])

        // Oynatma sürerken sürüklendi, bırakılış hiç bildirilmedi.
        slider.value = 600
        slider.sendActions(for: .valueChanged)
        engine.onEvent?(.time(301))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(slider.value, 600)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(engine.seeks, [300, 600])
        XCTAssertEqual(player.time, 600)

        // Bundan sonra çubuk yeniden oynatmayı izler.
        engine.onEvent?(.time(610))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(slider.value, 610)
    }

    func testAudioSessionIsOpenedOnlyOnce() async throws {
        let session = AudioSessionCoordinator()
        let opened = expectation(description: "oturum açıldı")
        session.activate { opened.fulfill() }
        await fulfillment(of: [opened], timeout: 10)
        try XCTSkipUnless(session.isActive, "Bu makinede ses çıkışı yok.")

        // Açık oturumda oynatma beklemeden başlar.
        var startedImmediately = false
        session.activate { startedImmediately = true }
        XCTAssertTrue(startedImmediately)
        session.deactivate()
        XCTAssertFalse(session.isActive)
    }

    // MARK: Yardımcılar

    /// SwiftUI erişilebilirlik öğelerini ancak bir yardımcı teknoloji açıkken üretir.
    private func enableAccessibility() {
        guard
            let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
            let symbol = dlsym(library, "_AXSSetAutomationEnabled")
        else { return }
        unsafeBitCast(symbol, to: (@convention(c) (Int32) -> Void).self)(1)
    }

    private func performEscape(from start: NSObject) {
        var current: NSObject? = start
        while let object = current {
            if object.accessibilityPerformEscape() { return }
            current = parent(of: object)
        }
    }

    private func parent(of object: NSObject) -> NSObject? {
        if let responder = object as? UIResponder { return responder.next }
        let selector = NSSelectorFromString("accessibilityContainer")
        guard object.responds(to: selector) else { return nil }
        return object.perform(selector)?.takeUnretainedValue() as? NSObject
    }

    private func controllers(under root: UIViewController) -> [UIViewController] {
        [root] + root.children.flatMap(controllers)
    }

    private func descendants(of view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap(descendants)
    }

    private func accessibilityElements(in container: NSObject, depth: Int = 0) -> [NSObject] {
        guard depth < 12, let children = container.accessibilityElements as? [NSObject] else { return [] }
        return children.filter { !($0 is UIView) }.flatMap { [$0] + accessibilityElements(in: $0, depth: depth + 1) }
    }
}
