import Foundation
import NaturalLanguage

/// Resimden okunan Türkçe yazıdaki harf karışıklıklarını düzeltir. iOS harflerin çoğunu doğru okur ama Türkçede hep
/// aynı yerlerde şaşırır: "rüzgår", "Istanbul", "ağzındakı", "1lık". Okunan sözcük, benzer harflerle yazılan ve çok
/// daha sık geçen bir sözcük varsa ona çevrilir; bilinen ve sıradan sözcüklere, yabancı adlara dokunulmaz.
struct ScanSpelling {
    /// Okunan satır ve aynı satırın başka okunuşları.
    struct Line {
        var text: String
        var alternatives: [String] = []
    }

    private struct Confusion {
        let with: [UInt8]
        let cost: Float
    }

    // Aşağıdaki sayılar, 23 sayfalık öykünün sekiz ayrı baskı ve tarama kalitesindeki okunuşlarıyla ayarlandı.
    /// Bir birimlik harf farkına, sıklıkta bu kadar üstünlük gerekir (ikili logaritma: 7, 128 kat).
    private static let weight: Float = 7
    /// Adlar listede daha seyrektir; başka bir sözcüğe dönüşmesinler.
    private static let nameWeight: Float = 10.5
    /// Listede bulunmayan sözcüğün sıklığı.
    private static let unknown: Float = 1
    /// Bilinmeyen sözcük bir de ünlü uyumunu bozuyorsa: "eşığe".
    private static let unlikely: Float = -1
    private static let mostFrequent: Float = 23
    /// Sözcüğün başka okunuşunda da görülen değişiklik daha inandırıcıdır.
    private static let seenShare: Float = 0.35
    /// Benzer harfler tablosunda olmayan, yalnızca başka okunuşta görülen farkın harf başına bedeli.
    private static let seenCost: Float = 0.36
    /// Büyük I ve İ sürekli karışır.
    private static let capitalCost: Float = 0.3
    private static let mostChanges = 3
    /// Büyük harfli yazıda her "I" ayrı bir karışıklıktır.
    private static let mostCapitalChanges = 5
    /// Çizgi ve barkodlardan okunan uzun diziler sözcük değildir.
    private static let longest = 30
    /// Harflerinin bütün işaretleri birden kaybolan sözcük: "cocugun", "BOLUM".
    private static let unmarkedCost: Float = 1
    private static let mostUnmarked = 9
    /// "olum" gibi işaretsiz de bu kadar sık geçen sözcük, küçük harfle yazılmışsa olduğu gibi kalır.
    private static let plain: Float = 8
    /// Bundan seyrek sözcük yanlış okunmuş olabilir.
    private static let rare: Float = 7

    /// Karıştırılan harfler. Şapkalı harf şapkasızına çevrilmez; kitaptaki yazılış kalır.
    private static let confusions: [Character: [Confusion]] = {
        var result: [Character: [Confusion]] = [:]
        func add(_ from: Character, _ to: String, _ cost: Float) { result[from, default: []].append(Confusion(with: Array(to.utf8), cost: cost)) }
        func pair(_ a: Character, _ b: Character, _ cost: Float) {
            if !"âîû".contains(a) { add(a, String(b), cost) }
            if !"âîû".contains(b) { add(b, String(a), cost) }
        }
        for (a, b) in zip("ısgcouaui", "işğçöüâûî") { pair(a, b, 1) }
        for a in "åäáàã" {
            add(a, "â", 0.2)
            add(a, "a", 0.8)
        }
        for letters in ["lı", "li", "ec", "mn", "hb", "tl", "rn", "hl", "ıt", "tr", "fı", "ei", "oc", "vy", "ao", "ae", "jy", "sş", "dc", "ce", "çş", "şg", "zr", "ho"] {
            pair(letters.first!, letters.last!, 2)
        }
        for (from, to, cost) in [
            ("1", "ı", 0.2), ("1", "i", 0.6), ("1", "l", 0.8), ("0", "o", 0.3), ("5", "s", 1), ("|", "ı", 0.3), ("|", "l", 0.5),
            ("m", "ın", 2.2), ("m", "ım", 2.5), ("m", "rı", 3), ("n", "rı", 2.2), ("w", "vv", 2), ("h", "lı", 2), ("q", "ğ", 1),
            ("ñ", "n", 0.5), ("ý", "y", 0.3), ("ė", "e", 0.3),
        ] as [(Character, String, Float)] { add(from, to, cost) }
        return result
    }()
    /// İki harf olarak okunan tek harf: "yürüdüi", "büüyük".
    private static let doubles: [String: [UInt8]] = ["üi": "ü", "iü": "ü", "üü": "ü", "ii": "ü", "ıi": "ı", "iı": "ı", "ıı": "ı", "rn": "m", "ğg": "ğ"]
        .mapValues { Array($0.utf8) }
    private static let doubleCost: Float = 1.5

