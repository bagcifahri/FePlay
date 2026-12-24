import CoreAudio
import Foundation
import os

/// Sesi gerçek zamanlı işler: on bant, ses yükseltme ve taşmayı önleyen sınırlayıcı.
/// `process` sesin iş parçacığında çalışır; orada bellek ayrılmaz ve kilit beklenmez.
final class EqualizerProcessor: @unchecked Sendable {
    private struct Filter {
        var b0: Float = 1
        var b1: Float = 0
        var b2: Float = 0
        var a1: Float = 0
        var a2: Float = 0
    }

    private struct Memory {
        var first: Float = 0
        var second: Float = 0
    }

    private static let maxChannels = 8
    /// Sınırlayıcının izin verdiği en yüksek düzey.
    private static let ceiling: Float = 0.97

    // Kilitle korunur: ayarlayan taraf yazar, ses tarafı fırsat bulunca alır.
    private let hasNews = OSAllocatedUnfairLock(initialState: false)
    private let nextFilters: UnsafeMutablePointer<Filter>
    private var nextCount = 0
    private var nextGain: Float = 1
    private var settings: EqualizerSettings
    private var sampleRate = 0.0

    // Yalnızca ses tarafı kullanır.
    private let filters: UnsafeMutablePointer<Filter>
    private let memories: UnsafeMutablePointer<Memory>
    private let channels: UnsafeMutablePointer<(samples: UnsafeMutablePointer<Float>, stride: Int)?>
    private var count = 0
    private var gain: Float = 1
    private var envelope: Float = 0
    private var release: Float = 0
    private var isFloat = false

    /// Şimdiye dek işlenen kare sayısı; testler sesin buradan geçtiğini bununla görür.
    private(set) var processedFrames = 0

    init(settings: EqualizerSettings) {
        self.settings = settings
        let bands = EqualizerSettings.bandCount
        nextFilters = .allocate(capacity: bands)
        nextFilters.initialize(repeating: Filter(), count: bands)
        filters = .allocate(capacity: bands)
        filters.initialize(repeating: Filter(), count: bands)
        memories = .allocate(capacity: bands * Self.maxChannels)
        memories.initialize(repeating: Memory(), count: bands * Self.maxChannels)
        channels = .allocate(capacity: Self.maxChannels)
        channels.initialize(repeating: nil, count: Self.maxChannels)
    }

    deinit {
        nextFilters.deallocate()
        filters.deallocate()
        memories.deallocate()
        channels.deallocate()
    }

    func update(_ settings: EqualizerSettings) {
        hasNews.withLockUnchecked { hasNews in
            self.settings = settings
            recalculate()
            hasNews = true
        }
    }

    /// Ses akışı başlamadan önce çağrılır.
    func prepare(_ format: AudioStreamBasicDescription) {
        isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32
        release = Float(exp(-1 / (0.15 * max(format.mSampleRate, 1))))
        envelope = 0
        memories.update(repeating: Memory(), count: EqualizerSettings.bandCount * Self.maxChannels)
        hasNews.withLockUnchecked { hasNews in
            sampleRate = format.mSampleRate
            recalculate()
            hasNews = true
        }
    }

    /// Kilit altındayken çağrılır.
    private func recalculate() {
        nextCount = 0
        nextGain = Float(pow(10, Double(settings.boost.rawValue) / 20))
        guard sampleRate > 0 else { return }
        // Düşük örnekleme hızlı kayıtlarda en tiz bantların karşılığı yoktur.
        for (frequency, gain) in zip(EqualizerSettings.frequencies, settings.gains) where gain != 0 && frequency < sampleRate * 0.45 {
            nextFilters[nextCount] = Self.peak(at: frequency, gain: gain, sampleRate: sampleRate)
            nextCount += 1
        }
    }

    /// Bir oktav genişliğinde tepe süzgeci (Robert Bristow-Johnson'ın formülleri).
    private static func peak(at frequency: Double, gain: Double, sampleRate: Double) -> Filter {
        let amplitude = pow(10, gain / 40)
        let angle = 2 * Double.pi * frequency / sampleRate
        let alpha = sin(angle) / (2 * 1.414)
        let scale = 1 + alpha / amplitude
        return Filter(
            b0: Float((1 + alpha * amplitude) / scale),
            b1: Float(-2 * cos(angle) / scale),
            b2: Float((1 - alpha * amplitude) / scale),
            a1: Float(-2 * cos(angle) / scale),
            a2: Float((1 - alpha / amplitude) / scale)
        )
    }

    // MARK: Ses tarafı

    func process(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) {
        guard isFloat, frames > 0 else { return }
        takeNews()
        let channelCount = collectChannels(buffers, frames: frames)
        for channel in 0..<channelCount {
            guard let (samples, stride) = channels[channel] else { continue }
            for band in 0..<count {
                let filter = filters[band]
                var memory = memories[channel * EqualizerSettings.bandCount + band]
                var position = 0
                for _ in 0..<frames {
                    let input = samples[position]
                    let output = filter.b0 * input + memory.first
                    memory.first = filter.b1 * input - filter.a1 * output + memory.second
                    memory.second = filter.b2 * input - filter.a2 * output
                    samples[position] = output
                    position += stride
                }
                // Sessizlikte sıfıra çok yaklaşan sayılar işlemciyi yavaşlatır.
                if abs(memory.first) < 1e-15 { memory.first = 0 }
                if abs(memory.second) < 1e-15 { memory.second = 0 }
                memories[channel * EqualizerSettings.bandCount + band] = memory
            }
        }
        limit(channelCount, frames: frames)
        processedFrames += frames
    }

    private func takeNews() {
        _ = hasNews.withLockIfAvailableUnchecked { hasNews in
            guard hasNews else { return }
            hasNews = false
            filters.update(from: nextFilters, count: EqualizerSettings.bandCount)
            // Bantların sırası değişmiş olabilir; eski kalıntı başka bir banda karışmasın.
            if count != nextCount {
                memories.update(repeating: Memory(), count: EqualizerSettings.bandCount * Self.maxChannels)
            }
            count = nextCount
            gain = nextGain
        }
    }

    private func collectChannels(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) -> Int {
        var found = 0
        for buffer in buffers {
            let stride = Int(buffer.mNumberChannels)
            guard stride > 0, let data = buffer.mData, Int(buffer.mDataByteSize) >= frames * stride * 4 else { continue }
            let samples = data.assumingMemoryBound(to: Float.self)
            for offset in 0..<stride where found < Self.maxChannels {
                channels[found] = (samples + offset, stride)
                found += 1
            }
        }
        return found
    }

    /// Yükseltilen ses taşarsa cızırdar; tepe noktalarında bütün kanallar birlikte kısılır.
    private func limit(_ channelCount: Int, frames: Int) {
        for frame in 0..<frames {
            var peak: Float = 0
            for channel in 0..<channelCount {
                guard let (samples, stride) = channels[channel] else { continue }
                peak = max(peak, abs(samples[frame * stride]))
            }
            envelope = max(peak * gain, envelope * release)
            let factor = envelope > Self.ceiling ? gain * Self.ceiling / envelope : gain
            for channel in 0..<channelCount {
                guard let (samples, stride) = channels[channel] else { continue }
                samples[frame * stride] *= factor
            }
        }
    }
}
