import AVFoundation
import XCTest
@testable import FePlay

extension Book {
    /// Her satır bir paragraf; "#" ile başlayan bölüm başlığı, "---" sayfa sonu.
    static func make(_ text: String) throws -> Book {
        var draft = BookDraft()
        draft.hasFixedPages = true
        for line in text.split(separator: "\n") {
            if line == "---" {
                draft.breakPage()
            } else if line.hasPrefix("#") {
                draft.add(String(line.dropFirst()))
                draft.endHeading()
            } else {
                draft.add(String(line))
                draft.endParagraph()
            }
        }
        return try Book(draft)
    }

    static let example = """
    #Bir
    Birinci cümle burada. İkinci cümle burada. Üçüncü cümle burada.
    Dördüncü cümle burada.
    ---
    #İki
    Beşinci cümle burada. Altıncı cümle burada.
    """
}

final class BookTests: XCTestCase {
    private func sentences(_ text: String) -> [String] { SentenceSplitter(language: "tr").split(text).map(\.text) }

    func testSentences() {
        XCTAssertEqual(sentences("Prof. Dr. Ayşe geldi. Oturdu."), ["Prof. Dr. Ayşe geldi.", "Oturdu."])
        XCTAssertEqual(sentences("II. Mahmut tahta çıktı. 20. Yüzyıl başladı."), ["II. Mahmut tahta çıktı.", "20. Yüzyıl başladı."])
        XCTAssertEqual(sentences("Geldi mi? Evet! Gitti… Kaldı."), ["Geldi mi?", "Evet!", "Gitti…", "Kaldı."])
        XCTAssertEqual(sentences("Belki... Sonra düşündü... ama gitmedi."), ["Belki...", "Sonra düşündü... ama gitmedi."])
        XCTAssertEqual(sentences("M. Kemal konuştu. Alkışlandı."), ["M. Kemal konuştu.", "Alkışlandı."])
        XCTAssertTrue(sentences("*** — ...").isEmpty)
        let long = String(repeating: "sözcük ", count: 400)
        XCTAssertTrue(sentences(long).allSatisfy { $0.count <= 600 })
        XCTAssertEqual(sentences(long).joined(separator: " ").count, long.count - 1)
    }

    func testPlacesAndSteps() throws {
        let book = try Book.make(Book.example)
        let texts = book.sentences.map(\.text)
        XCTAssertEqual(texts.count, 8)
        func text(_ offset: Int?) -> String? { offset.map { book.sentence(at: $0).text } }
        let second = book.sentences[2]
        XCTAssertEqual(second.text, "İkinci cümle burada.")

        XCTAssertEqual(text(book.target(.sentence, isForward: true, from: second.start, slack: 5)), "Üçüncü cümle burada.")
        XCTAssertEqual(text(book.target(.sentence, isForward: false, from: second.start + 3, slack: 5)), "Birinci cümle burada.")
        XCTAssertEqual(book.target(.sentence, isForward: false, from: second.start + 9, slack: 5), second.start)
        XCTAssertEqual(text(book.target(.paragraph, isForward: true, from: second.start, slack: 5)), "Dördüncü cümle burada.")
        XCTAssertEqual(text(book.target(.page, isForward: true, from: second.start, slack: 5)), "İki")
        XCTAssertEqual(text(book.target(.chapter, isForward: true, from: second.start, slack: 5)), "İki")
        XCTAssertNil(book.target(.page, isForward: true, from: book.length - 3, slack: 5))
        XCTAssertNil(book.target(.sentence, isForward: false, from: 0, slack: 5))
        XCTAssertEqual(book.pageStarts.count, 2)
        XCTAssertEqual(book.page(at: second.start), 1)
        XCTAssertEqual(book.page(at: book.length), 2)
        XCTAssertEqual(book.chapter(at: book.length)?.title, "İki")

        XCTAssertEqual(book.start(ofPage: 1), 0)
        XCTAssertEqual(text(book.start(ofPage: 2)), "İki")
        for page in [0, -1, 3, Int.max] { XCTAssertNil(book.start(ofPage: page)) }

        // Saniyeye çevirip geri dönünce yer değişmemeli.
        for sentence in book.sentences { XCTAssertEqual(book.offset(at: book.time(at: sentence.start)), sentence.start) }
        XCTAssertEqual(book.wordStart(at: second.start + 9), second.start + 7)
    }

