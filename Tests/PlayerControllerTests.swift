import AVFoundation
import XCTest
@testable import FePlay

@MainActor
final class FakeEngine: PlaybackEngine {
    var onEvent: ((PlaybackEvent) -> Void)?
    var rate: Float = 1
    var videoPlayer: AVPlayer?
    var duration = 1000.0
    private(set) var loaded: [(name: String, position: Double)] = []
    private(set) var seeks: [Double] = []

    func load(_ url: URL, startAt position: Double) { loaded.append((url.lastPathComponent, position)) }
    func play() { onEvent?(.playing(true)) }
    func pause() { onEvent?(.playing(false)) }
    func seek(to position: Double) { seeks.append(position) }
    func unload() {}
    func becomeReady() { onEvent?(.ready(MediaDetails(duration: duration))) }
}

@MainActor
final class FakeSession: AudioSessionControlling {
    var onInterruptionEnded: ((Bool) -> Void)?
    var onOutputLost: (() -> Void)?
    private(set) var isActive = false
    /// Oturumun geç açıldığı durumu denemek için.
    var isSlow = false
    private(set) var pending: [@MainActor () -> Void] = []
    func activate(then start: @escaping @MainActor () -> Void) {
        isActive = true
        if isSlow { pending.append(start) } else { start() }
    }
    func deactivate() { isActive = false }
}

@MainActor
final class PlayerControllerTests: XCTestCase {
    private let suite = "oynatici-testleri"
    private var engine = FakeEngine()
    private var session = FakeSession()

    private func makePlayer(keepingData: Bool = false) -> PlayerController {
        let defaults = UserDefaults(suiteName: suite)!
        if !keepingData { defaults.removePersistentDomain(forName: suite) }
        engine = FakeEngine()
        session = FakeSession()
        return PlayerController(engine: engine, session: session, defaults: defaults)
    }

    private func items(_ names: String...) -> [MediaItem] {
        names.map { MediaItem(url: URL(filePath: "/yok/\($0)")) }
    }

    private func openReady(_ player: PlayerController, _ items: [MediaItem], at index: Int = 0) {
        player.open(items, at: index)
        engine.becomeReady()
    }

    func testOpeningStartsPlaying() {
        let player = makePlayer()
        player.open(items("a.mp3"))
        XCTAssertEqual(player.status, .loading)
        XCTAssertFalse(player.isPlaying)
        engine.becomeReady()
        XCTAssertEqual(player.status, .ready)
        XCTAssertTrue(player.isPlaying)
        XCTAssertTrue(player.isPresented)
        XCTAssertTrue(session.isActive)
    }

    func testPausingWhileSessionOpensWins() {
        let player = makePlayer()
        session.isSlow = true
        openReady(player, items("a.mp3"))
        XCTAssertFalse(player.isPlaying)
        player.pause()
        session.pending.forEach { $0() }
        XCTAssertFalse(player.isPlaying)

        player.play()
        session.pending.last?()
        XCTAssertTrue(player.isPlaying)
    }

    func testReopeningCurrentFileDoesNotRestart() {
        let player = makePlayer()
        openReady(player, items("a.mp3", "b.mp3"))
        player.isPresented = false
        player.open(items("a.mp3", "b.mp3"))
        XCTAssertTrue(player.isPresented)
        XCTAssertEqual(engine.loaded.count, 1)
    }

