import AVFoundation
import MobileVLCKit
import XCTest
@testable import FePlay

/// Motorların gerçek dosyalarla, gerçekten çalarak denenmesi.
@MainActor
final class MediaEngineTests: XCTestCase {
    private var engine: MediaEngine!
    private var events: [PlaybackEvent] = []

    override func setUp() async throws {
        try AVAudioSession.sharedInstance().setCategory(.playback)
        events = []
        engine = MediaEngine()
        engine.onEvent = { [weak self] in self?.events.append($0) }
    }

    override func tearDown() async throws {
        engine.unload()
        engine = nil
    }

    private func sample(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: nil), name)
    }

    /// Koşul sağlanana dek bekler. GitHub'ın makinesi bazen öyle yavaşlıyor ki VLC'nin açılışı yarım dakikayı buluyor.
    private func wait(_ what: String, seconds: Double = 60, until isDone: () -> Bool) async throws {
        let end = Date.now.addingTimeInterval(seconds)
        while !isDone() {
            guard Date.now < end else { return XCTFail("\(what) beklenirken süre doldu; olaylar: \(events.suffix(5))") }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private var details: MediaDetails? {
        events.compactMap { if case let .ready(details) = $0 { details } else { nil } }.last
    }

    private var times: [Double] { events.compactMap { if case let .time(time) = $0 { time } else { nil } } }

    private func open(_ name: String, at position: Double = 0) async throws -> MediaDetails {
        engine.load(try sample(name), startAt: position)
        try await wait("\(name) açılması") { details != nil || events.contains(.failed) }
        return try XCTUnwrap(details, name)
    }

    func testOpensEverySample() async throws {
        for (name, duration, hasVideo) in [
            ("ornek.mkv", 20.0, true), ("ornek.avi", 6.0, true), ("ornek.webm", 6.0, true),
            ("ornek.wma", 30.0, false), ("ornek.ogg", 30.0, false), ("ornek.opus", 30.0, false),
        ] {
            events = []
            let details = try await open(name)
            XCTAssertEqual(details.duration, duration, accuracy: 0.5, "\(name), VLC: \(engine.usesVLC)")
            XCTAssertEqual(details.hasVideo, hasVideo, name)
            XCTAssertEqual(engine.videoView != nil, hasVideo && engine.usesVLC, name)
            engine.play()
            try await wait("\(name) çalması") { (times.last ?? 0) > 0.6 }
            let probed = await MediaProbe.duration(of: try sample(name))
            XCTAssertEqual(try XCTUnwrap(probed, name), duration, accuracy: 0.5, name)
            XCTAssertFalse(events.contains { if case .duration = $0 { true } else { false } }, name)
        }
    }

    /// iOS'un açamadığı dosyaların bilgisini VLC okur.
    func testReadsContentOfOtherFormats() async throws {
        for (name, hasVideo) in [("ornek.mkv", true), ("ornek.wma", false), ("ornek.opus", false)] {
            let read = await MediaContent.read(try sample(name))
            let content = try XCTUnwrap(read, name)
            print("FePlay: \(name): \((content.videoLines + content.audioLines).map(\.value))")
            XCTAssertGreaterThan(content.duration, 5, name)
            XCTAssertEqual(content.video != nil, hasVideo, name)
            if let video = content.video {
                XCTAssertGreaterThan(video.width, 0, name)
                XCTAssertGreaterThan(video.height, 0, name)
                XCTAssertNotNil(video.codec, name)
            }
            let audio = try XCTUnwrap(content.audio, name)
            XCTAssertGreaterThan(audio.sampleRate, 7000, name)
            XCTAssertGreaterThan(audio.channels, 0, name)
            XCTAssertNotNil(audio.codec, name)
        }
    }

    func testAppleFilesDoNotUseVLC() async throws {
        let video = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        try UITestSupport.writeVideo(to: video, seconds: 2)
        defer { try? FileManager.default.removeItem(at: video) }
        engine.load(video, startAt: 0)
        try await wait("videonun açılması") { details != nil }
        XCTAssertFalse(engine.usesVLC)
        XCTAssertNil(engine.videoView)
    }

    func testStartsAtThePositionPausesAndSeeks() async throws {
        _ = try await open("ornek.mkv", at: 10)
        XCTAssertTrue(engine.usesVLC)
        engine.play()
        try await wait("ilk konum") { !times.isEmpty }
        XCTAssertEqual(times[0], 10.5, accuracy: 1.5)

        engine.pause()
        try await Task.sleep(for: .milliseconds(500))
        let count = times.count
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(times.count, count, "duraklatılınca konum ilerlememeli")

        engine.seek(to: 3)
        engine.play()
        try await wait("sarma") { times.count > count + 1 }
        XCTAssertEqual(times[count], 3.5, accuracy: 1.5)

        // Açılırken istenen konum da geçerli olur.
        events = []
        engine.load(try sample("ornek.mkv"), startAt: 0)
        try await wait("yeniden açılma") { details != nil }
        engine.play()
        engine.seek(to: 15)
        try await wait("açılırken sarma") { (times.last ?? 0) > 14 }
        XCTAssertFalse(events.contains(.failed))
    }

    /// 0,25 kat, hem VLC'de hem iOS'un oynatıcısında gerçekten dörtte bir hızdır.
    func testSlowestRate() async throws {
        let video = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        try UITestSupport.writeVideo(to: video, seconds: 10)
        defer { try? FileManager.default.removeItem(at: video) }
        engine.rate = 0.25
        for file in [try sample("ornek.mkv"), try sample("ornek.ogg"), video] {
            events = []
            engine.load(file, startAt: 0)
            try await wait("açılma") { details != nil }
            engine.play()
            try await wait("çalma") { (times.last ?? 0) > 0.3 }
            let (start, first) = (Date.now, times.last ?? 0)
            try await Task.sleep(for: .seconds(10))
            let speed = ((times.last ?? 0) - first) / Date.now.timeIntervalSince(start)
            print("FePlay: \(file.pathExtension) 0,25 katta \(speed)")
            XCTAssertEqual(speed, 0.25, accuracy: 0.12, file.pathExtension)
            engine.unload()
        }
    }

    func testPausingWhileOpeningIsRespected() async throws {
        _ = try await open("ornek.mkv")
        engine.play()
        engine.pause()
        try await Task.sleep(for: .seconds(2))
        XCTAssertLessThan(times.last ?? 0, 0.5)
    }

    func testFinishesAndPlaysAgain() async throws {
        _ = try await open("ornek.avi", at: 4.5)
        engine.play()
        try await wait("dosyanın bitmesi") { events.contains(.finished) }
        XCTAssertEqual(events.count(where: { $0 == .finished }), 1)

        events = []
        engine.seek(to: 0)
        engine.play()
        try await wait("yeniden çalma") { (times.last ?? 0) > 0.6 }
        XCTAssertLessThan(times[0], 2)
    }

    /// VLC kapanırken yeniden başlatmak ana iş parçacığını bekletmemeli.
    func testRestartingDoesNotBlock() async throws {
        for round in 1...8 {
            events = []
            _ = try await open(round.isMultiple(of: 2) ? "ornek.avi" : "ornek.mkv", at: 1)
            engine.play()
            try await wait("\(round). açılış") { !times.isEmpty }
            let start = ContinuousClock.now
            engine.unload()
            XCTAssertLessThan(ContinuousClock.now - start, .seconds(1), "kapatma, \(round)")
        }
        events = []
        _ = try await open("ornek.avi", at: 5)
        for round in 1...4 {
            events = []
            engine.seek(to: 5)
            let start = ContinuousClock.now
            engine.play()
            XCTAssertLessThan(ContinuousClock.now - start, .seconds(1), "başlatma, \(round)")
            try await wait("\(round). bitiş") { events.contains(.finished) }
        }
    }

    /// Motor, VLC görüntüyü açarken silinirse uygulama donmamalı.
    func testRemovingTheEngineWhileOpeningDoesNotBlock() async throws {
        for round in 0..<10 {
            events = []
            _ = try await open("ornek.mkv")
            engine.play()
            try await Task.sleep(for: .milliseconds(round * 30))
            engine = nil
            let start = ContinuousClock.now
            try await Task.sleep(for: .milliseconds(1300))
            XCTAssertLessThan(ContinuousClock.now - start, .seconds(3), "\(round)")
            engine = MediaEngine()
            engine.onEvent = { [weak self] in self?.events.append($0) }
        }
    }

    /// Ana iş parçacığı o sırada uzun süre meşgulse VLCKit'in bekleyen bildirimleri oynatıcıya en son tutunan
    /// olur. Oynatıcı onlarla birlikte ana iş parçacığında silinirse uygulama bir daha açılmamak üzere donar.
    func testRemovingTheEngineWhileBusyDoesNotBlock() async throws {
        for round in 0..<10 {
            events = []
            _ = try await open("ornek.mkv")
            engine.play()
            try await Task.sleep(for: .milliseconds(round * 30))
            engine = nil
            Self.blockMainThread(seconds: 1.5)
            let start = ContinuousClock.now
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertLessThan(ContinuousClock.now - start, .seconds(3), "\(round)")
            engine = MediaEngine()
            engine.onEvent = { [weak self] in self?.events.append($0) }
        }
    }

    private static func blockMainThread(seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    func testBoundaryAndRate() async throws {
        _ = try await open("ornek.mkv", at: 2)
        engine.rate = 2
        engine.boundary = 5
        engine.play()
        // VLC'nin açılış süresi makineye göre değişir; hız, ilk konumdan sonra ölçülür.
        try await wait("ilk konum") { !times.isEmpty }
        let (start, position) = (Date.now, times[0])
        try await wait("sınır") { events.contains(.boundary) }
        XCTAssertEqual(times.last ?? 0, 5, accuracy: 1)
        try await wait("ilerleme") { (times.last ?? 0) > 12 }
        let speed = ((times.last ?? 0) - position) / Date.now.timeIntervalSince(start)
        XCTAssertEqual(speed, 2, accuracy: 0.4)
    }

    func testBrokenFileFailsInBothEngines() async throws {
        let broken = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mkv")
        try Data("video değil".utf8).write(to: broken)
        defer { try? FileManager.default.removeItem(at: broken) }
        engine.load(broken, startAt: 0)
        try await wait("hata") { events.contains(.failed) }
        XCTAssertNil(details)
        let duration = await MediaProbe.duration(of: broken)
        XCTAssertNil(duration)
    }

    /// VLCKit güncellenirse duraklatınca VoiceOver'ı kesebilen davranış geri gelmesin.
    func testVLCDoesNotCloseTheAudioSession() async {
        await VLCRuntime.prepare()
        XCTAssertTrue(VLCRuntime.isAudioSessionKept)
    }

    func testVLCUsesTheSameBands() async {
        await VLCRuntime.prepare()
        let bands = VLCAudioEqualizer().bands.map { Double($0.frequency) }
        XCTAssertEqual(bands.count, EqualizerSettings.frequencies.count)
        for (band, frequency) in zip(bands, EqualizerSettings.frequencies) { XCTAssertEqual(band, frequency, accuracy: frequency * 0.03) }
    }

    // MARK: Ekolayzer

    func testEqualizerWorksWhilePlaying() async throws {
        let audio = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        try UITestSupport.silentWAV(seconds: 30, sampleRate: 44100).write(to: audio)
        defer { try? FileManager.default.removeItem(at: audio) }
        let engine = AVPlayerEngine()
        engine.onEvent = { [weak self] in self?.events.append($0) }
        defer { engine.unload() }
        engine.load(audio, startAt: 0)
        try await wait("sesin açılması") { details != nil }
        engine.play()
        try await wait("çalma") { (times.last ?? 0) > 0.5 }
        XCTAssertTrue(engine.processors.isEmpty)

        // Çalarken açılınca ses işleyiciden geçmeye başlar.
        engine.equalizer = EqualizerSettings(preset: .speech)
        try await wait("ekolayzerin devreye girmesi") { (engine.processors.first?.processedFrames ?? 0) > 0 }
        let processor = engine.processors.first
        engine.equalizer = EqualizerSettings(preset: .bass)
        XCTAssertTrue(engine.processors.first === processor)
        let time = times.last ?? 0
        try await wait("çalmanın sürmesi") { (times.last ?? 0) > time + 1 }
        engine.equalizer = EqualizerSettings()
        XCTAssertTrue(engine.processors.isEmpty)
    }

    func testEqualizerDoesNotStopVLC() async throws {
        engine.equalizer = EqualizerSettings(preset: .speech, boost: .high)
        _ = try await open("ornek.mkv")
        engine.play()
        try await wait("çalma") { (times.last ?? 0) > 0.6 }
        for preset in [EqualizerSettings.Preset.bass, .flat, .music] {
            engine.equalizer = EqualizerSettings(preset: preset)
            let time = times.last ?? 0
            try await wait("\(preset) ile çalma") { (times.last ?? 0) > time + 0.8 }
        }
        XCTAssertFalse(events.contains(.failed))
    }

    func testOggLength() throws {
        XCTAssertEqual(try XCTUnwrap(OggLength.seconds(of: sample("ornek.opus"))), 30, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(OggLength.seconds(of: sample("ornek.ogg"))), 30, accuracy: 0.05)
        XCTAssertNil(OggLength.seconds(of: try sample("ornek.mkv")))
    }

    func testKinds() {
        for name in ["ogg", "opus", "WMA", "mka", "mp3", "flac"] {
            XCTAssertEqual(MediaItem.Kind(fileExtension: name), .audio, name)
        }
        for name in ["mkv", "avi", "webm", "wmv", "flv", "mp4"] {
            XCTAssertEqual(MediaItem.Kind(fileExtension: name), .video, name)
        }
    }
}