    /// Sürgü baştan sona yüzde beşlik dilimlerle gider, hiçbir yerde takılmaz.
    func testSlices() throws {
        let long = try Book.make((1...900).map { "Bu, belgenin \($0) numaralı ve biraz uzunca olan cümlesidir." }.joined(separator: "\n"))
        var offset = 0
        var percents: [Int] = []
        for _ in 0..<19 {
            offset = long.slice(isForward: true, from: offset, percent: 5)
            percents.append(long.percent(at: offset))
        }
        XCTAssertEqual(percents, (1...19).map { $0 * 5 })
        offset = long.slice(isForward: true, from: offset, percent: 5)
        XCTAssertEqual(offset, long.sentences.last?.start)
        percents = []
        for _ in 0..<20 {
            offset = long.slice(isForward: false, from: offset, percent: 5)
            percents.append(long.percent(at: offset))
        }
        XCTAssertEqual(percents.first, 95)
        XCTAssertEqual(percents.last, 0)
        XCTAssertEqual(long.percent(at: long.length), 100)

        let short = try Book.make("Kısacık bir belge bu, tek cümlesi var ama sürgüyle yine de içinde dolaşılabilmeli.")
        XCTAssertGreaterThan(short.slice(isForward: true, from: 0, percent: 5), 0)
        // Birkaç sözcükte de her kaydırış yer değiştirmeli, sonda geriye atmamalı.
        let tiny = try Book.make("Merhaba dünya. Günaydınlar.")
        XCTAssertEqual(tiny.slice(isForward: true, from: 0, percent: 5), 8)
        XCTAssertEqual(tiny.slice(isForward: true, from: 20, percent: 5), 20)
        XCTAssertEqual(tiny.slice(isForward: false, from: 8, percent: 5), 0)
    }

    func testSearch() throws {
        let book = try Book.make("Işıklar söndü. IŞIK yandı. İstanbul uzakta.\nGüneş ışığı vurdu.")
        XCTAssertEqual(book.search("ışı").map(\.snippet), ["Işıklar söndü.", "IŞIK yandı.", "Güneş ışığı vurdu."])
        XCTAssertEqual(book.search(" ISTANBUL  uzakta").map(\.sentence), [2])
        XCTAssertTrue(book.search("yok").isEmpty)
        XCTAssertTrue(book.search("  ").isEmpty)
        XCTAssertEqual(book.search("ı", limit: 1).count, 1)
    }

    func testRates() {
        XCTAssertEqual(SpeechRate.system(1), 0.5, accuracy: 0.001)
        XCTAssertEqual(SpeechRate.system(0.5), 0, accuracy: 0.001)
        XCTAssertEqual(SpeechRate.system(3), 0.83, accuracy: 0.01)
        let rates = stride(from: Float(0.5), through: 3, by: 0.05).map(SpeechRate.system)
        XCTAssertEqual(rates, rates.sorted())
        XCTAssertTrue(rates.allSatisfy { (0...1).contains($0) })
        XCTAssertEqual(SpeechRate.system(SpeechRate.fastest), 1)
        XCTAssertEqual(SpeechRate.system(6), 1)
        XCTAssertEqual(SpeechRate.system(0.25), 0)
        XCTAssertEqual([0.25, 0.5, 1, 4, 6].map(SpeechRate.natural), [0.5, 0.5, 1, 4, 4])
    }

    /// "ş" harfi, "s" ile ayrı bir çengel olarak yazılmış dosya adları.
    func testSplitLettersInFileNames() {
        let name = "Ateş Böceği".decomposedStringWithCanonicalMapping
        XCTAssertGreaterThan(name.unicodeScalars.count, 11)
        let titles = [
            MediaItem(url: URL(filePath: "/yok/\(name).epub")).title, MediaItem(url: URL(filePath: "/yok/x.epub"), title: name).title,
            SavedItem(fileName: "\(name).epub", size: 1).title,
        ]
        XCTAssertEqual(titles.map(\.unicodeScalars.count), [11, 11, 11])
    }

