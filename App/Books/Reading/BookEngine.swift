import AVFoundation
import UIKit

/// Kitabı telefonun ses motoruna cümle cümle okutur. Oynatıcı için bir ses dosyasından farkı yoktur:
/// süre ve konum, yazının uzunluğundan hesaplanır.
@MainActor
final class BookEngine: PlaybackEngine {
    var onEvent: ((PlaybackEvent) -> Void)?
    var videoPlayer: AVPlayer? { nil }
    var videoView: UIView? { nil }

    /// Ses motoru okurken ayar değiştiremez; kalınan sözcükten yeniden başlatılır.
    var rate: Float = 1 { didSet { if rate != oldValue { restart() } } }
    var speech = SpeechSettings() {
        didSet {
            guard speech != oldValue else { return }
            if speech.voice != oldValue.voice { reportsWords = true }
            restart()
        }
    }
    /// Bir sonraki cümlede etkili olur.
    var volume: Float = 1
    var boundary: Double?
    var playsVideoInBackground = true
    var readsPageImages = false
    /// Ses motorunun sesi ekolayzerden geçirilemiyor.
    var equalizer = EqualizerSettings()

    /// Ses motoruna verilmiş bir cümle.
    private struct Piece {
        let id: Int
        let sentence: Int
        /// Cümlenin kaçıncı harfinden başlandığı.
        let base: Int
        let length: Int
        let delay: Double
    }

    /// Cümle biter bitmez sonraki hazır olsun diye önden verilen cümle sayısı.
    private var lookahead: Int { rate > SpeechRate.fastest ? 4 : 2 }

    private let speaker: Speaking
    private var book: Book?
    private var loadTask: Task<Void, Never>?
    /// Taranmış sayfalar okunurken telefon kilitlenirse iOS işi durdurur; ekran o sırada açık tutulur.
    private var isScanning = false {
        didSet {
            guard isScanning != oldValue else { return }
            UIApplication.shared.isIdleTimerDisabled = isScanning
            scanTime?.end()
            scanTime = isScanning ? BackgroundTime() : nil
        }
    }
    private var scanTime: BackgroundTime?
    /// Okunan sözcüğün kitaptaki yeri.
    private var position = 0
    private var reported = 0
    private var isPlaying = false
    private var queue: [Piece] = []
    private var lastID = 0
    /// Arka arkaya sarınca her adımda yeniden konuşmaya başlamasın diye kısa bir bekleme.
    private var restartTask: Task<Void, Never>?
    /// Ses çıkmadan "bitti" denen cümleler; ses bozuksa kitap saniyeler içinde sonuna koşardı.
    private var skipped = (count: 0, position: 0)
    private var pieceStartedAt = Date.now
    private var hasHeardWord = false
    /// Süren cümle, öncekinin hemen ardından başladı; süresi okuma hızını ölçmeye uygundur.
    private var isTimed = false

    /// iOS'un ses motoru bazen hiç hata vermeden susuyor. Bu kadar saniye ses gelmezse yeniden başlatılır.
    private let patience: Double
    private var watchdog: Task<Void, Never>?
    private var lastSign = Date.now
    private var lastProgress = 0
    /// Ses gelene kadar üst üste kaç kez yeniden başlatıldığı.
    private var stalls = 0
    /// Bazı sesler hangi sözcükte olduklarını bildirmez; onlarda cümlenin bitmesi beklenir.
    private var reportsWords = true

    init(speaker: Speaking? = nil, patience: Double = 4) {
        self.speaker = speaker ?? SystemSpeaker()
        self.patience = patience
        self.speaker.onEvent = { [weak self] in self?.handle($0) }
    }

