import Foundation
import NaturalLanguage

/// Okunmaya hazır bir belge: sırayla okunan cümleler ile paragraf, sayfa ve bölüm başları.
/// Konumlar, okunan yazının başından sayılan karakterlerdir (UTF-16).
final class Book: Sendable {
    struct Sentence: Equatable, Sendable {
        let text: String
        let start: Int
        let length: Int

        var end: Int { start + length }
    }

    /// İki bölüm aynı yerden başlamaz.
    struct Chapter: Identifiable, Equatable, Sendable {
        let title: String
        let start: Int

        var id: Int { start }
    }

    /// Bir belgenin ne kadar süreceği, sese ve cümle aralarındaki beklemeye göre değişir. Yer işaretleri ve kalınan yer
    /// saniyeyle tutulduğu için burada hep aynı hız varsayılır; süreler 1 kat hızdaki yaklaşık okuma süresidir.
    static let charactersPerSecond = 14.0
    /// Sayfaları olmayan belge bu uzunlukta sayfalara bölünür.
    private static let pageLength = 1800

    let title: String?
    let author: String?
    let cover: Data?
    /// "tr" gibi; anlaşılamadıysa `nil`.
    let language: String?
    let sentences: [Sentence]
    let chapters: [Chapter]
    /// Sayfalar belgenin kendisinden mi geliyor, yoksa yaklaşık mı?
    let hasOwnPages: Bool
    let pageStarts: [Int]
    let wordCount: Int
    private let sentenceStarts: [Int]
    private let paragraphStarts: [Int]
    private let chapterStarts: [Int]

    /// Okunacak yazı yoksa hata verir.
    init(_ draft: BookDraft) throws {
        title = draft.title
        author = draft.author
        cover = draft.cover
        let language = Self.language(of: draft.paragraphs) ?? draft.language
        self.language = language

        let splitter = SentenceSplitter(language: language)
        var sentences: [Sentence] = []
        /// Her cümlenin taslaktaki yeri.
        var places: [BookDraft.Place] = []
        var paragraphStarts: [Int] = []
        var start = 0
        var words = 0
        for (index, paragraph) in draft.paragraphs.enumerated() {
            try Task.checkCancellation()
            let first = sentences.count
            for (location, text) in splitter.split(paragraph) {
                let sentence = Sentence(text: text, start: start, length: text.utf16.count)
                if sentences.count == first { paragraphStarts.append(start) }
                sentences.append(sentence)
                places.append(BookDraft.Place(paragraph: index, offset: location))
                words += text.split(whereSeparator: \.isWhitespace).count
                start = sentence.end + 1
            }
        }
        guard let last = sentences.last else { throw BookError.empty }
        self.sentences = sentences
        self.paragraphStarts = paragraphStarts
        sentenceStarts = sentences.map(\.start)
        wordCount = words

        var chapters: [Chapter] = []
        var first = 0
        for chapter in draft.chapters {
            while first < places.count, places[first] < chapter.place { first += 1 }
            guard first < sentences.count, chapters.last?.start != sentences[first].start else { continue }
            chapters.append(Chapter(title: chapter.title, start: sentences[first].start))
        }
        self.chapters = chapters
        chapterStarts = chapters.map(\.start)

        var pages = Self.pageStarts(draft.pages, sentences, places)
        // Yalnızca birkaç sayfa sonu konmuş uzun bir belgede bunlar sayfa değil, bölüm sonudur.
        hasOwnPages = draft.hasFixedPages || (pages.count > 1 && last.end / pages.count < 8000)
        if !hasOwnPages {
            pages = [0]
            for sentence in sentences where sentence.start - pages[pages.count - 1] >= Self.pageLength { pages.append(sentence.start) }
        }
        pageStarts = pages
    }