    func testLostTurkishLettersComeFromTheBook() throws {
        let story = "Bu kitapta bir çocuk, Ateş Böceği adlı masalı ninesinden dinler. Şimdi on kişi ön sırada oturuyordu. Kızıl elma ağacın altındaydı."
        let book = try Book.make("#ATEŞ BÖCEĞİ\nYaşar Güneş\n" + story)
        XCTAssertEqual(book.language, "tr")
        XCTAssertEqual(BookTitle.repaired("Ates bocegi", from: book), "Ateş böceği")
        XCTAssertEqual(BookTitle.repaired("Yasar_Gunes - ATES BOCEGI (2)", from: book), "Yaşar_Güneş - ATEŞ BÖCEĞİ (2)")
        XCTAssertEqual(BookTitle.repaired("Kizil elma", from: book), "Kızıl elma")
        XCTAssertNil(BookTitle.repaired("Ateş bocegi", from: book), "Türkçe harfi olan ada dokunulmaz")
        XCTAssertNil(BookTitle.repaired("Roman 3", from: book))
        XCTAssertNil(BookTitle.repaired("on", from: book), "iki türlü yazılabilen sözcük değişmez")

        // Büyük "I" yabancı adda "i", Türkçe sözcükte "ı"dır.
        let novel = try Book.make("#KRISTIN HANNAH\nKIZIL GECE\nBu kitabın yazarı Kristin Hannah uzun yıllar öğretmenlik yaptı. Gökyüzü o akşam kızıl bir ışıkla doldu, çocuklar eve döndü.")
        XCTAssertNil(BookTitle.repaired("kristin", from: novel))
        XCTAssertNil(BookTitle.repaired("Kristin Hannah", from: novel))
        XCTAssertNil(BookTitle.repaired("KRISTIN HANNAH", from: novel))
        XCTAssertEqual(BookTitle.repaired("kristin hannah - kizil gece", from: novel), "kristin hannah - kızıl gece")
        XCTAssertEqual(BookTitle.rechecked("krıstın hannah - kızıl gece", original: "kristin hannah - kizil gece", from: novel), "kristin hannah - kızıl gece")
        XCTAssertEqual(BookTitle.rechecked("Kızım", original: "kristin", from: novel), "Kızım", "kullanıcının verdiği ada dokunulmaz")
        // Yalnızca büyük harfle geçiyorsa hangisi olduğu bilinemez; ad olduğu gibi kalır.
        let cover = try Book.make("#KRISTIN HANNAH\nGökyüzü o akşam bambaşka bir ışıkla doldu, çocuklar koşarak eve döndü ve kapıyı örttü.")
        XCTAssertNil(BookTitle.repaired("kristin hannah", from: cover))
        let english = try Book.make("The old man walked slowly to the sea and looked at the boats for a long time.")
        XCTAssertNil(BookTitle.repaired("Ates bocegi", from: english))
    }
}

@MainActor
final class FakeSpeaker: Speaking {
    var onEvent: ((SpeechEvent) -> Void)?
    var isActive = false
    var isLimited = false
    var progress = 0
    private(set) var queue: [Speech] = []
    private(set) var stops = 0
    private(set) var resets = 0

    func speak(_ speech: Speech) { queue.append(speech) }
    func stop() {
        stops += 1
        queue = []
    }

    func reset() {
        resets += 1
        queue = []
    }

    /// Cümle, hiç sözcük okunmadan bitti.
    func skip() {
        guard !queue.isEmpty else { return }
        onEvent?(.finished(id: queue.removeFirst().id))
    }

