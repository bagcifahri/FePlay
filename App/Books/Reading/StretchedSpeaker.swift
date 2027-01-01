import AVFoundation

/// iOS'un ses motoru en az 0,5, en çok 4 kat hızla okur (`SpeechRate.natural`). Ötesi için cümlenin sesi önce
/// ürettirilir, sonra perdesi değişmeden hızlandırılıp ya da yavaşlatılıp çalınır.
///
/// Çalmak için `AVAudioEngine` kullanılmaz: ses sunucusu geç yanıt verince iOS uygulamayı kapatıyordu.
@MainActor
final class StretchedSpeaker: NSObject {
    var onEvent: ((SpeechEvent) -> Void)?
    /// Ses üretilemedi ya da çalınamadı; nedeniyle birlikte.
    var onFailure: ((String) -> Void)?

    private struct Piece {
        let speech: Speech
        let utterance: AVSpeechUtterance
        let factor: Float
        /// Sesi üretilirken dolar.
        var recording: Recording?
        /// Ses hazır olunca kurulur. Kaydın başında cümleden önceki sessizlik de vardır.
        var player: AVAudioPlayer?
        var isStarted = false
    }

    private var pieces: [Piece] = []
    private let synthesizer = AVSpeechSynthesizer()
    private var ticker: Task<Void, Never>?
    /// Son bildirilen sözcük.
    private var lastWord: (id: Int, location: Int)?
    /// Biten hazırlık adımları; `progress` için.
    private var steps = 0
    /// Çalması gereken sesin kaç denetimdir durduğu.
    private var idleTicks = 0
    /// Sesi gerçekten ilerleyen son cümle.
    private var heardID: Int?
    /// Çalan sesin son denetimdeki konumu.
    private var lastTime = 0.0

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// `utterance` ses motorunun en yakın hızıyla hazırlanmıştır; `factor` kat hızlandırılır. `AVAudioPlayer` 0,5 ile 2 kat
    /// arasında çalar.
    func speak(_ speech: Speech, _ utterance: AVSpeechUtterance, factor: Float) {
        // Kısık ses, boş kayıt sanılmasın; düzeyi çalar ayarlar.
        utterance.volume = 1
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

    /// Sırası geldiği hâlde sesi çıkmayan cümlenin nesi olduğu; sorun yoksa `nil`.
    var trouble: (voice: String?, reason: String)? {
        guard let piece = pieces.first, piece.speech.id != heardID else { return nil }
        guard let player = piece.player else {
            return (piece.speech.voice, "Ses hazırlanamadı (\(piece.recording?.summary ?? "başlamadı")).")
        }
        return (piece.speech.voice, "Hazırlanan ses çalınmadı (\(player.isPlaying ? "çalıyor" : "duruyor"), konum \(player.currentTime)).")
    }

    /// Ses hazırlandıkça ve çaldıkça değişir.
    var progress: Int { steps + (pieces.lazy.compactMap(\.recording).first?.count ?? 0) }

    // MARK: Üretme

    private func renderNext() {
        guard
            !pieces.contains(where: { $0.recording != nil }), let index = pieces.firstIndex(where: { $0.player == nil })
        else { return }
        let id = pieces[index].speech.id
        let recording = Recording()
        pieces[index].recording = recording
        synthesizer.write(pieces[index].utterance) { @Sendable [weak self] buffer in
            guard recording.add(buffer) else { return }
            DispatchQueue.main.async { self?.rendered(id, recording) }
        }
    }

    /// Bazı sesler kaydın bittiğini parçalarla bildirmez; o zaman ses motorunun "bitti" demesi beklenir.
    private func finishedRendering(_ utterance: AVSpeechUtterance) {
        guard let piece = pieces.first(where: { $0.utterance === utterance }), let recording = piece.recording else { return }
        let id = piece.speech.id
        Task {
            // Son parçalar bu bildirimden sonra gelebilir.
            try? await Task.sleep(for: .milliseconds(200))
            if recording.finish() { rendered(id, recording) }
        }
    }

    private func rendered(_ id: Int, _ recording: Recording) {
        guard let index = pieces.firstIndex(where: { $0.speech.id == id }) else { return }
        pieces[index].recording = nil
        steps += recording.count + 1
        let (speech, factor) = (pieces[index].speech, pieces[index].factor)
        guard let sound = recording.wave(afterSilence: speech.delay * Double(factor)) else {
            return fail("Ses boş geldi (\(recording.summary)).")
        }
        guard let player = try? AVAudioPlayer(data: sound) else { return fail("Ses açılamadı (\(recording.summary)).") }
        player.volume = speech.volume
        player.enableRate = true
        player.rate = factor
        player.delegate = self
        player.prepareToPlay()
        pieces[index].player = player
        begin()
        renderNext()
    }

    private func fail(_ reason: String) {
        stop()
        onFailure?(reason)
    }

    // MARK: Çalma

    /// Sırası gelen cümlenin sesi hazırsa çalar.
    private func begin() {
        // Bittiği daha bildirilmemiş bir ses baştan çalınmasın diye çalıp çalmadığına değil, başlatılıp başlatılmadığına bakılır.
        guard let first = pieces.first, let player = first.player, !first.isStarted else { return }
        pieces[0].isStarted = true
        idleTicks = 0
        let start = Date.now
        let isPlaying = player.play()
        // Ses düzeneğinin açılması saniyelerce sürebilir. Bu, takılma sayılmasın; sesin ilerlemesi buradan sonra beklenir.
        steps += 1
        let seconds = Date.now.timeIntervalSince(start)
        if seconds > 1 { NSLog("FePlay: hazırlanan ses %.1f saniyede açıldı", seconds) }
        guard isPlaying else { return fail("Ses çalmaya başlamadı.") }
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
        guard successfully else { return fail("Ses çalınırken bozuldu.") }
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
        guard let piece = pieces.first, piece.isStarted, let player = piece.player else { return }
        guard player.isPlaying else { return resume(piece, player) }
        idleTicks = 0
        guard player.currentTime > 0 else { return }
        if player.currentTime != lastTime {
            // Yavaş okumada uzun bir sözcük saniyelerce sürer; bu takılma sayılmasın.
            lastTime = player.currentTime
            steps += 1
        }
        let silence = piece.speech.delay * Double(piece.factor)
        let elapsed = player.currentTime - silence
        heardID = piece.speech.id
        guard elapsed >= 0 else { return }
        let text = piece.speech.text as NSString
        let place = min(text.length, Int(elapsed / max(0.01, player.duration - silence) * Double(text.length)))
        let space = text.rangeOfCharacter(from: .whitespaces, options: .backwards, range: NSRange(location: 0, length: place))
        let location = space.location == NSNotFound ? 0 : space.location + space.length
        // Kaydın konumu cümle biterken bir an başa döner; okuma geri gitmez.
        if let lastWord, lastWord.id == piece.speech.id, location <= lastWord.location { return }
        lastWord = (piece.speech.id, location)
        onEvent?(.word(id: piece.speech.id, location: location))
    }

    /// Sistem sesi haber vermeden durdurduysa bir saniye sonra sürdürür.
    private func resume(_ piece: Piece, _ player: AVAudioPlayer) {
        // Çalınıp başa dönmüş ses bitmiştir; bildirimi gelmek üzeredir.
        guard piece.speech.id != heardID || player.currentTime > 0 else { return }
        idleTicks += 1
        guard idleTicks >= 10 else { return }
        idleTicks = 0
        NSLog("FePlay: hazırlanan ses durmuş, sürdürülüyor")
        player.play()
    }
}

extension StretchedSpeaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        nonisolated(unsafe) let utterance = utterance
        DispatchQueue.main.async { self.finishedRendering(utterance) }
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
final class Recording: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Int16] = []
    private var rate = 22050.0
    private var converter: AVAudioConverter?
    private var isComplete = false
    private var parts = 0
    private var peak: UInt16 = 0

    var count: Int { lock.withLock { parts } }
    /// Sorun bildirirken yazılır.
    var summary: String {
        lock.withLock { "parça \(parts), uzunluk \(samples.count), ses \(peak), \(isComplete ? "bitti" : "bitmedi")" }
    }

    /// Cümle tamamlandıysa bir kez `true` döner. Sonu, sesine göre boş ya da tek örneklik bir parça bildirir.
    func add(_ buffer: AVAudioBuffer) -> Bool {
        lock.withLock {
            parts += 1
            guard !isComplete, let buffer = buffer as? AVAudioPCMBuffer else { return false }
            guard buffer.frameLength <= 1 else {
                // Ses motoru parçanın belleğini yeniden kullanabilir; içindeki hemen alınır.
                append(buffer)
                return false
            }
            guard !samples.isEmpty else { return false }
            isComplete = true
            return true
        }
    }

    /// Sonu bildirilmemişse kaydı burada bitirir ve `true` döner.
    func finish() -> Bool {
        lock.withLock {
            guard !isComplete else { return false }
            isComplete = true
            return true
        }
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        if converter == nil {
            rate = buffer.format.sampleRate
            converter = AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: true
            ).flatMap { AVAudioConverter(from: buffer.format, to: $0) }
        }
        guard
            let converter, converter.inputFormat == buffer.format,
            let part = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: buffer.frameLength),
            (try? converter.convert(to: part, from: buffer)) != nil, let input = part.int16ChannelData
        else { return }
        let new = UnsafeBufferPointer(start: input[0], count: Int(part.frameLength))
        peak = max(peak, new.lazy.map(\.magnitude).max() ?? 0)
        samples.append(contentsOf: new)
    }

    /// Bütün parçalar tek kayıtta, başında sessizlikle. Hiç ses yoksa ya da ses duyulmayacak kadar boşsa `nil`.
    func wave(afterSilence seconds: Double) -> Data? {
        lock.withLock {
            guard !samples.isEmpty, peak > 30 else { return nil }
            return Wave.data([Int16](repeating: 0, count: Int(seconds * rate)) + samples, rate: Int(rate))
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