    func testAdvancesAtEndAndStopsAfterLast() {
        let player = makePlayer()
        openReady(player, items("a.mp3", "b.mp3"))
        engine.onEvent?(.finished)
        XCTAssertEqual(player.current?.title, "b")
        engine.becomeReady()
        XCTAssertTrue(player.isPlaying)

        engine.onEvent?(.finished)
        XCTAssertEqual(player.current?.title, "b")
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.time, 0)
    }

    func testPreviousRestartsFirstThenGoesBack() {
        let player = makePlayer()
        openReady(player, items("a.mp3", "b.mp3"), at: 1)
        engine.onEvent?(.time(40))
        player.previous()
        XCTAssertEqual(player.current?.title, "b")
        XCTAssertEqual(player.time, 0)
        player.previous()
        XCTAssertEqual(player.current?.title, "a")
    }

    func testChangingFileKeepsPausedState() {
        let player = makePlayer()
        openReady(player, items("a.mp3", "b.mp3"))
        player.pause()
        player.next()
        engine.becomeReady()
        XCTAssertFalse(player.isPlaying)
    }

    func testSkipStaysInsideFile() {
        let player = makePlayer()
        openReady(player, items("a.mp3"))
        player.skip(-15)
        XCTAssertEqual(player.time, 0)
        player.skip(5000)
        XCTAssertEqual(player.time, 1000)
        XCTAssertEqual(engine.seeks, [0, 1000])
    }

    func testResumesLongFilesOnly() {
        var player = makePlayer()
        openReady(player, items("kitap.mp3"))
        engine.onEvent?(.time(400))
        player.close()

        player = makePlayer(keepingData: true)
        openReady(player, items("kitap.mp3"))
        XCTAssertEqual(engine.loaded.last?.position, 400)
        XCTAssertEqual(player.time, 400)
        // Sonuna gelinen dosya bir dahaki sefere baştan başlar.
        engine.onEvent?(.finished)

        player = makePlayer(keepingData: true)
        player.open(items("kitap.mp3"))
        XCTAssertEqual(engine.loaded.last?.position, 0)

        player = makePlayer()
        engine.duration = 200
        openReady(player, items("şarkı.mp3"))
        engine.onEvent?(.time(100))
        player.close()
        player = makePlayer(keepingData: true)
        player.open(items("şarkı.mp3"))
        XCTAssertEqual(engine.loaded.last?.position, 0)
    }

    func testResumesAfterCallOnlyIfItWasPlaying() {
        let player = makePlayer()
        openReady(player, items("a.mp3"))
        engine.onEvent?(.playing(false)) // Arama geldi; sistem durdurdu.
        session.onInterruptionEnded?(true)
        XCTAssertTrue(player.isPlaying)

        player.pause()
        session.onInterruptionEnded?(true)
        XCTAssertFalse(player.isPlaying)
    }

    func testPausesWhenHeadphonesAreRemoved() {
        let player = makePlayer()
        openReady(player, items("a.mp3"))
        session.onOutputLost?()
        XCTAssertFalse(player.isPlaying)
        session.onInterruptionEnded?(true)
        XCTAssertFalse(player.isPlaying)
    }

    func testReplacedFileIsLoadedAgain() throws {
        let path = NSTemporaryDirectory() + "\(UUID().uuidString).mp3"
        // URL dosya boyutunu bir süre aklında tutar; her seferinde yenisi kurulur.
        var url: URL { URL(filePath: path) }
        defer { try? FileManager.default.removeItem(at: url) }
        let player = makePlayer()
        try Data("eski".utf8).write(to: url)
        openReady(player, [MediaItem(url: url)])
        try Data("daha yeni".utf8).write(to: url)
        player.open([MediaItem(url: url)])
        XCTAssertEqual(engine.loaded.count, 2)
    }

    func testRemovingFilesFromQueue() {
        let player = makePlayer()
        let all = items("a.mp3", "b.mp3", "c.mp3")
        openReady(player, all, at: 1)
        player.remove([all[0].url])
        XCTAssertEqual(player.current?.title, "b")
        XCTAssertEqual(player.queue.map(\.title), ["b", "c"])
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(engine.loaded.count, 1)

        player.remove([all[1].url])
        XCTAssertNil(player.current)
        XCTAssertFalse(player.isPresented)
    }

    func testRenamingDoesNotRestartPlayback() {
        let player = makePlayer()
        let all = items("a.mp3")
        openReady(player, all)
        player.rename(all[0].url, to: "Yeni ad")
        XCTAssertEqual(player.current?.title, "Yeni ad")
        player.open(all)
        XCTAssertEqual(engine.loaded.count, 1)
    }

    func testFailedFileCanBeSkipped() {
        let player = makePlayer()
        player.open(items("bozuk.mkv", "b.mp3"))
        engine.onEvent?(.failed)
        XCTAssertEqual(player.status, .failed)
        player.next()
        engine.becomeReady()
        XCTAssertEqual(player.current?.title, "b")
        XCTAssertTrue(player.isPlaying)
    }

    func testRateIsRemembered() {
        var player = makePlayer()
        player.rate = 1.5
        player = makePlayer(keepingData: true)
        XCTAssertEqual(player.rate, 1.5)
        XCTAssertEqual(engine.rate, 1.5)
    }
}