    /// Sayfa sonları cümle başlarına taşınır; iki sayfaya yayılan cümle başladığı sayfada sayılır.
    private static func pageStarts(_ breaks: [BookDraft.Place], _ sentences: [Sentence], _ places: [BookDraft.Place]) -> [Int] {
        var starts: [Int] = []
        var index = 0
        for place in breaks {
            while index < places.count, places[index] < place { index += 1 }
            starts.append(index < sentences.count ? sentences[index].start : sentences[sentences.count - 1].end)
        }
        if starts.first != 0 { starts.insert(0, at: 0) }
        return starts
    }

    private static func language(of paragraphs: [String]) -> String? {
        let recognizer = NLLanguageRecognizer()
        var length = 0
        // Baştaki künye başka dilde olabilir; belgenin ortasından da örnek alınır.
        for paragraph in paragraphs[(paragraphs.count / 2)...].prefix(60) where length < 4000 {
            recognizer.processString(paragraph)
            length += paragraph.utf16.count
        }
        // Birkaç sözcüklük yazıda tahmin tutmayabilir; o zaman belgenin bildirdiği ya da telefonun dili geçerli olur.
        guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first, confidence > 0.6 else { return nil }
        return language.rawValue
    }

    // MARK: Konumlar

    var length: Int { sentences[sentences.count - 1].end }
    var duration: Double { time(at: length) }

    func time(at offset: Int) -> Double { Double(offset) / Self.charactersPerSecond }
    func offset(at time: Double) -> Int { min(length, max(0, Int((time * Self.charactersPerSecond).rounded()))) }

    func sentenceIndex(at offset: Int) -> Int { sentenceStarts.lastIndex(notAfter: offset) ?? 0 }
    func sentence(at offset: Int) -> Sentence { sentences[sentenceIndex(at: offset)] }
    func sentenceStart(atTime time: Double) -> Double { self.time(at: sentence(at: offset(at: time)).start) }

    /// Sözcüğün ortasındaysa başına gider.
    func wordStart(at offset: Int) -> Int {
        let sentence = sentence(at: offset)
        let local = min(offset - sentence.start, sentence.length)
        guard local > 0, local < sentence.length else { return offset }
        let space = (sentence.text as NSString).rangeOfCharacter(
            from: .whitespaces, options: .backwards, range: NSRange(location: 0, length: local)
        )
        return sentence.start + (space.location == NSNotFound ? 0 : space.location + space.length)
    }

    /// 1'den başlar.
    func page(at offset: Int) -> Int { (pageStarts.lastIndex(notAfter: offset) ?? 0) + 1 }
    /// Sayfanın ilk cümlesi; böyle bir sayfa yoksa `nil`. Sondaki boş sayfalar kitabı bitirmesin diye son cümlede kalınır.
    func start(ofPage page: Int) -> Int? {
        guard page > 0, page <= pageStarts.count else { return nil }
        return min(pageStarts[page - 1], sentences[sentences.count - 1].start)
    }

    func chapter(at offset: Int) -> Chapter? { chapterStarts.lastIndex(notAfter: offset).map { chapters[$0] } }
    /// Kitap bitmeden 100 olmaz.
    func percent(at offset: Int) -> Int {
        offset >= length ? 100 : min(99, Int((Double(offset) * 100 / Double(length)).rounded()))
    }

    // MARK: Dolaşma

    /// Bir sonraki ya da önceki cümlenin, paragrafın, sayfanın veya bölümün başı; yoksa `nil`.
    /// `slack`: başından bu kadar uzaklaşıldıysa geri gitmek önce o anki birimin başına götürür.
    func target(_ step: BookStep, isForward: Bool, from offset: Int, slack: Int) -> Int? {
        let starts: [Int]
        switch step {
        case .sentence: starts = sentenceStarts
        case .paragraph: starts = paragraphStarts
        case .page: starts = pageStarts
        case .chapter: starts = chapterStarts
        case .bookmark, .seconds15, .seconds30, .seconds60: return nil
        }
        let current = starts.lastIndex(notAfter: offset)
        if isForward {
            // Boş sayfalar aynı yeri gösterir; `lastIndex` onların sonuncusunu verdiği için atlanırlar.
            let next = current.map { $0 + 1 } ?? 0
            return next < starts.count && starts[next] < length ? starts[next] : nil
        }
        guard let current else { return nil }
        if offset - starts[current] > slack { return starts[current] }
        return starts[..<current].last { $0 < starts[current] }
    }

