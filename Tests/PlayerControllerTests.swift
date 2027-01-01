import AVFoundation
import XCTest
@testable import FePlay

@MainActor
final class FakeEngine: PlaybackEngine {
    var onEvent: ((PlaybackEvent) -> Void)?
    var rate: Float = 1
    var volume: Float = 1
    var boundary: Double?
    var playsVideoInBackground = true
    var equalizer = EqualizerSettings()
    var videoPlayer: AVPlayer?
    var videoView: UIView?
    var duration = 1000.0
    private(set) var loaded: [(name: String, position: Double)] = []
    private(set) var seeks: [Double] = []

    func load(_ url: URL, startAt position: Double) { loaded.append((url.lastPathComponent, position)) }
    func play() { onEvent?(.playing(true)) }
    func pause() { onEvent?(.playing(false)) }
    func seek(to position: Double) { seeks.append(position) }
    func unload() {}
    var speech = SpeechSettings()
    func becomeReady(_ book: Book? = nil) {
        var details = MediaDetails(duration: book?.duration ?? duration)
        details.book = book
        onEvent?(.ready(details))
    }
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
    private var settings = AppSettings(defaults: UserDefaults(suiteName: "oynatici-testleri")!)
    private var fileSettings = FileSettingsStore(directory: .temporaryDirectory.appending(path: UUID().uuidString))
    private var bookmarkFolder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: bookmarkFolder)
    }

    private func makePlayer(keepingData: Bool = false) -> PlayerController {
        let defaults = UserDefaults(suiteName: suite)!
        if !keepingData { defaults.removePersistentDomain(forName: suite) }
        engine = FakeEngine()
        session = FakeSession()
        settings = AppSettings(defaults: defaults)
        if !keepingData { bookmarkFolder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) }
        fileSettings = FileSettingsStore(directory: bookmarkFolder)
        return PlayerController(
            engine: engine, session: session, settings: settings, fileSettings: fileSettings,
            bookmarks: BookmarkStore(directory: bookmarkFolder), defaults: defaults
        )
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

    /// Oynatıcıdan silince ekran kapanmaz, sonraki dosyaya geçilir.
    func testRemovingTheCurrentFileMovesOn() {
        let player = makePlayer()
        openReady(player, items("a.mp3", "b.mp3", "c.mp3"), at: 1)
        player.removeCurrent()
        engine.becomeReady()
        XCTAssertEqual(player.queue.map(\.title), ["a", "c"])
        XCTAssertEqual(player.current?.title, "c")
        XCTAssertTrue(player.isPlaying)
        XCTAssertTrue(player.isPresented)

        // Sonrası yok: kalan dosya açılır ama kendiliğinden çalmaz.
        player.removeCurrent()
        engine.becomeReady()
        XCTAssertEqual(player.current?.title, "a")
        XCTAssertFalse(player.isPlaying)
        XCTAssertTrue(player.isPresented)

        player.removeCurrent()
        XCTAssertNil(player.current)
        XCTAssertFalse(player.isPresented)
    }

    func testRemovingTheCurrentFileKeepsPauseAndRepeat() {
        let player = makePlayer()
        openReady(player, items("a.mp3", "b.mp3", "c.mp3"))
        player.pause()
        player.removeCurrent()
        engine.becomeReady()
        XCTAssertEqual(player.current?.title, "b")
        XCTAssertFalse(player.isPlaying)

        settings.values.endAction = .repeatAll
        player.next()
        player.play()
        engine.becomeReady()
        XCTAssertEqual(player.current?.title, "c")
        player.removeCurrent()
        engine.becomeReady()
        XCTAssertEqual(player.current?.title, "b")
        XCTAssertTrue(player.isPlaying)
    }

    /// Oynatıcı küçülünce listedeki satır güncel konumu bilir.
    func testMinimizingSavesThePosition() {
        let player = makePlayer()
        openReady(player, items("a.mp3"))
        player.pause()
        player.seek(to: 250)
        player.isPresented = false
        let entry = player.positions.entries.values.first
        XCTAssertEqual(entry?.position, 250)
        XCTAssertEqual(FileProgress(entry, duration: nil)?.percent, 25)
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

    // MARK: Ayarlar

    func testSkipDurationsAndButtonRoles() {
        let player = makePlayer()
        settings.values.skipForward = 30
        settings.values.skipBackward = 10
        openReady(player, items("a.mp3", "b.mp3"))
        engine.onEvent?(.time(100))
        player.skipForward()
        XCTAssertEqual(player.time, 130)
        player.skipBackward()
        XCTAssertEqual(player.time, 120)
        player.go(.forward, by: .longSkip)
        XCTAssertEqual(player.time, 180)
        player.go(.back, by: .skip)
        XCTAssertEqual(player.time, 170)
        XCTAssertEqual(player.current?.title, "a")
        player.go(.forward, by: .file)
        XCTAssertEqual(player.current?.title, "b")
    }

    func testPreviousCanSkipTheRestart() {
        let player = makePlayer()
        settings.values.previousRestarts = false
        openReady(player, items("a.mp3", "b.mp3"), at: 1)
        engine.onEvent?(.time(40))
        player.previous()
        XCTAssertEqual(player.current?.title, "a")
    }

    func testEndActions() {
        var player = makePlayer()
        settings.values.endAction = .stop
        openReady(player, items("a.mp3", "b.mp3"))
        engine.onEvent?(.finished)
        XCTAssertEqual(player.current?.title, "a")
        XCTAssertFalse(player.isPlaying)

        player = makePlayer()
        settings.values.endAction = .repeatFile
        openReady(player, items("a.mp3", "b.mp3"))
        engine.onEvent?(.playing(false)) // Motor dosyanın sonunda durur.
        engine.onEvent?(.finished)
        XCTAssertEqual(player.current?.title, "a")
        XCTAssertEqual(player.time, 0)
        XCTAssertTrue(player.isPlaying)
    }

    func testResumeModes() {
        func reopenedPosition(_ mode: ResumeMode, duration: Double) -> Double? {
            var player = makePlayer()
            engine.duration = duration
            openReady(player, items("a.mp3"))
            engine.onEvent?(.time(100))
            player.close()
            player = makePlayer(keepingData: true)
            settings.values.resume = mode
            player.open(items("a.mp3"))
            return engine.loaded.last?.position
        }
        XCTAssertEqual(reopenedPosition(.always, duration: 200), 100)
        XCTAssertEqual(reopenedPosition(.longOnly, duration: 200), 0)
        XCTAssertEqual(reopenedPosition(.longOnly, duration: 2000), 100)
        XCTAssertEqual(reopenedPosition(.never, duration: 2000), 0)
    }

    func testRewindsAfterPauseUnlessUserMoved() {
        let player = makePlayer()
        settings.values.resumeRewind = 5
        openReady(player, items("a.mp3"))
        engine.onEvent?(.time(100))
        player.play()
        XCTAssertEqual(player.time, 100)
        player.pause()
        player.play()
        XCTAssertEqual(player.time, 95)

        player.pause()
        player.seek(to: 300)
        player.play()
        XCTAssertEqual(player.time, 300)
    }

    func testFixedRateAppliesToNewFiles() {
        let player = makePlayer()
        settings.values.fixedRate = 1.5
        openReady(player, items("a.mp3"))
        XCTAssertEqual(player.rate, 1.5)
        player.rate = 2
        openReady(player, items("b.mp3"))
        XCTAssertEqual(player.rate, 1.5)
    }

    // MARK: Yer işaretleri, tekrar, uyku

    func testMovingBetweenBookmarks() {
        let player = makePlayer()
        openReady(player, items("a.mp3"))
        XCTAssertFalse(player.canGo(.forward, by: .bookmark))
        for time in [200.0, 50] {
            engine.onEvent?(.time(time))
            XCTAssertNotNil(player.addBookmark())
            XCTAssertNil(player.addBookmark())
        }
        player.seek(to: 0)
        player.go(.forward, by: .bookmark)
        XCTAssertEqual(player.time, 50)
        player.go(.forward, by: .bookmark)
        XCTAssertEqual(player.time, 200)
        player.go(.forward, by: .bookmark)
        XCTAssertEqual(player.time, 200)
        engine.onEvent?(.time(201))
        player.go(.back, by: .bookmark)
        XCTAssertEqual(player.time, 50)
        player.go(.back, by: .bookmark)
        XCTAssertEqual(player.time, 0)
    }

    func testLoopBetweenTwoPoints() {
        let player = makePlayer()
        openReady(player, items("a.mp3", "b.mp3"))
        engine.onEvent?(.time(60))
        player.advanceLoop()
        player.advanceLoop()
        XCTAssertEqual(player.loop, .started(60), "Çok kısa aralık kabul edilmemeli")
        engine.onEvent?(.time(40))
        player.advanceLoop()
        XCTAssertEqual(player.loop, .on(40...60))
        XCTAssertEqual(engine.boundary, 60)
        XCTAssertEqual(player.time, 40)

        engine.onEvent?(.time(60))
        engine.onEvent?(.boundary)
        XCTAssertEqual(player.time, 40)
        XCTAssertTrue(player.isPlaying)

        player.advanceLoop()
        XCTAssertEqual(player.loop, .off)
        XCTAssertNil(engine.boundary)

        player.advanceLoop()
        player.next()
        XCTAssertEqual(player.loop, .off)
    }

    func testLoopEndingAtTheEndOfTheFile() {
        let player = makePlayer()
        openReady(player, items("a.mp3", "b.mp3"))
        engine.onEvent?(.time(900))
        player.advanceLoop()
        engine.onEvent?(.time(1000))
        player.advanceLoop()
        engine.onEvent?(.finished)
        XCTAssertEqual(player.current?.title, "a")
        XCTAssertEqual(player.time, 900)
        XCTAssertTrue(player.isPlaying)
    }

    func testRepeatingTheWholeQueue() {
        let player = makePlayer()
        settings.values.endAction = .repeatAll
        openReady(player, items("a.mp3", "b.mp3"), at: 1)
        XCTAssertTrue(player.hasNext)
        engine.onEvent?(.finished)
        XCTAssertEqual(player.current?.title, "a")
        engine.becomeReady()
        XCTAssertTrue(player.isPlaying)

        openReady(player, items("tek.mp3"))
        XCTAssertFalse(player.hasNext)
        engine.onEvent?(.time(1000))
        engine.onEvent?(.finished)
        XCTAssertEqual(player.time, 0)
        XCTAssertTrue(player.isPlaying)
    }

    /// Bazı dosyaların uzunluğu ancak çalarken öğrenilir.
    func testDurationLearnedWhilePlaying() {
        let player = makePlayer()
        engine.duration = 0
        openReady(player, items("yayın.ts"))
        player.sleepTimer.startUntilEndOfFile()
        engine.onEvent?(.time(30))
        XCTAssertEqual(engine.volume, 1, "uzunluk bilinmeden ses kısılmaz")
        player.skip(15)
        XCTAssertEqual(player.time, 45)
        engine.onEvent?(.duration(600))
        XCTAssertEqual(player.duration, 600)
        player.seek(to: 900)
        XCTAssertEqual(player.time, 600)
    }

    func testSleepTimerFadesAndPauses() async throws {
        let player = makePlayer()
        openReady(player, items("a.mp3"))
        let start = Date.now
        player.sleepTimer.start(minutes: 10, now: start)
        XCTAssertEqual(player.sleepTimer.minutesLeft, 10)
        player.sleepTimer.tick(now: start.addingTimeInterval(61))
        XCTAssertEqual(player.sleepTimer.minutesLeft, 9)
        XCTAssertEqual(engine.volume, 1)
        player.sleepTimer.tick(now: start.addingTimeInterval(590))
        XCTAssertEqual(engine.volume, 0.5, accuracy: 0.01)
        XCTAssertTrue(player.isPlaying)
        player.sleepTimer.tick(now: start.addingTimeInterval(600))
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(player.sleepTimer.mode)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(engine.volume, 1)
    }

    func testExpiredTimerDoesNotStopTheNextPlayback() {
        let player = makePlayer()
        openReady(player, items("a.mp3"))
        player.sleepTimer.start(minutes: 5, now: .now.addingTimeInterval(-299))
        player.pause()
        player.sleepTimer.discardIfExpired(now: .now.addingTimeInterval(10))
        XCTAssertNil(player.sleepTimer.mode)
        XCTAssertEqual(engine.volume, 1)
        player.play()
        XCTAssertTrue(player.isPlaying)
    }

    func testSleepAtTheEndOfTheFile() {
        let player = makePlayer()
        openReady(player, items("a.mp3", "b.mp3"))
        player.sleepTimer.startUntilEndOfFile()
        engine.onEvent?(.time(990))
        XCTAssertEqual(engine.volume, 0.5, accuracy: 0.01)
        engine.onEvent?(.finished)
        XCTAssertEqual(player.current?.title, "a")
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(player.sleepTimer.mode)
        XCTAssertEqual(engine.volume, 1)
    }

    // MARK: Dosyaya özel ayarlar

    func testFilesUseTheirOwnSettings() {
        let player = makePlayer()
        let files = items("a.mp3", "b.mp3")
        settings.values.skipForward = 30
        fileSettings.update(files[1].fingerprint) {
            $0.set(\.skipForward, to: 5)
            $0.set(\.equalizer, to: EqualizerSettings(preset: .speech))
            $0.set(\.endAction, to: .repeatFile)
            $0.set(\.playsVideoInBackground, to: false)
        }
        openReady(player, files)
        XCTAssertEqual(player.settings.skipForward, 30)
        XCTAssertEqual(engine.equalizer, EqualizerSettings())

        player.next()
        // Dosya hazır olmadan motor yeni sesi bilir.
        XCTAssertEqual(engine.equalizer.preset, .speech)
        XCTAssertFalse(engine.playsVideoInBackground)
        engine.becomeReady()
        engine.onEvent?(.time(100))
        player.skipForward()
        XCTAssertEqual(player.time, 105)
        engine.onEvent?(.finished)
        XCTAssertEqual(player.current?.title, "b")

        // Dosyanın dokunulmamış ayarları genel ayarı izler, dokunulmuş olanlar izlemez.
        settings.values.skipForward = 60
        settings.values.skipBackward = 45
        XCTAssertEqual(player.settings.skipForward, 5)
        XCTAssertEqual(player.settings.skipBackward, 45)

        player.close()
        XCTAssertEqual(engine.equalizer, EqualizerSettings())
        XCTAssertTrue(engine.playsVideoInBackground)
    }

    func testChangingTheOpenFilesSettingsAppliesAtOnce() {
        let player = makePlayer()
        let files = items("a.mp3")
        openReady(player, files)
        var updates = 0
        player.onChange = { updates += 1 }
        fileSettings.update(files[0].fingerprint) { $0.set(\.equalizer, to: EqualizerSettings(preset: .bass)) }
        XCTAssertEqual(engine.equalizer.preset, .bass)
        XCTAssertEqual(updates, 1)
        fileSettings.reset(files[0].fingerprint)
        XCTAssertEqual(engine.equalizer, EqualizerSettings())
        XCTAssertTrue(player.isPlaying)
    }

    /// Bir dosyanın kendi hızı ne diğer dosyaları ne de hatırlanan hızı değiştirir.
    func testOwnRateStaysWithTheFile() {
        let player = makePlayer()
        let files = items("a.mp3", "b.mp3")
        fileSettings.update(files[1].fingerprint) { $0.set(\.fixedRate, to: 2) }
        openReady(player, files)
        player.rate = 1.25
        player.next()
        XCTAssertEqual(player.rate, 2)
        XCTAssertEqual(engine.rate, 2)

        // Oynatıcıdaki hız menüsü bu dosyada yalnızca dosyanın hızını değiştirir.
        player.rate = 1.75
        XCTAssertEqual(engine.rate, 1.75)
        XCTAssertEqual(fileSettings.settings(for: files[1].fingerprint).applied(to: SettingsValues()).fixedRate, 1.75)
        engine.becomeReady()
        player.previous()
        XCTAssertEqual(player.rate, 1.25)
        XCTAssertEqual(engine.rate, 1.25)

        // Uygulama, hızı özel bir dosya açıkken kapansa da genel hız hatırlanır.
        player.next()
        XCTAssertEqual(makePlayer(keepingData: true).rate, 1.25)
    }

    func testOwnResumeMode() {
        let player = makePlayer()
        let files = items("a.mp3", "b.mp3")
        fileSettings.update(files[0].fingerprint) { $0.set(\.resume, to: .never) }
        for index in [0, 1] {
            openReady(player, files, at: index)
            engine.onEvent?(.time(400))
            player.close()
            openReady(player, files, at: index)
            XCTAssertEqual(engine.loaded.last?.position, index == 0 ? 0 : 400)
            player.close()
        }
    }

    // MARK: Kitaplar

    private func openBook(_ player: PlayerController, _ text: String = Book.example) throws -> Book {
        let book = try Book.make(text)
        player.open(items("kitap.epub"))
        engine.becomeReady(book)
        return book
    }

    private func sentence(_ player: PlayerController) -> String? { player.book.map { $0.sentence(at: $0.offset(at: player.time)).text } }

    func testBookSteps() throws {
        let player = makePlayer()
        _ = try openBook(player)
        player.pause()
        XCTAssertEqual(player.bookStep, .sentence)
        player.step(.forward)
        player.step(.forward)
        XCTAssertEqual(sentence(player), "İkinci cümle burada.")
        player.changeBookStep(.back)
        XCTAssertEqual(player.bookStep, .sentence, "başta durmalı")
        player.changeBookStep(.forward)
        XCTAssertEqual(player.bookStep, .paragraph)
        player.step(.forward)
        XCTAssertEqual(sentence(player), "Dördüncü cümle burada.")
        player.bookStep = .page
        player.step(.forward)
        XCTAssertEqual(sentence(player), "İki")
        player.step(.forward)
        XCTAssertEqual(sentence(player), "İki", "son sayfada kalmalı")
        player.step(.back)
        XCTAssertEqual(player.time, 0)
        player.bookStep = .seconds60
        player.step(.forward)
        XCTAssertEqual(sentence(player), "Altıncı cümle burada.", "kitabı bitirmemeli")
        player.changeBookStep(.forward)
        XCTAssertEqual(player.bookStep, .seconds60)
        XCTAssertEqual(settings.bookStep, .seconds60)

        player.bookStep = .bookmark
        player.step(.back)
        XCTAssertEqual(sentence(player), "Altıncı cümle burada.", "işaret yokken yer kaybolmamalı")
        XCTAssertNotNil(player.addBookmark())
        player.seek(to: 0)
        player.step(.forward)
        XCTAssertEqual(sentence(player), "Altıncı cümle burada.")
    }

    func testChapterStepNeedsChapters() throws {
        let player = makePlayer()
        settings.values.bookStep = .chapter
        _ = try openBook(player, "Bir cümle. İki cümle.")
        XCTAssertEqual(player.bookStep, .sentence)
        XCTAssertFalse(player.bookSteps.contains(.chapter))
    }

    func testBookStepOfOneFile() throws {
        let player = makePlayer()
        _ = try openBook(player)
        fileSettings.update(try XCTUnwrap(player.current).fingerprint) { $0.set(\.bookStep, to: .page) }
        player.changeBookStep(.forward)
        XCTAssertEqual(player.bookStep, .chapter)
        XCTAssertEqual(settings.bookStep, .sentence)
    }

    func testBookContinuesFromTheSentenceStart() throws {
        let player = makePlayer()
        let book = try openBook(player)
        let start = book.sentences[1].start
        engine.onEvent?(.time(book.time(at: start + 9)))
        player.pause()
        player.play()
        XCTAssertEqual(player.time, book.time(at: start))

        settings.values.resumesAtSentenceStart = false
        engine.onEvent?(.time(book.time(at: start + 9)))
        player.pause()
        player.play()
        XCTAssertEqual(player.time, book.time(at: start + 9))
    }

    func testBookSlider() throws {
        let player = makePlayer()
        let book = try openBook(player, (1...400).map { "Bu, belgenin \($0) numaralı cümlesidir." }.joined(separator: "\n"))
        player.slide(.forward)
        player.slide(.forward)
        XCTAssertEqual(book.percent(at: book.offset(at: player.time)), 10)
        player.slide(.back)
        XCTAssertEqual(book.percent(at: book.offset(at: player.time)), 5)
        player.seek(toPercent: 100)
        XCTAssertEqual(sentence(player), book.sentences.last?.text)
        XCTAssertEqual(player.status, .ready)
    }

    func testGoesToPagesAndChapters() throws {
        let player = makePlayer()
        XCTAssertFalse(player.go(toPage: 1), "kitap açık değil")
        // Üçüncü sayfa ile sonuncusu boş.
        let book = try openBook(player, Book.example + "\n---\n---\n#Üç\nYedinci cümle burada. Sekizinci cümle burada.\n---\n")
        XCTAssertEqual(book.pageStarts.count, 5)
        XCTAssertTrue(player.go(toPage: 2))
        XCTAssertEqual(sentence(player), "İki")
        XCTAssertTrue(player.go(toPage: 1))
        XCTAssertEqual(player.time, 0)
        for page in [0, 6] { XCTAssertFalse(player.go(toPage: page)) }
        XCTAssertEqual(player.time, 0, "olmayan sayfa yeri değiştirmemeli")
        XCTAssertTrue(player.go(toPage: 3))
        XCTAssertEqual(sentence(player), "Üç")
        XCTAssertTrue(player.go(toPage: 5))
        XCTAssertEqual(sentence(player), "Sekizinci cümle burada.", "kitabı bitirmemeli")
        XCTAssertEqual(player.status, .ready)

        for chapter in book.chapters {
            player.go(to: chapter)
            XCTAssertEqual(sentence(player), chapter.title)
        }
        XCTAssertEqual(book.chapters.map(\.title), ["Bir", "İki", "Üç"])
    }

    /// En yavaş hız uygulama kapanıp açılınca da sürer.
    func testSlowestRateIsRemembered() throws {
        let player = makePlayer()
        openReady(player, items("a.mp3"))
        player.rate = 0.25
        XCTAssertEqual(engine.rate, 0.25)
        let reopened = makePlayer(keepingData: true)
        XCTAssertEqual(reopened.rate, 0.25)
        _ = try openBook(reopened)
        XCTAssertEqual(reopened.rate, 1)
        let normal = reopened.shown(reopened.duration)
        reopened.rate = 0.25
        XCTAssertEqual(reopened.shown(reopened.duration), normal * 4, accuracy: 0.1)
    }

    func testBooksRememberTheirOwnSpeedAndVoice() throws {
        let player = makePlayer()
        openReady(player, items("a.mp3"))
        player.rate = 1.5
        _ = try openBook(player)
        XCTAssertEqual(player.rate, 1)
        player.rate = 2
        openReady(player, items("b.mp3"))
        XCTAssertEqual(player.rate, 1.5)

        // Bir kitapta seçilen hız diğer kitapları değiştirmez; onlar standart hızla açılır.
        settings.values.bookRate = 3
        player.settingsChanged()
        XCTAssertEqual(player.rate, 1.5)
        player.open(items("roman.epub"))
        XCTAssertEqual(player.rate, 3)
        XCTAssertFalse(player.hasOwnRate)
        _ = try openBook(player)
        XCTAssertEqual(player.rate, 2)
        XCTAssertTrue(player.hasOwnRate)
        settings.values.sentencePause = 750
        settings.values.bookVoice = "ses"
        player.settingsChanged()
        XCTAssertEqual(engine.speech, SpeechSettings(voice: "ses", pause: 0.75))

        let reopened = makePlayer(keepingData: true)
        _ = try openBook(reopened)
        XCTAssertEqual(reopened.rate, 2)
    }

    /// 0.12.0'ın bütün kitaplar için hatırladığı hız, standart hız olur.
    func testOldBookRateBecomesTheStandard() {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defaults.set(Float(2.5), forKey: "kitap-hizi")
        _ = makePlayer(keepingData: true)
        XCTAssertEqual(settings.bookRate, 2.5)
        settings.values.bookRate = 1
        _ = makePlayer(keepingData: true)
        XCTAssertEqual(settings.bookRate, 1)
    }

    /// Kitabın süresi seçilen hıza göredir; saniyeyle sarmak da gerçek saniye kadar götürür.
    func testBookTimesFollowTheSpeed() throws {
        let player = makePlayer()
        let book = try openBook(player, (1...400).map { "Bu, belgenin \($0) numaralı cümlesidir." }.joined(separator: "\n"))
        let slow = player.shown(player.duration)
        XCTAssertEqual(slow, Double(book.length) / player.pace.speed(voice: nil, language: book.language), accuracy: 1)
        player.rate = 5
        XCTAssertEqual(player.shown(player.duration), slow / 5, accuracy: 1)
        XCTAssertEqual(player.timeScale(of: .book, try XCTUnwrap(player.current).fingerprint, book: book), player.timeScale)
        XCTAssertEqual(player.timeScale(of: .audio, "ses.mp3|1"), 1)

        player.skip(30)
        XCTAssertEqual(player.shown(player.time), 30, accuracy: 0.01)

        // Cümle aralarındaki bekleme de süreye girer.
        settings.values.sentencePause = 1000
        player.settingsChanged()
        XCTAssertEqual(player.shown(player.duration), slow / 5 + 400, accuracy: 2)
    }

    func testReadingPaceIsLearned() throws {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let pace = ReadingPace(defaults: defaults)
        let start = pace.speed(voice: "ses", language: "tr")
        XCTAssertEqual(pace.wordsPerMinute(at: 1, voice: "ses", book: nil), 115)
        // Takılan bir cümle hesabı bozmamalı.
        pace.learn(characters: 50, seconds: 600, voice: "ses", language: "tr")
        XCTAssertEqual(pace.speed(voice: "ses", language: "tr"), start)
        for _ in 0..<200 { pace.learn(characters: 80, seconds: 4, voice: "ses", language: "tr") }
        XCTAssertEqual(pace.speed(voice: "ses", language: "tr"), 20, accuracy: 0.8)
        XCTAssertEqual(pace.speed(voice: "başka", language: "tr"), start)

        // Küçük oynamalarda kalan süre zıplamaz.
        let shown = pace.speed(voice: "ses", language: "tr")
        pace.learn(characters: 80, seconds: 3.8, voice: "ses", language: "tr")
        XCTAssertEqual(pace.speed(voice: "ses", language: "tr"), shown)
        XCTAssertEqual(ReadingPace(defaults: defaults).speed(voice: "ses", language: "tr"), 20, accuracy: 0.8)
    }

    func testBookProblems() throws {
        let player = makePlayer()
        player.open(items("kitap.pdf"))
        engine.onEvent?(.rejected("Neden"))
        XCTAssertEqual(player.status, .failed)
        XCTAssertEqual(player.failure, "Neden")
        _ = try openBook(player)
        XCTAssertNil(player.failure)
        engine.onEvent?(.playing(false))
        engine.onEvent?(.problem("Sorun"))
        XCTAssertEqual(player.problem, "Sorun")
        session.onInterruptionEnded?(true)
        XCTAssertFalse(player.isPlaying)
    }
}