    func word(_ location: Int) { queue.first.map { onEvent?(.word(id: $0.id, location: location)) } }
    func finish() {
        guard !queue.isEmpty else { return }
        let speech = queue.removeFirst()
        onEvent?(.word(id: speech.id, location: 0))
        onEvent?(.finished(id: speech.id))
    }
}

@MainActor
final class BookEngineTests: XCTestCase {
    private var speaker = FakeSpeaker()
    private var events: [PlaybackEvent] = []
    private var file: URL!

    override func setUp() async throws {
        file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).txt")
        try Data("Birinci cümle burada. İkinci cümle burada. Üçüncü cümle burada.".utf8).write(to: file)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: file) }

    private func makeEngine(at position: Double = 0, patience: Double = 4) async throws -> (BookEngine, Book) {
        speaker = FakeSpeaker()
        events = []
        let engine = BookEngine(speaker: speaker, patience: patience)
        engine.onEvent = { [weak self] in self?.events.append($0) }
        engine.load(file, startAt: position)
        for _ in 0..<200 where events.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        guard case let .ready(details) = events.first else { throw XCTSkip("kitap açılmadı: \(events)") }
        return (engine, try XCTUnwrap(details.book))
    }

    func testReadsToTheEnd() async throws {
        let (engine, book) = try await makeEngine()
        engine.speech.pause = 2
        XCTAssertTrue(speaker.queue.isEmpty)
        engine.play()
        XCTAssertTrue(speaker.isActive)
        XCTAssertEqual(speaker.queue.map(\.text), ["Birinci cümle burada.", "İkinci cümle burada."])
        XCTAssertEqual(speaker.queue.map(\.delay), [0, 2])
        speaker.finish()
        XCTAssertEqual(speaker.queue.map(\.text), ["İkinci cümle burada.", "Üçüncü cümle burada."])
        XCTAssertEqual(events.last, .time(book.time(at: book.sentences[1].start)))
        speaker.finish()
        speaker.finish()
        XCTAssertEqual(events.suffix(3), [.time(book.duration), .playing(false), .finished])
        XCTAssertFalse(speaker.isActive)
    }

    func testPauseContinuesFromTheWord() async throws {
        let (engine, book) = try await makeEngine()
        engine.play()
        speaker.word(8)
        engine.pause()
        XCTAssertEqual(events.suffix(2), [.time(book.time(at: 8)), .playing(false)])
        XCTAssertTrue(speaker.queue.isEmpty)
        engine.play()
        XCTAssertEqual(speaker.queue.first?.text, "cümle burada.")
        // Yarım okunan cümlenin sözcükleri, cümlenin başından sayılır.
        speaker.word(6)
        engine.pause()
        XCTAssertTrue(events.contains(.time(book.time(at: 14))))
    }

    /// Hız ya da ses değişince ve sarınca kalınan yerden, yeni ayarla sürer.
    func testChangesRestartTheSentence() async throws {
        let (engine, book) = try await makeEngine()
        engine.play()
        engine.rate = 2
        engine.speech.voice = "ses"
        engine.seek(to: book.time(at: book.sentences[2].start))
        XCTAssertTrue(speaker.queue.isEmpty)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(speaker.queue.map(\.text), ["Üçüncü cümle burada."])
        XCTAssertEqual(speaker.queue.first?.rate, 2)
        XCTAssertEqual(speaker.queue.first?.voice, "ses")
        XCTAssertFalse(events.contains(.playing(false)))

        engine.seek(to: 0)
        engine.pause()
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(speaker.queue.isEmpty, "duraklatılınca bekleyen okuma başlamamalı")
    }

    func testBoundaryAndInterruption() async throws {
        let (engine, book) = try await makeEngine()
        engine.boundary = book.time(at: book.sentences[1].start)
        engine.play()
        speaker.word(8)
        XCTAssertFalse(events.contains(.boundary))
        speaker.finish()
        XCTAssertEqual(events.filter { $0 == .boundary }.count, 1)

        speaker.onEvent?(.interrupted)
        XCTAssertEqual(events.last, .playing(false))
        XCTAssertFalse(speaker.isActive)
    }

    /// Ses çıkmadan biten cümleler kitabı sonuna koşturmamalı.
    func testBrokenVoiceStops() async throws {
        try Data((1...40).map { "Bu, \($0) numaralı cümledir." }.joined(separator: " ").utf8).write(to: file)
        let (engine, _) = try await makeEngine()
        engine.play()
        for _ in 0..<40 { speaker.skip() }
        XCTAssertFalse(events.contains(.finished))
        XCTAssertTrue(events.contains { if case .problem = $0 { true } else { false } })
        XCTAssertEqual(events.last { if case .time = $0 { true } else { false } }, .time(0))
    }

    private var hasProblem: Bool { events.contains { if case .problem = $0 { true } else { false } } }

    /// Ses motoru hiçbir şey bildirmeden susarsa yenilenir ve okuma kalınan yerden sürer.
    func testSilentSpeakerIsRestarted() async throws {
        let (engine, _) = try await makeEngine(patience: 0.2)
        engine.play()
        speaker.word(8)
        for _ in 0..<100 where speaker.resets == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(speaker.resets, 1)
        for _ in 0..<50 where speaker.queue.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(speaker.queue.first?.text, "cümle burada.")
        XCTAssertFalse(events.contains(.playing(false)))

        // Ses hiç gelmezse "Duraklat" yazıp öylece beklenmez.
        for _ in 0..<400 where !hasProblem { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(hasProblem)
        XCTAssertTrue(events.contains(.playing(false)))
        XCTAssertFalse(speaker.isActive)

        let resets = speaker.resets
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(speaker.resets, resets, "duraklayınca nöbet biter")
        events = []
        engine.play()
        speaker.finish()
        XCTAssertFalse(hasProblem)
        engine.pause()
    }

    /// Uzun cümlenin sesi hazırlanırken gelen parçalar da yaşam belirtisidir.
    func testSlowPreparationIsNotAStall() async throws {
        let (engine, _) = try await makeEngine(patience: 0.4)
        engine.play()
        for _ in 0..<20 {
            speaker.progress += 1
            try await Task.sleep(for: .milliseconds(60))
        }
        XCTAssertEqual(speaker.resets, 0)
        for _ in 0..<100 where speaker.resets == 0 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(speaker.resets, 1, "parçalar kesilince takılmış sayılır")
        engine.pause()
    }

    /// 4 kattan hızlı okuyamayan ses susmaz; 4 katla sürer ve nedenini söyler.
    func testVoiceThatCannotReadFasterContinues() async throws {
        let (engine, _) = try await makeEngine()
        engine.rate = 6
        engine.play()
        speaker.isLimited = true
        speaker.onEvent?(.limited(reason: "Ses boş geldi."))
        speaker.onEvent?(.stalled)
        XCTAssertTrue(events.contains { if case let .notice(text) = $0 { text.contains("Ses boş geldi.") } else { false } })
        XCTAssertFalse(events.contains(.playing(false)))
        XCTAssertFalse(hasProblem)
        for _ in 0..<100 where speaker.queue.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(speaker.queue.isEmpty)
        engine.pause()
    }

    func testVoiceThatCannotReadSlowerContinues() async throws {
        let (engine, _) = try await makeEngine()
        engine.rate = 0.25
        engine.play()
        XCTAssertEqual(speaker.queue.first?.rate, 0.25)
        speaker.onEvent?(.limited(reason: "Ses boş geldi."))
        XCTAssertTrue(events.contains { if case let .notice(text) = $0 { text.contains("0,5 katla sürüyor") } else { false } })
        engine.pause()
    }

    /// Sözcükleri bildirmeyen bir ses, uzun cümlenin ortasında kesilmemeli.
    func testVoiceWithoutWordsIsNotInterrupted() async throws {
        let (engine, _) = try await makeEngine(patience: 0.2)
        engine.play()
        try await Task.sleep(for: .milliseconds(150))
        speaker.skip()
        try await Task.sleep(for: .milliseconds(1000))
        XCTAssertEqual(speaker.resets, 0)
        engine.pause()
    }

    func testReadingSpeedIsMeasured() async throws {
        let (engine, _) = try await makeEngine()
        engine.rate = 2
        engine.play()
        speaker.finish()
        func measured() -> [(Int, Double)] { events.compactMap { if case let .read(characters, seconds) = $0 { (characters, seconds) } else { nil } } }
        XCTAssertTrue(measured().isEmpty, "ilk cümleye sesin yüklenmesi de girer")
        try await Task.sleep(for: .milliseconds(300))
        speaker.finish()
        let (characters, seconds) = try XCTUnwrap(measured().first)
        XCTAssertEqual(characters, "İkinci cümle burada.".count)
        XCTAssertEqual(seconds, 0.6, accuracy: 0.3)
        engine.pause()
    }

    func testUnreadableFileTellsWhy() async throws {
        try Data("  ".utf8).write(to: file)
        speaker = FakeSpeaker()
        let engine = BookEngine(speaker: speaker)
        engine.onEvent = { [weak self] in self?.events.append($0) }
        engine.load(file, startAt: 0)
        for _ in 0..<200 where events.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(events, [.rejected("Bu belgede okunacak yazı yok.")])
    }

    /// Sesler kaydın bittiğini farklı bildirir: boş parça, tek örneklik parça ya da hiçbir şey.
    func testRecordingsEndInDifferentWays() throws {
        func buffer(_ type: AVAudioCommonFormat, _ count: AVAudioFrameCount) throws -> AVAudioPCMBuffer {
            let format = try XCTUnwrap(AVAudioFormat(commonFormat: type, sampleRate: 22050, channels: 1, interleaved: false))
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(1, count)))
            buffer.frameLength = count
            for index in 0..<Int(count) {
                buffer.floatChannelData?[0][index] = 0.5
                buffer.int16ChannelData?[0][index] = 16384
            }
            return buffer
        }
        for type in [AVAudioCommonFormat.pcmFormatFloat32, .pcmFormatInt16] {
            for end in [AVAudioFrameCount(0), 1, nil] {
                let recording = Recording()
                XCTAssertFalse(recording.add(try buffer(type, 0)), "ses gelmeden bitmiş sayılmaz")
                let part = try buffer(type, 1000)
                XCTAssertFalse(recording.add(part))
                // Ses motoru aynı belleği yeniden kullanır.
                part.floatChannelData?[0][0] = 0
                part.int16ChannelData?[0][0] = 0
                XCTAssertFalse(recording.add(try buffer(type, 500)))
                if let end { XCTAssertTrue(recording.add(try buffer(type, end))) } else { XCTAssertTrue(recording.finish()) }
                XCTAssertFalse(recording.finish(), "bir kez biter")
                let wave = try XCTUnwrap(recording.wave(afterSilence: 0.1))
                XCTAssertEqual(wave.count, 44 + (2205 + 1500) * 2)
                let sample = wave.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 44 + 2205 * 2, as: Int16.self) }
                XCTAssertEqual(Double(sample), 16384, accuracy: 2)
                XCTAssertEqual(try AVAudioPlayer(data: wave).duration, 3705 / 22050, accuracy: 0.001)
            }
        }
        let empty = Recording()
        XCTAssertTrue(empty.finish())
        XCTAssertNil(empty.wave(afterSilence: 1))
    }

    /// Telefonun gerçek ses motoruyla.
    func testRealVoiceReadsAloud() async throws {
        try AVAudioSession.sharedInstance().setCategory(.playback)
        let engine = MediaEngine()
        engine.onEvent = { [weak self] in self?.events.append($0) }
        engine.rate = 2
        func wait(_ what: String, until isDone: () -> Bool) async throws {
            for _ in 0..<1200 where !isDone() { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertTrue(isDone(), "\(what): \(events.suffix(5))")
        }
        engine.load(file, startAt: 0)
        try await wait("açılma") { events.contains { if case .ready = $0 { true } else { false } } }
        engine.play()
        try await wait("okuma") { events.contains { if case let .time(time) = $0 { time > 0.5 } else { false } } }
        engine.pause()
        XCTAssertEqual(events.last, .playing(false))
        events = []
        engine.play()
        try await wait("bitiş") { events.contains(.finished) }
        engine.unload()
    }

    /// 4 kattan hızlısı, önce üretilip sonra hızlandırılan sesle okunur.
    func testRealVoiceReadsFasterThanTheSystem() async throws {
        try AVAudioSession.sharedInstance().setCategory(.playback)
        try Data((1...14).map { "Yaşlı balıkçı o sabah erkenden uyandı ve \($0) numaralı ağı denize doğru yavaşça taşıdı." }.joined(separator: " ").utf8).write(to: file)
        let engine = BookEngine()
        events = []
        engine.onEvent = { [weak self] in self?.events.append($0) }
        engine.rate = 6
        engine.speech.pause = 0.2
        engine.load(file, startAt: 0)
        for _ in 0..<200 where events.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        engine.play()
        for _ in 0..<1200 where !hasTime(after: 5) && !hasProblem { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(hasTime(after: 5), "\(events.suffix(5))")
        engine.pause()
        XCTAssertEqual(events.last, .playing(false))
        let count = events.count
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(events.count, count, "Duraklatınca susmadı")
        engine.play()
        for _ in 0..<1200 where !events.contains(.finished) && !hasProblem { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(events.contains(.finished), "\(events.suffix(5))")
        let read = events.compactMap { event -> (Int, Double)? in if case let .read(characters, seconds) = event { (characters, seconds) } else { nil } }
        let speed = Double(read.reduce(0) { $0 + $1.0 }) / read.reduce(0) { $0 + $1.1 }
        print("FePlay hızlı okuma: 1 katta saniyede \(speed) harf, \(read.count) cümle")
        XCTAssertFalse(events.contains { if case .notice = $0 { true } else { false } }, "\(events)")
        XCTAssertGreaterThan(speed, 11, "4 katta kalmış")
        let times = events.compactMap { if case let .time(time) = $0 { time } else { nil } }
        XCTAssertEqual(times, times.sorted())
        XCTAssertGreaterThan(times.count, 20)
        engine.unload()
    }

    /// Ses motoru 0,5 kattan yavaş okuyamaz; 0,25 katta üretilen ses ayrıca yavaşlatılır. Saniyelerce süren uzun bir
    /// sözcük takılma sayılıp baştan okunmamalı.
    func testRealVoiceReadsSlowerThanTheSystem() async throws {
        try AVAudioSession.sharedInstance().setCategory(.playback)
        try Data("Deniz bugün çok sakin. Siz muvaffakiyetsizleştiricileştiriveremeyebileceklerimizdenmişsiniz. Gemi limana girdi.".utf8).write(to: file)
        let speaker = SystemSpeaker()
        let engine = BookEngine(speaker: speaker)
        events = []
        engine.onEvent = { [weak self] in self?.events.append($0) }
        engine.rate = 0.25
        engine.load(file, startAt: 0)
        for _ in 0..<200 where events.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        engine.play()
        for _ in 0..<3000 where !events.contains(.finished) && !hasProblem { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(events.contains(.finished), "\(events.suffix(5))")
        XCTAssertFalse(events.contains { if case .notice = $0 { true } else { false } }, "\(events)")
        let read = events.compactMap { event -> (Int, Double)? in if case let .read(characters, seconds) = event { (characters, seconds) } else { nil } }
        XCTAssertEqual(read.count, 2, "uzun sözcük yarıda kesilmiş")
        let speed = Double(read.reduce(0) { $0 + $1.0 }) / read.reduce(0) { $0 + $1.1 }
        print("FePlay yavaş okuma: 1 katta saniyede \(speed) harf")
        // 0,5 katta kalsaydı bunun iki katı çıkardı.
        XCTAssertLessThan(speed, 20)
        XCTAssertGreaterThan(speed, 7)
        engine.unload()
    }

    private func hasTime(after start: Double) -> Bool {
        events.contains { if case let .time(time) = $0 { time > start } else { false } }
    }
}
