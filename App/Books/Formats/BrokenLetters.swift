import Foundation

/// Bazı PDF'lerde harflerin hangi harf olduğu yazmaz: sayfada doğru görünür ama yazı olarak "Kitab�" ya da görünmeyen bir
/// karakter gelir. Türkçe yazıda harf, sözcük listesinden bulunur.
struct BrokenLetters {
    struct Result {
        var pages: [[String]]
        /// Harfleri kesin bulunamayan, resminden okunması gereken sayfalar.
        var unsure: [Int] = []
    }

    private struct Repair {
        /// Bozuk harflerin yerine gelecek olanlar, sırayla.
        let letters: [String]
        let isCertain: Bool
    }

    /// Bitişik harfler tek bir işaret olarak bozulur: "film".
    private static let candidates = ["ı", "i", "ş", "ğ", "ü", "ö", "ç", "â", "fi", "fl", "ff"]
    /// Bundan seyrek sözcük kanıt sayılmaz.
    private static let common: Float = 7
    /// Bir işaretin hangi harf olduğu bu kadar sözcükten ve sözcüklerin bu kadarından anlaşılır.
    private static let fewWords = 3
    private static let agreement = 0.8
    /// Kalın bir kitapta kanıt için bütün sözcüklere bakılmaz.
    private static let samples = 3000
    /// Birkaç tek tük sözcük için sayfanın kendi yazısından vazgeçilmez.
    private static let fewBroken = 3
    private static let vowels = Set("aeıioöuüâîû".unicodeScalars)
    private static let turkish = Locale(identifier: "tr_TR")

    private let words: TurkishWords
    /// Her işaretin belgedeki harfi.
    private var known: [Unicode.Scalar: String] = [:]
    private var repairs: [[Unicode.Scalar]: Repair?] = [:]
    /// İki harfi de belirsiz sözcükte bütün çiftler denenir; bu uzun sürer.
    private var pairsLeft = 200

    /// `words`: yazı Türkçe değilse `nil`; o zaman harfler bulunamaz, yalnızca okunamayan sayfalar bildirilir.
    static func repaired(_ pages: [[String]], words: @autoclosure () -> TurkishWords?) -> Result {
        guard pages.contains(where: { $0.contains { $0.unicodeScalars.contains(where: isBroken) } }) else { return Result(pages: pages) }
        var repairer = words().map { BrokenLetters(words: $0, pages: pages) }
        var result = Result(pages: pages)
        for index in pages.indices {
            var broken = 0
            /// Bozuk harfin cümle başında olup olmadığı, bir önceki satırın sonundan anlaşılır.
            var last: Unicode.Scalar?
            for line in pages[index].indices {
                guard pages[index][line].unicodeScalars.contains(where: isBroken) else {
                    last = pages[index][line].unicodeScalars.last ?? last
                    continue
                }
                let text = Array(pages[index][line].unicodeScalars)
                var fixed = String.UnicodeScalarView()
                var place = 0
                for range in runs(text) {
                    fixed.append(contentsOf: text[place..<range.lowerBound])
                    place = range.upperBound
                    let word = Array(text[range])
                    let repair = repairer?.repair(word)
                    if repair?.isCertain != true, hasBrokenInside(word) { broken += 1 }
                    guard let repair else {
                        fixed.append(contentsOf: word)
                        continue
                    }
                    let before = text[..<range.lowerBound].last { !$0.properties.isWhitespace } ?? last
                    let startsSentence = before.map { ".!?…".unicodeScalars.contains($0) } ?? true
                    fixed.append(contentsOf: applying(repair.letters, to: word, startsSentence: startsSentence).unicodeScalars)
                }
                fixed.append(contentsOf: text[place...])
                result.pages[index][line] = String(fixed)
                last = text.last ?? last
            }
            if broken >= fewBroken { result.unsure.append(index) }
        }
        return result
    }

    private init(words: TurkishWords, pages: [[String]]) {
        self.words = words
        // Sözlüğün sırası her açılışta değişir; aynı belgeden hep aynı yazı çıksın diye ilk geçtikleri sıra tutulur.
        var counts: [[Unicode.Scalar]: Int] = [:]
        var order: [[Unicode.Scalar]] = []
        for line in pages.joined() where line.unicodeScalars.contains(where: Self.isBroken) {
            let text = Array(line.unicodeScalars)
            for range in Self.runs(text) {
                let word = Self.key(Array(text[range]))
                if counts[word] != nil {
                    counts[word]! += 1
                } else if order.count < Self.samples, Set(word.filter(Self.isBroken)).count == 1 {
                    counts[word] = 1
                    order.append(word)
                }
            }
        }
        var scores: [Unicode.Scalar: [String: Int]] = [:]
        var totals: [Unicode.Scalar: Int] = [:]
        for word in order {
            guard let sign = word.first(where: Self.isBroken), let count = counts[word] else { continue }
            let fitting = Self.candidates.filter { isCommon(Self.replacing(word, with: Array(repeating: $0, count: word.count))) }
            for letter in fitting { scores[sign, default: [:]][letter, default: 0] += count }
            if !fitting.isEmpty { totals[sign, default: 0] += count }
        }
        for (sign, scores) in scores {
            var best: (letter: String, score: Int)?
            for letter in Self.candidates {
                if let score = scores[letter], score > best?.score ?? 0 { best = (letter, score) }
            }
            guard let best, best.score >= Self.fewWords, Double(best.score) >= Self.agreement * Double(totals[sign] ?? 0) else { continue }
            known[sign] = best.letter
        }
    }

