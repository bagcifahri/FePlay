import AVFoundation

/// iOS'un ses motoru: telefondaki bütün sesler, indirilenler ve başka uygulamaların ekledikleri.
@MainActor
final class SystemSpeaker: NSObject, Speaking {
    var onEvent: ((SpeechEvent) -> Void)?
    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            Self.isReading = isActive
            if isActive { silence?.play() } else { silence?.pause() }
        }
    }

    /// Şu an bir kitap okunuyor mu?
    private(set) static var isReading = false

    private var synthesizer = AVSpeechSynthesizer()
    private var queue: [(utterance: AVSpeechUtterance, id: Int)] = []
    private var lastVoice: (key: [String?], voice: AVSpeechSynthesisVoice?)?
    /// Sessiz bir kayıt okuma boyunca döner. Yalnızca konuşma sesi varken iOS, cümle arasındaki beklemede uygulamayı
    /// uyutabiliyor ve kilit ekranında denetim düğmelerini göstermeyebiliyor.
    private lazy var silence: AVAudioPlayer? = {
        let player = try? AVAudioPlayer(data: Self.silentRecording)
        player?.numberOfLoops = -1
        return player
    }()

    override init() {
        super.init()
        synthesizer.delegate = self
        let center = NotificationCenter.default
        func listen(_ name: Notification.Name, _ action: @escaping @MainActor (SystemSpeaker, Notification) -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                MainActor.assumeIsolated { if let self { action(self, notification) } }
            }
        }
        listen(AVAudioSession.interruptionNotification) { speaker, notification in
            let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if type == AVAudioSession.InterruptionType.began.rawValue { speaker.onEvent?(.interrupted) }
        }
        listen(AVAudioSession.mediaServicesWereResetNotification) { speaker, _ in
            speaker.onEvent?(.interrupted)
            speaker.synthesizer = AVSpeechSynthesizer()
            speaker.synthesizer.delegate = speaker
            speaker.silence = (try? AVAudioPlayer(data: Self.silentRecording)).map {
                $0.numberOfLoops = -1
                return $0
            }
        }
        listen(AVSpeechSynthesizer.availableVoicesDidChangeNotification) { speaker, _ in speaker.lastVoice = nil }
    }

    func speak(_ speech: Speech) {
        let utterance = AVSpeechUtterance(string: speech.text)
        utterance.voice = voice(speech.voice, language: speech.language)
        utterance.rate = SpeechRate.system(speech.rate)
        utterance.volume = speech.volume
        utterance.preUtteranceDelay = speech.delay
        queue.append((utterance, speech.id))
        synthesizer.speak(utterance)
    }

    func stop() {
        guard !queue.isEmpty else { return }
        // Önce sıra boşalır: durdurulan cümle için de "bitti" bildirimi gelir, o artık kimseyi ilgilendirmez.
        queue = []
        synthesizer.stopSpeaking(at: .immediate)
    }

    /// Sesleri aramak yavaştır; her cümlede yeniden yapılmaz.
    private func voice(_ identifier: String?, language: String?) -> AVSpeechSynthesisVoice? {
        if let lastVoice, lastVoice.key == [identifier, language] { return lastVoice.voice }
        // Seçilen ses telefondan silinmiş olabilir.
        let voice = identifier.flatMap(AVSpeechSynthesisVoice.init(identifier:)) ?? Voices.best(for: language)
        lastVoice = ([identifier, language], voice)
        return voice
    }

    private func id(of utterance: AVSpeechUtterance) -> Int? { queue.first { $0.utterance === utterance }?.id }

    private func finished(_ utterance: AVSpeechUtterance) {
        guard let index = queue.firstIndex(where: { $0.utterance === utterance }) else { return }
        let id = queue[index].id
        queue.removeSubrange(...index)
        onEvent?(.finished(id: id))
    }

    /// Bir saniyelik sessiz WAV.
    private static let silentRecording: Data = {
        let rate = 8000
        var data = Data()
        func add(_ text: String) { data.append(contentsOf: text.utf8) }
        func add<Number: FixedWidthInteger>(_ value: Number) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        add("RIFF"); add(UInt32(36 + rate * 2)); add("WAVEfmt "); add(UInt32(16)); add(UInt16(1)); add(UInt16(1))
        add(UInt32(rate)); add(UInt32(rate * 2)); add(UInt16(2)); add(UInt16(16)); add("data"); add(UInt32(rate * 2))
        data.append(Data(count: rate * 2))
        return data
    }()
}

extension SystemSpeaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance
    ) {
        nonisolated(unsafe) let utterance = utterance
        DispatchQueue.main.async {
            if let id = self.id(of: utterance) { self.onEvent?(.word(id: id, location: range.location)) }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        nonisolated(unsafe) let utterance = utterance
        DispatchQueue.main.async { self.finished(utterance) }
    }

    /// Kendi durdurduklarımız sırada kalmaz; buraya yalnızca sistemin iptal ettiği düşer.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        nonisolated(unsafe) let utterance = utterance
        DispatchQueue.main.async { if self.id(of: utterance) != nil { self.onEvent?(.interrupted) } }
    }
}
