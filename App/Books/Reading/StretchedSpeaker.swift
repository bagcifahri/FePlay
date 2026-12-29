import AVFoundation

/// iOS'un ses motoru en çok 4 kat hızla okur (`SpeechRate.fastest`). Daha hızlısı için cümlenin sesi önce ürettirilir,
/// sonra perdesi değişmeden hızlandırılıp çalınır.
@MainActor
final class StretchedSpeaker {
    var onEvent: ((SpeechEvent) -> Void)?
    /// Ses üretilemedi ya da çalınamadı.
    var onFailure: (() -> Void)?

    private struct Piece {
        let speech: Speech
        let utterance: AVSpeechUtterance
        var isRendering = false
        /// Baştaki sessizlikle birlikte ne kadar süreceği; ses hazır olunca bilinir.
        var seconds: Double?
    }

    private var pieces: [Piece] = []
    private let synthesizer = AVSpeechSynthesizer()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let stretch = AVAudioUnitTimePitch()
    private var format: AVAudioFormat?
    /// Baştaki cümlenin çalmaya başladığı an.
    private var startedAt = Date.now
    private var ticker: Task<Void, Never>?
    private var lastWord: SpeechEvent?

    init() {
        engine.attach(player)
        engine.attach(stretch)
        // Kulaklık takılınca iOS ses düzeneğini durdurur; okuma yeniden başlatılmalı.
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self, !self.pieces.isEmpty, !self.engine.isRunning { self.onEvent?(.stalled) }
            }
        }
    }

    /// `utterance` en yüksek hızda hazırlanmıştır; üzerine `factor` kat hızlandırılır.
    func speak(_ speech: Speech, _ utterance: AVSpeechUtterance, factor: Float) {
        stretch.rate = factor
        pieces.append(Piece(speech: speech, utterance: utterance))
        renderNext()
    }

    func stop() {
        guard !pieces.isEmpty else { return }
        pieces = []
        ticker?.cancel()
        ticker = nil
        lastWord = nil
        synthesizer.stopSpeaking(at: .immediate)
        player.stop()
    }

    /// Sesi hâlâ üretilemeyen, sırası gelmiş cümle.
    var unrendered: Speech? { pieces.first.flatMap { $0.seconds == nil ? $0.speech : nil } }

    /// Okuma bitti; ses düzeneği boşuna çalışmasın.
    func rest() { if engine.isRunning { engine.pause() } }

    // MARK: Üretme

    private func renderNext() {
        guard
            !pieces.contains(where: \.isRendering), let index = pieces.firstIndex(where: { $0.seconds == nil })
        else { return }
        pieces[index].isRendering = true
        let id = pieces[index].speech.id
        let recording = Recording()
        synthesizer.write(pieces[index].utterance) { @Sendable [weak self] buffer in
            guard recording.add(buffer) else { return }
            DispatchQueue.main.async { self?.rendered(id, recording) }
        }
    }

    private func rendered(_ id: Int, _ recording: Recording) {
        guard let index = pieces.firstIndex(where: { $0.speech.id == id }) else { return }
        pieces[index].isRendering = false
        let factor = Double(stretch.rate)
        guard let buffer = recording.joined(afterSilence: pieces[index].speech.delay * factor), start(buffer.format) else {
            stop()
            onFailure?()
            return
        }
        pieces[index].seconds = Double(buffer.frameLength) / buffer.format.sampleRate / factor
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { @Sendable [weak self] _ in
            DispatchQueue.main.async { self?.played(id) }
        }
        if !player.isPlaying { player.play() }
        if index == 0 { begin() }
        renderNext()
    }

    private func start(_ format: AVAudioFormat) -> Bool {
        if format != self.format {
            player.stop()
            engine.stop()
            engine.connect(player, to: stretch, format: format)
            engine.connect(stretch, to: engine.mainMixerNode, format: format)
            self.format = format
        }
        guard !engine.isRunning else { return true }
        do {
            try engine.start()
        } catch {
            NSLog("FePlay: hızlı okuma başlatılamadı: %@", String(describing: error))
        }
        return engine.isRunning
    }

    // MARK: Çalma

    private func begin() {
        startedAt = .now
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func played(_ id: Int) {
        guard let index = pieces.firstIndex(where: { $0.speech.id == id }) else { return }
        pieces.removeSubrange(...index)
        startedAt = .now
        if pieces.isEmpty {
            ticker?.cancel()
            ticker = nil
        }
        onEvent?(.finished(id: id))
    }

    /// Hangi sözcükte olunduğu, sesin ne kadarının çalındığından hesaplanır.
    private func tick() {
        guard let piece = pieces.first, let seconds = piece.seconds else { return }
        let elapsed = Date.now.timeIntervalSince(startedAt) - piece.speech.delay
        guard elapsed >= 0 else { return }
        let text = piece.speech.text as NSString
        let place = min(text.length, Int(elapsed / max(0.01, seconds - piece.speech.delay) * Double(text.length)))
        let space = text.rangeOfCharacter(from: .whitespaces, options: .backwards, range: NSRange(location: 0, length: place))
        let word = SpeechEvent.word(id: piece.speech.id, location: space.location == NSNotFound ? 0 : space.location + space.length)
        guard word != lastWord else { return }
        lastWord = word
        onEvent?(word)
    }
}

/// Ses motorunun parça parça verdiği ses. Parçalar başka bir iş parçacığında gelebilir.
private final class Recording: @unchecked Sendable {
    private let lock = NSLock()
    private var buffers: [AVAudioPCMBuffer] = []
    private var isComplete = false

    /// Cümle tamamlandıysa bir kez `true` döner. Sonu, boş bir parça bildirir.
    func add(_ buffer: AVAudioBuffer) -> Bool {
        lock.withLock {
            guard !isComplete, let buffer = buffer as? AVAudioPCMBuffer else { return false }
            guard buffer.frameLength == 0 else {
                buffers.append(buffer)
                return false
            }
            isComplete = true
            return true
        }
    }

    /// Bütün parçalar tek seste, başında sessizlikle. Hiç ses yoksa `nil`.
    func joined(afterSilence seconds: Double) -> AVAudioPCMBuffer? {
        lock.withLock {
            guard
                let source = buffers.first?.format,
                let format = AVAudioFormat(standardFormatWithSampleRate: source.sampleRate, channels: source.channelCount),
                let converter = AVAudioConverter(from: source, to: format)
            else { return nil }
            let silence = AVAudioFrameCount(seconds * format.sampleRate)
            let length = buffers.reduce(silence) { $0 + $1.frameLength }
            guard
                let result = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length), let output = result.floatChannelData
            else { return nil }
            let channels = Int(format.channelCount)
            for channel in 0..<channels { output[channel].update(repeating: 0, count: Int(silence)) }
            var place = Int(silence)
            for buffer in buffers where buffer.format == source {
                guard
                    let part = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
                    (try? converter.convert(to: part, from: buffer)) != nil, let input = part.floatChannelData
                else { return nil }
                for channel in 0..<channels { (output[channel] + place).update(from: input[channel], count: Int(part.frameLength)) }
                place += Int(part.frameLength)
            }
            result.frameLength = AVAudioFrameCount(place)
            return place > Int(silence) ? result : nil
        }
    }
}