    // MARK: Sözcük

    private mutating func repair(_ word: [Unicode.Scalar]) -> Repair? {
        let key = Self.key(word)
        // "•" yerine gelen işaret sözcüğe yapışmış olabilir: "�Madde".
        if Self.isBroken(word[0]), word.count > 2, word[1].properties.isUppercase, word[2].properties.isLowercase { return nil }
        if let repair = repairs[key] { return repair }
        let repair = search(key)
        repairs[key] = .some(repair)
        return repair
    }

    private mutating func search(_ word: [Unicode.Scalar]) -> Repair? {
        let signs = word.filter(Self.isBroken)
        var letters = signs.compactMap { known[$0] }
        let isKnown = letters.count == signs.count
        if isKnown {
            guard word.count > 1 else { return Repair(letters: letters, isCertain: true) }
            var frequency = words.frequency(of: Self.replacing(word, with: letters))
            // Sözcük başındaki işaret "İ"nin de yerine geçebilir: "�stanbul". "ın" ile "in" gibi ikisi de sık olanlar kalır.
            if Self.isBroken(word[0]), letters[0] == "ı" {
                let other = ["i"] + letters.dropFirst()
                if let another = words.frequency(of: Self.replacing(word, with: other)), another > (frequency ?? 0) + Self.common {
                    letters = other
                    frequency = another
                }
            }
            if frequency != nil { return Repair(letters: letters, isCertain: true) }
            // Sözcüğün başındaki ya da sonundaki işaret harf değildir: "kitap�".
            if isMarkedWord(word) { return nil }
            if isPossessive(word, letters) { return Repair(letters: ["’"], isCertain: true) }
        }
        if let likely = likeliest(word, signs: signs.count) { return Repair(letters: likely, isCertain: false) }
        // Özel ad gibi listede olmayan sözcükte belgenin harfi kullanılır.
        return isKnown && !isMarkedWord(word) ? Repair(letters: letters, isCertain: true) : nil
    }

    /// Bozuk harfleri bir ya da iki olan sözcüğün en sık geçen karşılığı.
    private mutating func likeliest(_ word: [Unicode.Scalar], signs: Int) -> [String]? {
        var choices: [[String]] = []
        if signs == 1 {
            choices = Self.candidates.map { [$0] }
        } else if signs == 2, pairsLeft > 0 {
            pairsLeft -= 1
            choices = Self.candidates.flatMap { first in Self.candidates.map { [first, $0] } }
        }
        var best: (letters: [String], frequency: Float)?
        for letters in choices {
            guard let frequency = words.frequency(of: Self.replacing(word, with: letters)), frequency >= Self.common else { continue }
            if frequency > best?.frequency ?? 0 { best = (letters, frequency) }
        }
        return best?.letters
    }

    /// Bilinen bir sözcüğün yalnızca başında ya da sonunda işaret mi var?
    private func isMarkedWord(_ word: [Unicode.Scalar]) -> Bool {
        let core = word.drop(while: Self.isBroken)
        let whole = core.prefix { !Self.isBroken($0) }
        return whole.count < word.count && core.dropFirst(whole.count).allSatisfy(Self.isBroken) && isCommon(Self.replacing(Array(whole), with: []))
    }

    /// Türkçede "ı" bir ünlünün yanına gelmez; orada kesme işareti bozulmuştur: "Avrupa�nın".
    private func isPossessive(_ word: [Unicode.Scalar], _ letters: [String]) -> Bool {
        guard letters.count == 1, "ıi".contains(letters[0]), let place = word.firstIndex(where: Self.isBroken), place >= 2 else { return false }
        return Self.vowels.contains(word[place - 1]) && word[(place + 1)...].contains(where: Self.vowels.contains)
            && isCommon(Self.replacing(Array(word[..<place]), with: []))
    }

    private func isCommon(_ word: [UInt8]) -> Bool { words.frequency(of: word).map { $0 >= Self.common } ?? false }

    // MARK: Yazı