    private let words: TurkishWords
    private var frequencies: [[UInt8]: Float?] = [:]
    private var fixes: [String: String] = [:]

    init(words: TurkishWords) { self.words = words }

    static func isTurkish(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.dominantLanguage == .turkish
    }

    // MARK: Sayfa

    /// Sayfanın düzeltilmiş satırları; satır sayısı değişmez.
    mutating func corrected(_ lines: [Line]) -> [String] {
        var pieces = lines.map { Self.pieces($0.text) }
        for index in lines.indices {
            let count = pieces[index].filter(\.isWord).count
            let others = lines[index].alternatives.map { Self.pieces($0).filter(\.isWord).map(\.text) }.filter { $0.count == count }
            var number = 0
            for place in pieces[index].indices where pieces[index][place].isWord {
                defer { number += 1 }
                // Satır sonunda bölünmüş sözcük, devamıyla birlikte ele alınır; devamı ayrıca düzeltilmez.
                if index + 1 < lines.count, Self.isHyphenated(pieces[index], at: place), pieces[index + 1].first?.isWord == true {
                    let (head, tail) = (pieces[index][place].text, pieces[index + 1][0].text)
                    let whole = fixed(head + tail, others: [])
                    if whole.count == head.count + tail.count {
                        pieces[index][place].text = String(whole.prefix(head.count))
                        pieces[index + 1][0].text = String(whole.dropFirst(head.count))
                    }
                } else if place == 0, index > 0, let last = pieces[index - 1].lastIndex(where: \.isWord), Self.isHyphenated(pieces[index - 1], at: last) {
                    continue
                } else if place == 0 || !Self.isApostrophe(pieces[index][place - 1].text.last) {
                    pieces[index][place].text = fixed(pieces[index][place].text, others: others.map { $0[number] })
                }
            }
        }
        return pieces.map { $0.map(\.text).joined() }
    }

    /// Bilinmeyen ya da çok seyrek sözcüklerin sayısı.
    mutating func doubtful(_ lines: [String]) -> Int { lines.reduce(0) { $0 + doubtful($1) } }

    private mutating func doubtful(_ line: String) -> Int {
        Self.pieces(line).filter { piece in
            piece.isWord && piece.text.count > 2 && piece.text.contains(where: \.isLetter)
                && (frequency(Array(Self.lowercased(piece.text).utf8)) ?? 0) < Self.rare
        }.count
    }

    /// Satırın iki okunuşundan şüphelisi az olan asıl sayılır, öbürü seçenek olarak kalır.
    mutating func merged(_ line: Line, with other: String) -> Line {
        // Kısa okunuş şüpheli sözcüğü kaçırmış, uzun okunuş aynı hizadaki ayrı parçayı da almış olabilir.
        guard abs(other.count - line.text.count) <= 3, doubtful(other) + penalty(other, line.text) < doubtful(line.text) + penalty(line.text, other) else {
            return Line(text: line.text, alternatives: [other] + line.alternatives)
        }
        return Line(text: other, alternatives: [line.text] + line.alternatives)
    }

    /// iOS bazen bir satırın Türkçe harflerini topluca düz harfe çevirir: "igil igil akan urmagin". Tersi olmaz.
    private func penalty(_ text: String, _ other: String) -> Int {
        func marks(_ text: String) -> Int { text.filter { "ğşçöüĞŞÇÖÜ".contains($0) }.count }
        return marks(other) - marks(text) >= 3 ? 2 : 0
    }

    // MARK: Sözcük

    private struct Piece {
        var text: String
        let isWord: Bool
    }

    /// Satırı sözcüklere ve aradaki noktalamaya böler; birleştirilince aynı satır çıkar.
    private static func pieces(_ text: String) -> [Piece] {
        var result: [Piece] = []
        for character in text {
            let isWord = character.isLetter || character.isNumber || character == "|"
            if let last = result.last, last.isWord == isWord {
                result[result.count - 1].text.append(character)
            } else {
                result.append(Piece(text: String(character), isWord: isWord))
            }
        }
        return result
    }

