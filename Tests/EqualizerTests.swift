import AVFoundation
import XCTest
@testable import FePlay

final class EqualizerTests: XCTestCase {
    func testChangingABandStartsFromTheCurrentPreset() {
        var settings = EqualizerSettings()
        XCTAssertFalse(settings.isActive)
        settings.preset = .bass
        XCTAssertTrue(settings.isActive)
        settings.set(-3, forBand: 9)
        XCTAssertEqual(settings.preset, .custom)
        XCTAssertEqual(settings.gains, [6, 5, 4, 2, 0, 0, 0, 0, 0, -3])
        settings.set(40, forBand: 0)
        XCTAssertEqual(settings.gains[0], 12)

        // Kendi ayarı, başka bir hazır ayar denenince kaybolmaz.
        settings.preset = .flat
        XCTAssertFalse(settings.isActive)
        settings.preset = .custom
        XCTAssertEqual(settings.gains[9], -3)
    }

    func testGainBetweenBands() {
        let settings = EqualizerSettings(preset: .bass)
        XCTAssertEqual(settings.gain(at: 10), 6)
        XCTAssertEqual(settings.gain(at: 62), 5)
        XCTAssertEqual(settings.gain(at: 88), 4.5, accuracy: 0.05)
        XCTAssertEqual(settings.gain(at: 20000), 0)
        for preset in EqualizerSettings.Preset.allCases {
            XCTAssertEqual(EqualizerSettings(preset: preset).gains.count, EqualizerSettings.frequencies.count)
        }
    }

    func testTexts() {
        XCTAssertEqual(EqualizerSettings.spokenName(of: 1000), "1 kilohertz, orta")
        XCTAssertEqual(EqualizerSettings.spokenText(-3), "eksi 3 desibel")
        XCTAssertEqual(EqualizerSettings.shortText(4), "+4 dB")
        XCTAssertEqual(EqualizerSettings(preset: .speech, boost: .medium).summary, "Konuşma, ses yükseltme orta")
        XCTAssertEqual(EqualizerSettings(boost: .high).summary, "Ses yükseltme yüksek")
        XCTAssertEqual(EqualizerSettings().summary, "Kapalı")
    }

    @MainActor
    func testSettingsFromAnOlderVersionKeepTheirValues() {
        let values = AppSettings.values(from: Data(#"{"skipForward":45}"#.utf8))
        XCTAssertEqual(values.skipForward, 45)
        XCTAssertEqual(values.equalizer, EqualizerSettings())
    }

    // MARK: Ses

    /// Süzgeçler oturduktan sonraki tepe değeri. `interleaved`: iki kanal tek tamponda.
    private func peak(_ settings: EqualizerSettings, frequency: Double, level: Float, interleaved: Bool = false) -> Float {
        let rate = 44100.0
        let frames = 22050
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 2, interleaved: interleaved)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
        buffer.frameLength = AVAudioFrameCount(frames)
        let list = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        for part in list {
            let samples = part.mData!.assumingMemoryBound(to: Float.self)
            let stride = Int(part.mNumberChannels)
            for index in 0..<(frames * stride) {
                samples[index] = level * Float(sin(2 * Double.pi * frequency * Double(index / stride) / rate))
            }
        }
        let processor = EqualizerProcessor(settings: settings)
        processor.prepare(format.streamDescription.pointee)
        processor.process(list, frames: frames)
        XCTAssertEqual(processor.processedFrames, frames)

        var highest: Float = 0
        for part in list {
            let samples = part.mData!.assumingMemoryBound(to: Float.self)
            let count = frames * Int(part.mNumberChannels)
            for index in (count / 2)..<count { highest = max(highest, abs(samples[index])) }
        }
        return highest
    }

    func testBandsChangeOnlyTheirOwnRegion() {
        var settings = EqualizerSettings()
        settings.set(12, forBand: 5)
        XCTAssertEqual(peak(settings, frequency: 1000, level: 0.1), 0.398, accuracy: 0.01)
        XCTAssertEqual(peak(settings, frequency: 1000, level: 0.1, interleaved: true), 0.398, accuracy: 0.01)
        XCTAssertEqual(peak(settings, frequency: 60, level: 0.1), 0.1, accuracy: 0.005)
        settings.set(-12, forBand: 5)
        XCTAssertEqual(peak(settings, frequency: 1000, level: 0.1), 0.025, accuracy: 0.003)
    }

    func testBoostNeverOverflows() {
        XCTAssertEqual(peak(EqualizerSettings(boost: .high), frequency: 440, level: 0.1), 0.251, accuracy: 0.005)
        let loud = peak(EqualizerSettings(preset: .bass, boost: .high), frequency: 62, level: 0.9)
        XCTAssertLessThanOrEqual(loud, 0.975)
        XCTAssertGreaterThan(loud, 0.8)
    }
}