    /// Harf yerine gelen karakterler: "�", denetim karakterleri ve yazı tipinin kendine ayırdığı numaralar.
    static func isBroken(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0xFFFD, 0...0x08, 0x0E...0x1F, 0x7F...0x84, 0x86...0x9F, 0xE000...0xF8FF: true
        default: false
        }
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .nonspacingMark, .spacingMark: true
        default: false
        }
    }

    /// İçinde bozuk harf olan sözcüklerin yerleri. Tek başına duran işaret madde imi olabilir; yalnızca "Ali’�" gibi ekse harftir.
    private static func runs(_ text: [Unicode.Scalar]) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var start = 0
        while start < text.count {
            var end = start
            var (hasLetter, hasBroken) = (false, false)
            while end < text.count {
                let isSign = isBroken(text[end])
                guard isSign || isLetter(text[end]) else { break }
                if isSign { hasBroken = true } else { hasLetter = true }
                end += 1
            }
            let isSuffix = end - start == 1 && start > 1 && "'’".unicodeScalars.contains(text[start - 1]) && isLetter(text[start - 2])
            if hasBroken, hasLetter || isSuffix { result.append(start..<end) }
            start = end + 1
        }
        return result
    }

    private static func hasBrokenInside(_ word: [Unicode.Scalar]) -> Bool {
        guard let first = word.firstIndex(where: isLetter), let last = word.lastIndex(where: isLetter) else { return false }
        return word[first...last].contains(where: isBroken)
    }

    /// Sözcüğün küçük harfli, aranacak hâli; işaretlerin sayısı ve sırası değişmez.
    private static func key(_ word: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var text = String.UnicodeScalarView()
        // Foundation'ın aşağıdaki işlevleri yazıyı sıfır karakterinde keser; yerine kullanılmayan bir numara konur.
        text.append(contentsOf: word.map { $0 == "\0" ? "\u{F8F0}" : $0 })
        return Array(String(text).precomposedStringWithCompatibilityMapping.lowercased(with: turkish).unicodeScalars)
    }

    /// Bozuk harflerin yerine sırayla `letters` konmuş sözcük.
    private static func replacing(_ word: [Unicode.Scalar], with letters: [String]) -> [UInt8] {
        var next = letters.makeIterator()
        return word.flatMap { Array((isBroken($0) ? next.next() ?? "" : String($0)).utf8) }
    }

    private static func applying(_ letters: [String], to word: [Unicode.Scalar], startsSentence: Bool) -> String {
        let sound = word.filter { !isBroken($0) }
        let isUpper = sound.count > 1 && sound.allSatisfy { !$0.properties.isLowercase }
        var next = letters.makeIterator()
        var result = ""
        for (index, scalar) in word.enumerated() {
            guard isBroken(scalar) else {
                result.unicodeScalars.append(scalar)
                continue
            }
            let letter = next.next() ?? ""
            // Cümle ortasındaki büyük harf bilinemez ("�stanbul"); küçük yazılır, aynı okunur.
            if isUpper {
                result += letter.uppercased(with: turkish)
            } else if index == 0, startsSentence {
                result += letter.prefix(1).uppercased(with: turkish) + letter.dropFirst()
            } else {
                result += letter
            }
        }
        return result
    }
}

/// Hiç gelmeyen harfler. iOS, PDF'te karşılığı yazmayan harfi bazı yazı tiplerinde sessizce atlar: "Kitabı" yerine "Kitab".
/// Türkçe bir yazıda hiç "ı" ya da hiç "ş" bulunmamasından anlaşılır.
struct LostLetters {
    /// Türkçede bu harflerin bütün harfler içindeki payı, en az.
    private static let shares: [(letter: Character, share: Double)] = [
        ("ı", 0.045), ("i", 0.08), ("ş", 0.015), ("ğ", 0.01), ("ü", 0.016), ("ö", 0.007), ("ç", 0.01),
    ]
    /// Yazı, harfin en az bu kadar geçmesi beklenecek uzunlukta olmalı.
    private static let leastExpected = 12.0

    private let letters: [Character]
    private let share: Double

    /// Bir şey eksik değilse `nil`.
    init?(in pages: [[String]]) {
        let (counts, total) = Self.count(pages.joined())
        let lost = Self.shares.filter {
            let expected = $0.share * Double(total)
            return expected >= Self.leastExpected && Double(counts[$0.letter] ?? 0) < expected / 10
        }
        guard !lost.isEmpty else { return nil }
        letters = lost.map(\.letter)
        share = lost.reduce(0) { $0 + $1.share }
    }

    /// Sayfanın resminde eksik harfler var mı? Yoksa yazı gerçekten böyledir: işaretsiz harflerle yazılmış bir belge gibi.
    func areFound(in picture: [String], of page: [String]) -> Bool {
        let (counts, total) = Self.count(picture)
        let own = Double(Self.count(page).total)
        let found = letters.reduce(0) { $0 + (counts[$1] ?? 0) }
        return Double(found) >= max(1, share * own / 2) && Double(total) >= own * (1 + share / 3)
    }

    private static func count(_ lines: some Sequence<String>) -> (counts: [Character: Int], total: Int) {
        var counts: [Character: Int] = [:]
        var total = 0
        for line in lines {
            for character in line.precomposedStringWithCanonicalMapping where character.isLetter {
                total += 1
                switch character {
                case "ı", "I": counts["ı", default: 0] += 1
                case "i", "İ": counts["i", default: 0] += 1
                case "ş", "Ş": counts["ş", default: 0] += 1
                case "ğ", "Ğ": counts["ğ", default: 0] += 1
                case "ü", "Ü": counts["ü", default: 0] += 1
                case "ö", "Ö": counts["ö", default: 0] += 1
                case "ç", "Ç": counts["ç", default: 0] += 1
                default: break
                }
            }
        }
        return (counts, total)
    }
}
