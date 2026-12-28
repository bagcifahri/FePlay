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
    var speech = SpeechSettings() { didSet { if speech != oldValue { restart() } } }
    /// Bir sonraki cümlede etkili olur.
    var volume: Float = 1
    var boundary: Double?
    var playsVideoInBackground = true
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
    private static let lookahead = 2

    private let speaker: Speaking
    private var book: Book?
    private var loadTask: Task<Void, Never>?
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

    init(speaker: Speaking? = nil) {
        self.speaker = speaker ?? SystemSpeaker()
        self.speaker.onEvent = { [weak self] in self?.handle($0) }
    }

    func load(_ url: URL, startAt position: Double) {
        unload()
        loadTask = Task { [weak self] in
            do {
                let book = try await BookReader.read(url)
                let cover = book.cover.flatMap(UIImage.init(data:))
                guard !Task.isCancelled, let self else { return }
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
                NSLog("FePlay: belge okunamadı: %@", String(describing: error))
                self.onEvent?(.rejected(BookError.message(for: error)))
            }
        }
    }

    func play() {
        guard book != nil, !isPlaying else { return }
        isPlaying = true
        skipped.count = 0
        speaker.isActive = true
        onEvent?(.playing(true))
        fill()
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
        while queue.count < Self.lookahead {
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
        case let .word(id, location):
            guard let book, let index = queue.firstIndex(where: { $0.id == id }) else { return }
            queue.removeFirst(index)
            hasHeardWord = true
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

    /// En hızlı ses bile bir harfi 5 milisaniyede okuyamaz; bundan çabuk "biten" cümle okunmamıştır.
    private func isStuck(_ piece: Piece) -> Bool {
        let elapsed = Date.now.timeIntervalSince(pieceStartedAt) - piece.delay
        let isSkipped = !hasHeardWord && elapsed < Double(piece.length) * 0.005
        pieceStartedAt = .now
        hasHeardWord = false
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