    func load(_ url: URL, startAt position: Double) {
        unload()
        loadTask = Task { [weak self, readsPageImages] in
            do {
                let book = try await BookReader.read(url, prefersImages: readsPageImages) { done, count in
                    // Dosya değiştiyse geç gelen bildirim yenisini ilgilendirmez.
                    guard !Task.isCancelled, let self else { return }
                    self.isScanning = true
                    self.onEvent?(.scanning(done: done, count: count))
                }
                let cover = book.cover.flatMap(UIImage.init(data:))
                guard !Task.isCancelled, let self else { return }
                self.isScanning = false
                self.book = book
                self.position = book.wordStart(at: book.offset(at: position))
                self.reported = self.position
                var details = MediaDetails(duration: book.duration, isDurationExact: true)
                details.artist = book.author
                details.artwork = cover
                details.book = book
                self.onEvent?(.ready(details))
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.isScanning = false
                NSLog("FePlay: belge okunamadı: %@", String(describing: error))
                self.onEvent?(.rejected(BookError.message(for: error)))
            }
        }
    }

    func play() {
        guard book != nil, !isPlaying else { return }
        isPlaying = true
        skipped.count = 0
        stalls = 0
        speaker.isActive = true
        onEvent?(.playing(true))
        fill()
        watch()
    }

    func pause() {
        guard isPlaying else { return }
        silence()
        report()
        onEvent?(.playing(false))
    }

    func seek(to position: Double) {
        guard let book else { return }
        self.position = book.wordStart(at: book.offset(at: position))
        reported = self.position
        skipped.count = 0
        restart()
    }

    func unload() {
        loadTask?.cancel()
        loadTask = nil
        isScanning = false
        silence()
        book = nil
        position = 0
        reported = 0
    }

    // MARK: Okuma

    private func silence() {
        isPlaying = false
        restartTask?.cancel()
        restartTask = nil
        watchdog?.cancel()
        watchdog = nil
        queue = []
        speaker.stop()
        speaker.isActive = false
    }