    private static func isHyphenated(_ pieces: [Piece], at place: Int) -> Bool {
        place == pieces.count - 2 && ["-", "\u{2010}"].contains(pieces[place + 1].text)
    }

    /// Kesme işaretinden sonraki ek kısadır, tek başına bir sözcük sayılmaz.
    private static func isApostrophe(_ character: Character?) -> Bool { character.map { "'’‘".contains($0) } ?? false }

    private static func lowercased(_ word: String) -> String { word.lowercased(with: Locale(identifier: "tr_TR")) }

    private mutating func frequency(_ word: [UInt8]) -> Float? {
        if let answer = frequencies[word] { return answer }
        let answer = words.frequency(of: word)
        frequencies[word] = .some(answer)
        return answer
    }

    private mutating func fixed(_ word: String, others: [String]) -> String {
        guard (2...Self.longest).contains(word.count), word.contains(where: \.isLetter), !Self.isRomanNumeral(word) else { return word }
        // "A1", "1957", "2B" sözcük değildir; içine tek tük "1" karışmış olan sözcüktür: "vard1".
        let digits = word.filter { !$0.isLetter }
        guard digits.allSatisfy({ "105|".contains($0) }), digits.isEmpty || word.filter(\.isLetter).count >= 2 else { return word }

        let own = Self.lowercased(word)
        let seen = Set(others.map(Self.lowercased)).subtracting([own])
        // Başka okunuşlar her yerde aynı olmaz; yalnızca onlarsız bulunan sonuç saklanır.
        if seen.isEmpty, let fix = fixes[word] { return fix }
        let fix = search(word, own, seen)
        if seen.isEmpty { fixes[word] = fix }
        return fix
    }

    private mutating func search(_ word: String, _ own: String, _ seen: Set<String>) -> String {
        guard !words.isUndottedName(word) else { return word }
        let isUpper = !word.contains(where: \.isLowercase)
        let isName = !isUpper && word.first?.isUppercase == true
        let weight = isName ? Self.nameWeight : Self.weight
        var best = own
        let least = Self.breaksHarmony(own) ? Self.unlikely : Self.unknown
        var bestScore = max(frequency(Array(own.utf8)) ?? least, least)

        // En sık sözcüğün bile kapatamayacağı farklar hiç denenmez; "ve", "bir" gibi sözcükler böylece bedavaya geçer.
        let limit = (Self.mostFrequent - bestScore) / weight
        let seenBytes = Set(seen.map { Array($0.utf8) })
        var tried: [[UInt8]: Float] = [:]
        // Başka okunuşta görülen fark ucuzladığı için onlarda sınır daha geniştir.
        Self.variants(of: Array(own), startsWithI: word.first == "I" || word.first == "İ", isUpper: isUpper, limit: seen.isEmpty ? limit : min(4, limit / Self.seenShare)) { variant, cost in
            let cost = seenBytes.contains(variant) ? cost * Self.seenShare : cost
            if cost <= limit, cost < tried[variant] ?? .infinity { tried[variant] = cost }
        }
        if limit >= Self.unmarkedCost, isUpper || bestScore < Self.plain {
            for variant in Self.marked(own, isUpper: isUpper) where tried[variant] ?? .infinity > Self.unmarkedCost { tried[variant] = Self.unmarkedCost }
        }
        for (variant, cost) in tried {
            guard let frequency = frequency(variant) else { continue }
            let score = frequency - weight * cost
            let text = String(decoding: variant, as: UTF8.self)
            // Eşitlikte sonuç sözlük sırasına bağlı kalmasın.
            if text != own, score > bestScore || (score == bestScore && best != own && text < best) { (best, bestScore) = (text, score) }
        }
        for other in seen.sorted() {
            guard abs(other.count - own.count) <= 2, let frequency = frequency(Array(other.utf8)) else { continue }
            let distance = Self.distance(other, own)
            // Başka okunuş bir harfi kaçırmış olabilir; bilinen sözcük kısaltılmaz.
            guard distance <= max(1, own.count / 3), other.count >= own.count || self.frequency(Array(own.utf8)) == nil else { continue }
            let score = frequency - weight * Self.seenCost * Float(distance)
            if score > bestScore { (best, bestScore) = (other, score) }
        }
        guard best != own else { return Self.withoutRings(word) }

        let turkish = Locale(identifier: "tr_TR")
        if isUpper { return best.uppercased(with: turkish) }
        return isName ? String(best.prefix(1)).uppercased(with: turkish) + best.dropFirst() : best
    }

