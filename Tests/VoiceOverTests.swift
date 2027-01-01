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

    /// Kitapta oynat düğmesi, dolaşma şekli ve konum sürgüsü tek parmakla yukarı aşağı kaydırılarak kullanılır.
    func testBookControlsAreAdjustable() async throws {
        enableAccessibility()
        let defaults = UserDefaults(suiteName: "voiceover-testleri")!
        defaults.removePersistentDomain(forName: "voiceover-testleri")
        let engine = FakeEngine()
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let player = PlayerController(
            engine: engine, session: FakeSession(), settings: AppSettings(defaults: defaults),
            fileSettings: FileSettingsStore(directory: folder), bookmarks: BookmarkStore(directory: folder), defaults: defaults
        )
        let book = try Book.make((1...400).map { "Bu, belgenin \($0) numaralı cümlesidir." }.joined(separator: "\n"))
        player.open([MediaItem(url: URL(filePath: "/yok/kitap.epub"))])
        engine.becomeReady(book)
        player.pause()

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: PlayerView(player: player, library: LibraryStore(directory: folder, defaults: defaults))
        )
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))

        func elements() -> [NSObject] {
            controllers(under: window.rootViewController!)
                .flatMap { descendants(of: $0.view) }.flatMap { [$0 as NSObject] + accessibilityElements(in: $0) }
        }
        func element(_ label: String) throws -> NSObject {
            let elements = elements()
            let found = elements.first { $0.accessibilityLabel == label }
            return try XCTUnwrap(found, "\(label) yok: \(Set(elements.compactMap(\.accessibilityLabel)))")
        }
        func index() -> Int { book.sentenceIndex(at: book.offset(at: player.time)) }

        // Yavaş makinede ekranın hazırlanması uzun sürebiliyor.
        for _ in 0..<50 where !elements().contains(where: { $0.accessibilityLabel == "Oynat" }) { try await Task.sleep(for: .milliseconds(100)) }
        let play = try element("Oynat")
        XCTAssertTrue(play.accessibilityTraits.contains(.adjustable))
        XCTAssertTrue(play.accessibilityTraits.contains(.button))
        play.accessibilityIncrement()
        play.accessibilityIncrement()
        XCTAssertEqual(index(), 2)
        play.accessibilityDecrement()
        XCTAssertEqual(index(), 1)
        XCTAssertFalse(player.isPlaying)
        XCTAssertTrue(play.accessibilityActivate())
        XCTAssertTrue(player.isPlaying)
        player.pause()

        let step = try element("Dolaşma şekli")
        XCTAssertTrue(step.accessibilityTraits.contains(.adjustable))
        XCTAssertEqual(step.accessibilityValue, "Cümle")
        step.accessibilityIncrement()
        XCTAssertEqual(player.bookStep, .paragraph)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(try element("Dolaşma şekli").accessibilityValue, "Paragraf")
        _ = try element("Sonraki paragraf")

        let position = try element("Konum")
        XCTAssertTrue(position.accessibilityTraits.contains(.adjustable))
        position.accessibilityIncrement()
        position.accessibilityIncrement()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(try element("Konum").accessibilityValue, "Yüzde 10")
        func checkTimes() throws {
            let (elapsed, total) = (player.shown(player.time), player.shown(player.duration))
            _ = try element("Geçen süre \(TimeText.spoken(elapsed)), kalan süre \(TimeText.spoken(total.rounded(.down) - elapsed.rounded(.down)))")
        }
        try checkTimes()
        let slow = player.shown(player.duration)
        player.rate = 4
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(player.shown(player.duration), slow / 4, accuracy: 1)
        try checkTimes()
        let words = player.pace.wordsPerMinute(at: 4, voice: nil, book: book)
        XCTAssertEqual(try element("Hız").accessibilityValue, "4 kat, dakikada \(words) kelime, bu dosyaya özel")
        _ = try element("Belgede ara")
        _ = try element("Sayfaya git")
        XCTAssertEqual(try element("Bölümler").accessibilityValue, "Yok")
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