    private func restart() {
        guard isPlaying else { return }
        queue = []
        speaker.stop()
        restartTask?.cancel()
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self else { return }
            self.restartTask = nil
            self.fill()
        }
    }

    /// Ses motorunun sırasını doldurur; okunacak bir şey kalmadıysa kitap bitmiştir.
    private func fill() {
        guard isPlaying, restartTask == nil, let book else { return }
        lastSign = .now
        while queue.count < lookahead {
            var index: Int
            var base = 0
            if let last = queue.last {
                index = last.sentence + 1
            } else {
                index = book.sentenceIndex(at: position)
                base = position - book.sentences[index].start
                if base >= book.sentences[index].length { (index, base) = (index + 1, 0) }
                pieceStartedAt = .now
                hasHeardWord = false
                isTimed = false
            }
            guard index < book.sentences.count else { break }
            let sentence = book.sentences[index]
            let text = base == 0 ? sentence.text : (sentence.text as NSString).substring(from: base)
            lastID += 1
            // Başlarken beklenmez, yalnızca cümlelerin arasında.
            let delay = queue.isEmpty ? 0 : speech.pause
            queue.append(Piece(id: lastID, sentence: index, base: base, length: sentence.length - base, delay: delay))
            speaker.speak(Speech(
                id: lastID, text: text, voice: speech.voice, language: book.language, rate: rate, volume: volume, delay: delay
            ))
        }
        if queue.isEmpty { finish() }
    }

    private func finish() {
        silence()
        position = book?.length ?? 0
        report()
        onEvent?(.playing(false))
        onEvent?(.finished)
    }

    private func handle(_ event: SpeechEvent) {
        switch event {
        case .interrupted: pause()
        case .stalled: if isPlaying { recover() }
        case let .limited(reason):
            let limit = rate < 1 ? "0,5 kattan yavaş okuyamadı, okuma 0,5" : "4 kattan hızlı okuyamadı, okuma 4"
            onEvent?(.notice("Bu ses \(limit) katla sürüyor. Nedeni: \(reason)"))
        case let .word(id, location):
            guard let book, let index = queue.firstIndex(where: { $0.id == id }) else { return }
            queue.removeFirst(index)
            hasHeardWord = true
            lastSign = .now
            stalls = 0
            advance(to: book.sentences[queue[0].sentence].start + queue[0].base + location)
        case let .finished(id):
            guard let book, let index = queue.firstIndex(where: { $0.id == id }) else { return }
            let piece = queue[index]
            queue.removeFirst(index + 1)
            guard !isStuck(piece) else { return }
            let next = piece.sentence + 1
            guard advance(to: next < book.sentences.count ? book.sentences[next].start : book.length, reports: true) else { return }
            fill()
        }
    }

    /// Tekrarın bitişi geçildiyse bildirilir. Oynatıcı bunun üzerine başka yere gittiyse `false` döner.
    @discardableResult
    private func advance(to new: Int, reports: Bool = false) -> Bool {
        guard let book else { return false }
        let old = position
        position = new
        // Saniyede birkaç sözcük okunur; her birinde ekranı yenilemeye gerek yok.
        if reports || abs(position - reported) >= Int(Book.charactersPerSecond / 2) { report() }
        if let boundary, old < book.offset(at: boundary), new >= book.offset(at: boundary) {
            onEvent?(.boundary)
            return isPlaying && restartTask == nil
        }
        return true
    }

    private func report() {
        guard let book else { return }
        reported = position
        onEvent?(.time(book.time(at: position)))
    }

    // MARK: Takılan ses motoru

    private func watch() {
        guard isPlaying else { return }
        watchdog = Task { [weak self, patience] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(patience / 4))
                guard !Task.isCancelled, let self else { return }
                let progress = self.speaker.progress
                if progress != self.lastProgress { (self.lastProgress, self.lastSign) = (progress, .now) }
                if self.isStalled { self.recover() }
            }
        }
    }

    private var isStalled: Bool {
        guard restartTask == nil else { return false }
        let piece = queue.first
        // Sesin ilk yüklenmesi uzun sürebilir; her denemede daha çok beklenir.
        var limit = patience * Double(stalls + 1) + (piece?.delay ?? 0)
        // Sözcük bildirmeyen bir sesin cümlesi yarıda kesilmesin: en yavaş sesin süresi kadar daha beklenir.
        if !reportsWords || stalls >= 2 { limit += Double(piece?.length ?? 0) / Double(4 * min(rate, SpeechRate.fastest)) }
        return Date.now.timeIntervalSince(lastSign) > limit
    }

    /// Kalınan sözcükten yeni bir ses motoruyla sürer. Birkaç denemede de ses gelmezse durur ve söyler.
    private func recover() {
        stalls += 1
        NSLog("FePlay: ses motoru yanıt vermedi, %d. deneme", stalls)
        guard stalls < 3 else {
            pause()
            speaker.reset()
            onEvent?(.problem("Ses motoru yanıt vermiyor. Yeniden oynatmayı dene. Olmazsa Ayarlar'da Okuma sesi bölümünden başka bir ses seç."))
            return
        }
        speaker.reset()
        restart()
    }

    /// En hızlı ses bile bir harfi 5 milisaniyede okuyamaz; bundan çabuk "biten" cümle okunmamıştır.
    private func isStuck(_ piece: Piece) -> Bool {
        let elapsed = Date.now.timeIntervalSince(pieceStartedAt) - piece.delay
        let isSkipped = !hasHeardWord && elapsed < Double(piece.length) * 0.005
        if !isSkipped {
            stalls = 0
            if !hasHeardWord { reportsWords = false }
            if isTimed {
                let real = speaker.isLimited ? SpeechRate.natural(rate) : rate
                onEvent?(.read(characters: piece.length, seconds: elapsed * Double(real)))
            }
        }
        pieceStartedAt = .now
        hasHeardWord = false
        isTimed = true
        guard isSkipped else {
            skipped.count = 0
            return false
        }
        if skipped.count == 0 { skipped.position = position }
        skipped.count += 1
        guard skipped.count >= 5 else { return false }
        position = skipped.position
        pause()
        onEvent?(.problem("Seçili ses bu yazıyı okuyamadı. Ayarlar'da Okuma sesi bölümünden başka bir ses seç."))
        return true
    }
}