    /// Benzer harflerin değiştirildiği bütün yazılışlar, bedelleriyle.
    private static func variants(
        of letters: [Character], startsWithI: Bool, isUpper: Bool, limit: Float, _ found: (_ variant: [UInt8], _ cost: Float) -> Void
    ) {
        let own = letters.map { Array(String($0).utf8) }
        let choices = letters.enumerated().map { index, letter in
            (confusions[letter] ?? []).map { choice in
                let isDot = letter == "ı" && choice.with == Array("i".utf8) || letter == "i" && choice.with == Array("ı".utf8)
                return isDot && (isUpper || (index == 0 && startsWithI)) ? Confusion(with: choice.with, cost: capitalCost) : choice
            }
        }
        var built: [UInt8] = []
        func visit(_ index: Int, _ cost: Float, _ changes: Int) {
            guard index < letters.count else {
                if changes > 0 { found(built, cost) }
                return
            }
            let length = built.count
            func step(_ bytes: [UInt8], _ next: Int, _ cost: Float, _ changes: Int) {
                built += bytes
                visit(next, cost, changes)
                built.removeSubrange(length...)
            }
            step(own[index], index + 1, cost, changes)
            guard changes < (isUpper ? mostCapitalChanges : mostChanges) else { return }
            for choice in choices[index] where cost + choice.cost <= limit { step(choice.with, index + 1, cost + choice.cost, changes + 1) }
            if index + 1 < letters.count, cost + doubleCost <= limit, let single = doubles[String(letters[index...(index + 1)])] {
                step(single, index + 2, cost + doubleCost, changes + 1)
            }
        }
        visit(0, 0, 0)
    }

    /// Tek işareti bile olmayan sözcüğün bütün işaretli yazılışları. Büyük harfli "I" da işaretini yitirmiş olabilir.
    private static func marked(_ word: String, isUpper: Bool) -> [[UInt8]] {
        let marks: [Character: String] = ["i": "ı", "g": "ğ", "s": "ş", "c": "ç", "o": "ö", "u": "ü"]
        let letters = Array(isUpper ? word.replacingOccurrences(of: "ı", with: "i") : word)
        guard letters.allSatisfy({ $0.isASCII && $0.isLetter }), (2...mostUnmarked).contains(letters.filter { marks[$0] != nil }.count) else { return [] }
        var result: [[UInt8]] = [[]]
        for letter in letters {
            let plain = Array(String(letter).utf8)
            let other = marks[letter].map { Array($0.utf8) }
            result = result.flatMap { start in [start + plain] + (other.map { [start + $0] } ?? []) }
        }
        return result
    }

    /// Bulunamayan sözcükte de "å" ve "ä" neredeyse her zaman "â"dır; Türkçede k, g, l ve h'den sonra gelir.
    /// "Käthe" gibi adlar kalır.
    private static func withoutRings(_ word: String) -> String {
        guard word.first?.isUppercase != true || word.contains("å") else { return word }
        var result = ""
        for letter in word { result.append("åä".contains(letter) && result.last.map { "kglhKGLH".contains($0) } == true ? "â" : letter) }
        return result
    }

    /// "XVI", "III"; "MI", "DIL" gibi sözcükler sayılmaz.
    private static func isRomanNumeral(_ word: String) -> Bool {
        word.allSatisfy { "IVXLCDM".contains($0) } && (word.contains { "VX".contains($0) } || word.allSatisfy { $0 == "I" })
    }

    /// "ı" ile "e, i, ö, ü" yan yana hecelerde bulunmaz.
    private static func breaksHarmony(_ word: String) -> Bool {
        let vowels = word.filter { "aıoueiöü".contains($0) }
        return zip(vowels, vowels.dropFirst()).contains { ($0 == "ı" && "eiöü".contains($1)) || ($1 == "ı" && "eiöü".contains($0)) }
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let (a, b) = (Array(a), Array(b))
        var row = Array(0...b.count)
        for i in a.indices {
            var diagonal = row[0]
            row[0] = i + 1
            for j in b.indices {
                let value = min(row[j + 1] + 1, row[j] + 1, diagonal + (a[i] == b[j] ? 0 : 1))
                diagonal = row[j + 1]
                row[j + 1] = value
            }
        }
        return row[b.count]
    }
}
