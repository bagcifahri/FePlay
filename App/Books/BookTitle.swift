import Foundation

/// Dosya adında Türkçe harfler kaybolmuşsa ("Ates bocegi") kitabın kendi yazısından geri koyar. Dosyanın adı değişmez,
/// yalnızca görünen ad düzelir.
enum BookTitle {
    private static let turkish = Locale(identifier: "tr_TR")
    /// Kitabın adı baştaki sayfalarda geçer; bütün kitap taranmaz.
    private static let searchedSentences = 300

    private struct Word {
        let text: String
        /// Büyük küçük harf ve Türkçe karakter ayrımı olmadan.
        let folded: String
    }

    /// Sözcüklerin kitapta küçük harfle nasıl yazıldığı. Büyük "I" hem "ı" hem "i" olabilir: "KIZIL" ile "KRISTIN".
    private struct Spelling {
        private var counts: [String: Int] = [:]
        private var capitals: Set<String> = []

        init(of words: Set<String>, in book: Book) {
            for sentence in book.sentences {
                for word in BookTitle.words(sentence.text) where words.contains(word.folded) {
                    if !word.text.contains("I") {
                        counts[word.text.lowercased(with: BookTitle.turkish), default: 0] += 1
                    } else if word.text.allSatisfy({ !$0.isLowercase }) {
                        capitals.insert(word.text)
                    }
                }
            }
        }

        /// Küçük harfli yazılışı; "I" harfinin hangisi olduğu anlaşılamıyorsa `nil`.
        func lowercased(_ text: String) -> String? {
            let own = text.lowercased(with: BookTitle.turkish)
            guard text.contains("I"), !text.contains(where: { "İŞĞışğ".contains($0) }) else { return own }
            let foreign = text.lowercased(with: Locale(identifier: "en_US"))
            let (ownCount, foreignCount) = (counts[own] ?? 0, counts[foreign] ?? 0)
            return ownCount == foreignCount ? nil : ownCount > foreignCount ? own : foreign
        }

        /// Kitap bu sözcüğü büyük yazarken "İ" değil "I" kullanıyor.
        func keepsPlainCapital(_ word: String) -> Bool { capitals.contains(word.uppercased(with: Locale(identifier: "en_US"))) }
    }

    /// 0.14.0'a kadar "KRISTIN" gibi adlar "krıstın" yapılıyordu; öyle değişmiş adı da düzeltir.
    static func rechecked(_ title: String, original: String, from book: Book) -> String {
        needsRecheck(title, original: original) ? repaired(original, from: book) ?? original : title
    }

    static func needsRecheck(_ title: String, original: String) -> Bool {
        needsRepair(original) && title.contains("ı") && Book.folded(title) == Book.folded(original)
    }

    /// Düzeltilecek bir şey yoksa `nil`.
    static func repaired(_ title: String, from book: Book) -> String? {
        guard book.language?.hasPrefix("tr") == true, needsRepair(title) else { return nil }
        let ranges = title.ranges(of: #/[A-Za-z0-9]+/#)
        let words = ranges.map { Book.folded(String(title[$0])) }
        guard !words.isEmpty else { return nil }
        let texts = [book.title, book.author].compactMap { $0 } + book.chapters.map(\.title)
            + book.sentences.prefix(searchedSentences).map(\.text)
        let sources = texts.map(Self.words).filter { !$0.isEmpty }
        let spelling = Spelling(of: Set(words), in: book)

        var result = ""
        var end = title.startIndex
        var index = 0
        while index < words.count {
            // Önce yan yana geçen en uzun söz aranır: "ates bocegi" tek tek "ates" ve "bocegi"den daha güvenilirdir.
            var length = words.count - index
            var match: [String?]?
            while length > 1 {
                match = phrase(Array(words[index..<(index + length)]), in: sources, spelling)
                if match != nil { break }
                length -= 1
            }
            let found = match ?? [word(words[index], in: sources, spelling)]
            for (offset, text) in found.enumerated() {
                let range = ranges[index + offset]
                let isPlain = text.map(spelling.keepsPlainCapital) ?? false
                result += title[end..<range.lowerBound] + (text.map { matchingCase(of: title[range], $0, keepingPlainCapital: isPlain) } ?? String(title[range]))
                end = range.upperBound
            }
            index += found.count
        }
        result += title[end...]
        return result == title ? nil : result
    }

    /// Bir harfi bile Türkçe olan ad zaten doğrudur.
    static func needsRepair(_ title: String) -> Bool { title.unicodeScalars.allSatisfy(\.isASCII) }

    private static func words(_ text: String) -> [Word] {
        text.split { !$0.isLetter && !$0.isNumber }.map { Word(text: String($0), folded: Book.folded(String($0))) }
    }

    /// Türkçe harfli geçtiği yer varsa oradaki yazılışı; kitabın kendi bilgisinde de ad bozuk olabilir.
    /// Yazılışından emin olunamayan sözcük `nil` kalır.
    private static func phrase(_ words: [String], in sources: [[Word]], _ spelling: Spelling) -> [String?]? {
        var plain: [String?]?
        for source in sources where source.count >= words.count {
            for start in 0...(source.count - words.count)
            where source[start].folded == words[0] && source[start..<(start + words.count)].elementsEqual(words, by: { $0.folded == $1 }) {
                let texts = source[start..<(start + words.count)].map { spelling.lowercased($0.text) }
                if !needsRepair(texts.compactMap { $0 }.joined()) { return texts }
                plain = plain ?? texts
            }
        }
        return plain
    }

    /// Tek sözcük, kitapta hep aynı yazılıyorsa düzeltilir; "on" ile "ön" karışmasın.
    private static func word(_ word: String, in sources: [[Word]], _ spelling: Spelling) -> String? {
        guard word.count >= 3 else { return nil }
        let found = Set(sources.joined().filter { $0.folded == word }.compactMap { spelling.lowercased($0.text) })
        return found.count == 1 ? found.first : nil
    }

    /// Harfler kitaptan, büyük küçük harf düzeni dosya adından alınır.
    private static func matchingCase(of old: Substring, _ new: String, keepingPlainCapital isPlain: Bool) -> String {
        guard old.count == new.count else { return String(old) }
        return zip(old, new).map { old, new in
            if isPlain, old == "I", new == "i" { return "I" }
            return old.isUppercase ? String(new).uppercased(with: turkish) : old.isLowercase ? String(new).lowercased(with: turkish) : String(new)
        }.joined()
    }
}