    /// Sürgünün bir sonraki ya da önceki diliminin yeri. Dilim bir cümlenin içine düşüyorsa cümlenin başına gidilir.
    func slice(isForward: Bool, from offset: Int, percent: Int) -> Int {
        let size = Double(length) * Double(percent) / 100
        let place = Double(offset) / size
        // Cümle başına gidildiği için yer, dilimin biraz gerisinde kalmış olabilir.
        var next = isForward ? (place + 0.2).rounded(.down) + 1 : (place - 0.2).rounded(.up) - 1
        // Birkaç cümlelik belgede dilim bir sözcükten kısa olabilir; yer değişene kadar sonraki dilime bakılır.
        while (0...(100 / Double(percent))).contains(next) {
            let target = self.offset(atPercent: next * Double(percent))
            if isForward ? target > offset : target < offset { return target }
            next += isForward ? 1 : -1
        }
        return isForward ? max(offset, sentences[sentences.count - 1].start) : 0
    }

    /// Sona gitmek kitabı bitirip sıradaki dosyaya geçirirdi; son cümlede durulur.
    func offset(atPercent percent: Double) -> Int {
        let last = sentences[sentences.count - 1].start
        return percent >= 100 ? last : snapped(Int((Double(length) * percent / 100).rounded()))
    }

    private func snapped(_ offset: Int) -> Int {
        let offset = min(length, max(0, offset))
        guard offset < length else { return length }
        let start = sentence(at: offset).start
        // Kısa belgede tek cümle bir dilimden uzun olabilir; o zaman cümle başına dönmek yerinde saydırırdı.
        return offset - start <= length / 200 ? start : wordStart(at: offset)
    }

    // MARK: Arama

    struct Match: Identifiable, Equatable, Sendable {
        let sentence: Int
        let start: Int
        let snippet: String

        var id: Int { sentence }
    }

    /// Aranan sözün geçtiği cümleler. Büyük küçük harf ve Türkçe karakter ayrımı yapmaz.
    func search(_ query: String, limit: Int = 500) -> [Match] {
        let words = Self.folded(query).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !words.isEmpty else { return [] }
        var matches: [Match] = []
        for (index, sentence) in sentences.enumerated() {
            if Task.isCancelled || matches.count >= limit { break }
            let text = Self.folded(sentence.text)
            guard let range = text.range(of: words) else { continue }
            let snippet = Self.snippet(of: sentence.text, around: text.distance(from: text.startIndex, to: range.lowerBound))
            matches.append(Match(sentence: index, start: sentence.start, snippet: snippet))
        }
        return matches
    }

    private static let turkish = Locale(identifier: "tr_TR")

    /// Büyük küçük harf ve Türkçe karakter ayrımı kalmamış yazı.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: turkish)
            .replacingOccurrences(of: "ı", with: "i")
    }

    /// Uzun cümlenin, bulunan yerin çevresindeki parçası.
    private static func snippet(of text: String, around place: Int) -> String {
        guard text.count > 200 else { return text }
        let characters = Array(text)
        var from = max(0, min(place, characters.count) - 60)
        while from > 0, !characters[from - 1].isWhitespace { from -= 1 }
        var to = min(characters.count, from + 200)
        while to < characters.count, !characters[to].isWhitespace { to += 1 }
        return (from > 0 ? "… " : "") + String(characters[from..<to]) + (to < characters.count ? " …" : "")
    }
}

extension Array where Element == Int {
    /// Sıralı dizide `value`yu geçmeyen son öğenin sırası.
    func lastIndex(notAfter value: Int) -> Int? {
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            if self[middle] <= value { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? nil : low - 1
    }
}
