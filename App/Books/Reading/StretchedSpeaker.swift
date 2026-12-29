import AVFoundation

/// iOS'un ses motoru en çok 4 kat hızla okur (`SpeechRate.fastest`). Daha hızlısı için cümlenin sesi önce ürettirilir,
/// sonra perdesi değişmeden hızlandırılıp çalınır.
///
/// Çalmak için `AVAudioEngine` kullanılmaz: ses sunucusu geç yanıt verince iOS uygulamayı kapatıyordu.
@MainActor
final class StretchedSpeaker: NSObject {
    var onEvent: ((SpeechEvent) -> Void)?
    /// Ses üretilemedi ya da çalınamadı.
    var onFailure: (() -> Void)?

    private struct Piece {
        let speech: Speech
        let utterance: AVSpeechUtterance
        let factor: Float
        var isRendering = false
        /// Ses hazır olunca kurulur. Kaydın başında cümleden önceki sessizlik de vardır.
        var player: AVAudioPlayer?
        var isStarted = false
    }

    private var pieces: [Piece] = []
    private let synthesizer = AVSpeechSynthesizer()
    private var ticker: Task<Void, Never>?
    private var lastWord: SpeechEvent?

    /// `utterance` en yüksek hızda hazırlanmıştır; üzerine `factor` kat hızlandırılır. `AVAudioPlayer` en çok 2 kata çıkar.
    func speak(_ speech: Speech, _ utterance: AVSpeechUtterance, factor: Float) {
        pieces.append(Piece(speech: speech, utterance: utterance, factor: factor))
        renderNext()
    }

    func stop() {
        guard !pieces.isEmpty else { return }
        let players = pieces.compactMap(\.player)
        pieces = []
        ticker?.cancel()
        ticker = nil
        lastWord = nil
        synthesizer.stopSpeaking(at: .immediate)
        for player in players { player.stop() }
    }

    /// Sesi hâlâ üretilemeyen, sırası gelmiş cümle.
    var unrendered: Speech? { pieces.first.flatMap { $0.player == nil ? $0.speech : nil } }

    // MARK: Üretme

    private func renderNext() {
        guard
            !pieces.contains(where: \.isRendering), let index = pieces.firstIndex(where: { $0.player == nil })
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
        let factor = pieces[index].factor
        guard
            let sound = recording.wave(afterSilence: pieces[index].speech.delay * Double(factor)),
            let player = try? AVAudioPlayer(data: sound)
        else { return fail() }
        player.enableRate = true
        player.rate = factor
        player.delegate = self
        player.prepareToPlay()
        pieces[index].player = player
        begin()
        renderNext()
    }

    private func fail() {
        NSLog("FePlay: hızlı okuma başlatılamadı")
        stop()
        onFailure?()
    }

    // MARK: Çalma

    /// Sırası gelen cümlenin sesi hazırsa çalar.
    private func begin() {
        // Bittiği daha bildirilmemiş bir ses baştan çalınmasın diye çalıp çalmadığına değil, başlatılıp başlatılmadığına bakılır.
        guard let first = pieces.first, let player = first.player, !first.isStarted else { return }
        pieces[0].isStarted = true
        guard player.play() else { return fail() }
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func played(_ player: AVAudioPlayer, successfully: Bool) {
        // Durdurulan okumadan geç gelen bildirim kimseyi ilgilendirmez.
        guard let first = pieces.first, first.player === player else { return }
        guard successfully else { return fail() }
        pieces.removeFirst()
        if pieces.isEmpty {
            ticker?.cancel()
            ticker = nil
        }
        onEvent?(.finished(id: first.speech.id))
        begin()
    }

    /// Hangi sözcükte olunduğu, kaydın ne kadarının çalındığından hesaplanır.
    private func tick() {
        // Ses ilerlemiyorsa sözcük de bildirilmez; `BookEngine` takıldığını böyle anlar.
        guard let piece = pieces.first, let player = piece.player, player.isPlaying, player.currentTime > 0 else { return }
        let silence = piece.speech.delay * Double(piece.factor)
        let elapsed = player.currentTime - silence
        guard elapsed >= 0 else { return }
        let text = piece.speech.text as NSString
        let place = min(text.length, Int(elapsed / max(0.01, player.duration - silence) * Double(text.length)))
        let space = text.rangeOfCharacter(from: .whitespaces, options: .backwards, range: NSRange(location: 0, length: place))
        let word = SpeechEvent.word(id: piece.speech.id, location: space.location == NSNotFound ? 0 : space.location + space.length)
        guard word != lastWord else { return }
        lastWord = word
        onEvent?(word)
    }
}

extension StretchedSpeaker: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        nonisolated(unsafe) let player = player
        DispatchQueue.main.async { self.played(player, successfully: flag) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        nonisolated(unsafe) let player = player
        DispatchQueue.main.async { self.played(player, successfully: false) }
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

    /// Bütün parçalar tek kayıtta, başında sessizlikle. Hiç ses yoksa `nil`.
    func wave(afterSilence seconds: Double) -> Data? {
        lock.withLock {
            guard
                let source = buffers.first?.format,
                let format = AVAudioFormat(
                    commonFormat: .pcmFormatInt16, sampleRate: source.sampleRate, channels: 1, interleaved: true
                ),
                let converter = AVAudioConverter(from: source, to: format)
            else { return nil }
            let silence = Int(seconds * format.sampleRate)
            var samples = [Int16](repeating: 0, count: silence)
            for buffer in buffers where buffer.format == source {
                guard
                    let part = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
                    (try? converter.convert(to: part, from: buffer)) != nil, let input = part.int16ChannelData
                else { return nil }
                samples.append(contentsOf: UnsafeBufferPointer(start: input[0], count: Int(part.frameLength)))
            }
            return samples.count > silence ? Wave.data(samples, rate: Int(format.sampleRate)) : nil
        }
    }
}

/// Tek kanallı, sıkıştırılmamış ses dosyası (WAV).
enum Wave {
    static func data(_ samples: [Int16], rate: Int) -> Data {
        let size = samples.count * 2
        var data = Data(capacity: 44 + size)
        func add(_ text: String) { data.append(contentsOf: text.utf8) }
        func add<Number: FixedWidthInteger>(_ value: Number) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        add("RIFF"); add(UInt32(36 + size)); add("WAVEfmt "); add(UInt32(16)); add(UInt16(1)); add(UInt16(1))
        add(UInt32(rate)); add(UInt32(rate * 2)); add(UInt16(2)); add(UInt16(16)); add("data"); add(UInt32(size))
        // Bütün Apple aygıtlarında bellekteki sıra, dosyadakiyle aynıdır.
        samples.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
