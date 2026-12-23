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
        store.record(MediaItem(url: file, isInInbox: true))

        let reopened = RecentStore(directory: root)
        XCTAssertEqual(reopened.entries.map(\.title), ["Ders 1"])
        let entry = try XCTUnwrap(reopened.entries.first)
        XCTAssertEqual(reopened.resolve(entry)?.title, "Ders 1")

        try FileManager.default.removeItem(at: file)
        XCTAssertNil(reopened.resolve(entry))
    }

    func testTimeText() {
        XCTAssertEqual(TimeText.clock(0), "0:00")
        XCTAssertEqual(TimeText.clock(192.9), "3:12")
        XCTAssertEqual(TimeText.clock(3723), "1:02:03")
        XCTAssertEqual(TimeText.clock(-3), "0:00")
        XCTAssertEqual(TimeText.clock(.nan), "0:00")
        XCTAssertEqual(RateText.short(1), "1x")
    }
}
