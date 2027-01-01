import AVFoundation

/// iOS'un ses motoru: telefondaki bütün sesler, indirilenler ve başka uygulamaların ekledikleri.
@MainActor
final class SystemSpeaker: NSObject, Speaking {
    var onEvent: ((SpeechEvent) -> Void)?
    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            Self.isReading = isActive
            if isActive {
                // Geçici bir sorun olabilir; iki kez yaşanana dek her oynatmada yeniden denenir.
                unstretchable = Set(failures.filter { $0.value >= 2 }.keys)
                silence?.play()
            } else {
                silence?.pause()
            }
        }
    }

    /// Şu an bir kitap okunuyor mu?
    private(set) static var isReading = false

    private var synthesizer = AVSpeechSynthesizer()
    private var queue: [(utterance: AVSpeechUtterance, id: Int)] = []
    private var stretched: StretchedSpeaker?
    /// Kaydedilip hızlandırılamayan ve yavaşlatılamayan sesler; bunlar yalnızca ses motorunun kendi hızlarıyla okur.
    private var unstretchable: Set<String?> = []
    private var failures: [String?: Int] = [:]
    /// Hızlandırılacak sesi bir kez gecikenler; ilk yükleme uzun sürmüş olabilir, bir kez daha denenir.
    private var slowToStretch: Set<String?> = []
    private(set) var isLimited = false
    var progress: Int { stretched?.progress ?? 0 }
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
            speaker.replaceSynthesizer()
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
        let factor = speech.rate / SpeechRate.natural(speech.rate)
        isLimited = factor != 1 && unstretchable.contains(speech.voice)
        if factor != 1, !isLimited {
            stretchedSpeaker(for: speech.voice).speak(speech, utterance, factor: factor)
            return
        }
        utterance.preUtteranceDelay = speech.delay
        queue.append((utterance, speech.id))
        synthesizer.speak(utterance)
    }

    func stop() {
        stretched?.stop()
        guard !queue.isEmpty else { return }
        // Önce sıra boşalır: durdurulan cümle için de "bitti" bildirimi gelir, o artık kimseyi ilgilendirmez.
        queue = []
        synthesizer.stopSpeaking(at: .immediate)
    }

    func reset() {
        // Hızlandırılacak ses ikinci kez gelmediyse sessizlikte beklenmez, ses motoru doğrudan okur.
        if let trouble = stretched?.trouble, !slowToStretch.insert(trouble.voice).inserted {
            limit(trouble.voice, trouble.reason)
        }
        stop()
        synthesizer.stopSpeaking(at: .immediate)
        replaceSynthesizer()
        // Başka bir uygulama ses oturumunu haber vermeden kapatmış olabilir. Açmak uzun sürebildiği için arka planda yapılır.
        DispatchQueue.global(qos: .userInitiated).async {
            do { try AVAudioSession.sharedInstance().setActive(true) } catch {
                NSLog("FePlay: ses oturumu yeniden açılamadı: %@", String(describing: error))
            }
        }
        if isActive { silence?.play() }
    }

    private func replaceSynthesizer() {
        synthesizer.delegate = nil
        synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        stretched = nil
        lastVoice = nil
    }

    private func stretchedSpeaker(for voice: String?) -> StretchedSpeaker {
        let speaker = stretched ?? StretchedSpeaker()
        stretched = speaker
        speaker.onEvent = { [weak self] in self?.onEvent?($0) }
        speaker.onFailure = { [weak self] reason in
            self?.limit(voice, reason)
            self?.onEvent?(.stalled)
        }
        return speaker
    }

    private func limit(_ voice: String?, _ reason: String) {
        NSLog("FePlay: sesin hızı değiştirilemedi: %@", reason)
        unstretchable.insert(voice)
        failures[voice, default: 0] += 1
        onEvent?(.limited(reason: reason))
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

    /// Bir saniyelik sessizlik.
    private static let silentRecording = Wave.data([Int16](repeating: 0, count: 8000), rate: 8000)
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
