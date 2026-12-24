import AVFoundation
import MediaToolbox

/// AVPlayer'ın sesini çalınmadan önce `EqualizerProcessor`dan geçirir.
enum AudioTap {
    /// Dosyadaki her ses parçası ayrı işlenir; aynı anda yalnızca biri duyulur.
    static func mix(for tracks: [AVAssetTrack], settings: EqualizerSettings) -> (mix: AVAudioMix, processors: [EqualizerProcessor])? {
        var parameters: [AVAudioMixInputParameters] = []
        var processors: [EqualizerProcessor] = []
        for track in tracks {
            let processor = EqualizerProcessor(settings: settings)
            guard let tap = make(processor) else { continue }
            let input = AVMutableAudioMixInputParameters(track: track)
            input.audioTapProcessor = tap
            parameters.append(input)
            processors.append(processor)
        }
        guard !parameters.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = parameters
        return (mix, processors)
    }

    private static func make(_ processor: EqualizerProcessor) -> MTAudioProcessingTap? {
        let info = Unmanaged.passRetained(processor)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: info.toOpaque(),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: { tap in
                Unmanaged<EqualizerProcessor>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in AudioTap.processor(of: tap).prepare(format.pointee) },
            unprepare: { _ in },
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut)
                guard status == noErr else {
                    framesOut.pointee = 0
                    return
                }
                AudioTap.processor(of: tap).process(UnsafeMutableAudioBufferListPointer(buffers), frames: Int(framesOut.pointee))
            }
        )
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap
        )
        guard status == noErr, let tap else {
            NSLog("FePlay: ekolayzer bağlanamadı: %d", Int(status))
            info.release()
            return nil
        }
        return tap
    }

    private static func processor(of tap: MTAudioProcessingTap) -> EqualizerProcessor {
        Unmanaged<EqualizerProcessor>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    }
}
