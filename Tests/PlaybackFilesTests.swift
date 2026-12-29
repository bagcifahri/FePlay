import XCTest
@testable import FePlay

/// Gerçek dosyalarla çalışan parçalar.
@MainActor
final class PlaybackFilesTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func load(_ url: URL) async -> PlaybackEvent? {
        let engine = AVPlayerEngine()
        var result: PlaybackEvent?
        let done = expectation(description: "motor yanıt verdi")
        engine.onEvent = { event in
            switch event {
            case .ready, .failed:
                guard result == nil else { return }
                result = event
                done.fulfill()
            default: break
            }
        }
        engine.load(url, startAt: 0)
        await fulfillment(of: [done], timeout: 20)
        engine.unload()
        return result
    }

    func testEngineReadsAudioAndVideo() async throws {
        let audio = root.appending(path: "ses.wav")
        try UITestSupport.silentWAV(seconds: 72).write(to: audio)
        guard case let .ready(audioDetails) = await load(audio) else { return XCTFail("ses açılmadı") }
        XCTAssertEqual(audioDetails.duration, 72, accuracy: 0.1)
        XCTAssertFalse(audioDetails.hasVideo)

        let video = root.appending(path: "video.mp4")
        try UITestSupport.writeVideo(to: video, seconds: 2)
        guard case let .ready(videoDetails) = await load(video) else { return XCTFail("video açılmadı") }
        XCTAssertTrue(videoDetails.hasVideo)
    }

    func testEngineReportsBrokenFile() async throws {
        let broken = root.appending(path: "bozuk.mp3")
        try Data("ses değil".utf8).write(to: broken)
        let result = await load(broken)
        XCTAssertEqual(result, .failed)
    }

    func testRecentsSurviveRestartAndNoticeMissingFiles() throws {
        let file = root.appending(path: "Ders 1.m4a")
        try Data("ses".utf8).write(to: file)
        let store = RecentStore(directory: root)
        store.record(MediaItem(url: file))
        store.record(MediaItem(url: file))
        store.record(MediaItem(url: file, isListed: true))

        let reopened = RecentStore(directory: root)
        XCTAssertEqual(reopened.entries.map(\.title), ["Ders 1"])
        let entry = try XCTUnwrap(reopened.entries.first)
        XCTAssertEqual(reopened.resolve(entry)?.title, "Ders 1")

        try FileManager.default.removeItem(at: file)
        XCTAssertNil(reopened.resolve(entry))
    }

    func testRecentsRememberTheDuration() throws {
        let file = root.appending(path: "Ders 1.m4a")
        try Data("ses".utf8).write(to: file)
        let store = RecentStore(directory: root)
        store.record(MediaItem(url: file))
        XCTAssertNil(store.entries.first?.duration)
        store.setDuration(90, for: MediaItem(url: file))
        // Yeniden açılınca da kaybolmaz.
        store.record(MediaItem(url: file))
        XCTAssertEqual(RecentStore(directory: root).entries.map(\.duration), [90])
    }

    func testProgressText() throws {
        func entry(_ position: Double, _ duration: Double?) -> PositionStore.Entry {
            PositionStore.Entry(position: position, savedAt: .now, duration: duration)
        }
        let started = try XCTUnwrap(FileProgress(entry(1823, nil), duration: 2410))
        XCTAssertEqual(started.text, "30 dakika 23 saniye / 40 dakika 10 saniye, %75")
        XCTAssertEqual(started.spoken, "30 dakika 23 saniye, toplam 40 dakika 10 saniye, yüzde 75")

        let new = try XCTUnwrap(FileProgress(nil, duration: 72.4))
        XCTAssertEqual(new.text, "1 dakika 12 saniye")
        XCTAssertEqual(new.spoken, new.text)
        // Süre dosyanın kendisinden bilinmiyorsa kalınan yerin kaydından alınır.
        XCTAssertEqual(FileProgress(entry(50, 100), duration: nil)?.percent, 50)
        XCTAssertEqual(FileProgress(entry(500, 100), duration: 100)?.percent, 100)
        XCTAssertNil(FileProgress(nil, duration: nil))
        XCTAssertNil(FileProgress(entry(50, nil), duration: 0))
        XCTAssertNotNil(FileProgress(nil, duration: 0.2))
        // Kitabın süresi okuma hızına göre değişir, yüzdesi değişmez.
        let fast = try XCTUnwrap(FileProgress(entry(100, nil), duration: 400, scale: 0.5))
        XCTAssertEqual(fast.position, 50)
        XCTAssertEqual(fast.duration, 200)
        XCTAssertEqual(fast.percent, 25)
    }

    func testReadsContent() async throws {
        let audio = root.appending(path: "ses.wav")
        try UITestSupport.silentWAV(seconds: 10).write(to: audio)
        let soundRead = await MediaContent.read(audio)
        let sound = try XCTUnwrap(soundRead)
        XCTAssertEqual(sound.duration, 10, accuracy: 0.1)
        XCTAssertNil(sound.video)
        XCTAssertEqual(sound.audioLines.map(\.value), ["PCM (sıkıştırılmamış)", "8 kilohertz", "Mono"])

        let video = root.appending(path: "video.mp4")
        try UITestSupport.writeVideo(to: video, seconds: 2)
        let movieRead = await MediaContent.read(video)
        let movie = try XCTUnwrap(movieRead)
        XCTAssertEqual(movie.videoLines.map(\.title), ["Görüntü kodlaması", "Çözünürlük", "Kare hızı"])
        XCTAssertEqual(movie.videoLines.prefix(2).map(\.value), ["H.264", "640 × 360"])
        XCTAssertNil(movie.audio)

        let broken = root.appending(path: "bozuk.mkv")
        try Data("video değil".utf8).write(to: broken)
        let nothing = await MediaContent.read(broken)
        XCTAssertNil(nothing)
    }

    func testCodecNames() {
        XCTAssertEqual(MediaContent.codecName(0x6176_6331), "H.264")
        XCTAssertEqual(MediaContent.codecName(0x6161_6320), "AAC")
        XCTAssertEqual(MediaContent.codecName(0x5859_5A31), "XYZ1")
        XCTAssertNil(MediaContent.codecName(0x6D73_0002))
        XCTAssertEqual([1, 2, 6].map(MediaContent.channelText), ["Mono", "Stereo", "6 kanal"])
    }

    func testTimeText() {
        XCTAssertEqual(TimeText.clock(0), "0:00")
        XCTAssertEqual(TimeText.clock(192.9), "3:12")
        XCTAssertEqual(TimeText.clock(3723), "1:02:03")
        XCTAssertEqual(TimeText.clock(-3), "0:00")
        XCTAssertEqual(TimeText.clock(.nan), "0:00")
        XCTAssertEqual(RateText.short(1), "1x")
        XCTAssertEqual(RateText.short(3, wordsPerMinute: 350), "3x · 350 kelime/dk")
        XCTAssertEqual(RateText.spoken(3, wordsPerMinute: 350), "3 kat, dakikada 350 kelime")
    }
}
