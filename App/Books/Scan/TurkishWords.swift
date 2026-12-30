import Foundation

/// Türkçe sözcüklerin ne sıklıkta geçtiği. iOS'un Türkçe yazım sözlüğü "üstünde"yi bile bilmediği için liste uygulamayla
/// gelir; `scripts/sozluk.py` oluşturur. Listede olmayan ekli sözcüğün sıklığı, kökünden ve ekinden tahmin edilir.
struct TurkishWords: Sendable {
    static let shared = TurkishWords(bundle: .main)

    /// Kökü bundan seyrek olan sözcük tahmin edilmez.
    private static let rareStem: Float = 5.5
    private static let space = UInt8(ascii: " ")
    private static let newline = UInt8(ascii: "\n")

    /// Son ünlünün ek seçimindeki türü. İki baytlı harflerin anahtarı iki baytıdır.
    private static let vowels: [UInt16: UInt8] = {
        var result: [UInt16: UInt8] = [:]
        for (letters, kind) in [("aı", "a"), ("ou", "o"), ("eiâî", "e"), ("öüû", "ö")] {
            for letter in letters { result[key(Array(String(letter).utf8)[...])] = UInt8(truncatingIfNeeded: kind.utf8.last!) }
        }
        return result
    }()

    /// "sözcük sıklık" satırları, bayt sırasında; ikili aramayla okunur.
    private let words: [UInt8]
    /// Anahtar: kökün türü, ünlüyle bitip bitmediği ve ek.
    private let suffixes: [[UInt8]: Float]
    /// "Isabelle", "Ingrid" gibi noktasız I ile yazılan yabancı adlar, küçük harfle.
    private let undotted: Set<Substring>

    init?(bundle: Bundle) {
        guard
            let words = bundle.url(forResource: "sozcukler-tr", withExtension: "txt").flatMap({ try? Data(contentsOf: $0) }),
            let suffixes = bundle.url(forResource: "ekler-tr", withExtension: "txt").flatMap({ try? String(contentsOf: $0, encoding: .utf8) }),
            let undotted = bundle.url(forResource: "noktasiz-adlar", withExtension: "txt").flatMap({ try? String(contentsOf: $0, encoding: .utf8) })
        else {
            NSLog("FePlay: sözcük listesi açılamadı")
            return nil
        }
        self.words = Array(words)
        self.undotted = Set(undotted.split(separator: "\n"))
        var table: [[UInt8]: Float] = [:]
        for line in suffixes.split(separator: "\n") {
            guard let space = line.lastIndex(of: " "), let score = Float(line[line.index(after: space)...]), let kind = line.first else { continue }
            let rest = line[line.index(after: line.startIndex)..<space]
            table[[UInt8(truncatingIfNeeded: kind == "ö" ? "ö".utf8.last! : kind.utf8.first!)] + Array(rest.utf8)] = score
        }
        self.suffixes = table
    }

    /// Küçük harfli sözcüğün sıklığı: milyarda geçiş sayısının ikili logaritması. Hiç bilinmiyorsa `nil`.
    func frequency(of word: [UInt8]) -> Float? {
        var best = listed(word[...])
        var letters = 0
        var kind: UInt8 = UInt8(ascii: "x")
        var endsWithVowel = false
        var index = 0
        while index < word.count {
            var end = index + 1
            while end < word.count, word[end] & 0xC0 == 0x80 { end += 1 }
            let vowel = Self.vowels[Self.key(word[index..<end])]
            if let vowel { kind = vowel }
            endsWithVowel = vowel != nil
            letters += 1
            index = end
            guard letters >= 3, index < word.count else { continue }
            guard let share = suffixes[[kind, UInt8(ascii: endsWithVowel ? "+" : "-")] + word[index...]] else { continue }
            // Aramadan önce, sonucu geçemeyecek ekler elenir.
            guard let stem = listed(word[..<index]), stem >= Self.rareStem else { continue }
            best = max(best ?? -.infinity, stem + share)
        }
        return best
    }

    func isUndottedName(_ word: String) -> Bool {
        word.first == "I" && undotted.contains("i" + word.dropFirst().lowercased(with: Locale(identifier: "en_US")))
    }

    func frequency(of word: String) -> Float? { frequency(of: Array(word.utf8)) }

    private static func key(_ letter: ArraySlice<UInt8>) -> UInt16 {
        letter.reduce(0) { $0 << 8 | UInt16($1) }
    }

    private func listed(_ word: ArraySlice<UInt8>) -> Float? {
        words.withUnsafeBufferPointer { words in
            var (low, high) = (0, words.count)
            while low < high {
                // Ortadaki satırın başı ve sonu.
                var start = (low + high) / 2
                while start > low, words[start - 1] != Self.newline { start -= 1 }
                var place = start
                var order = 0
                for byte in word {
                    order = Int(words[place]) - Int(byte)
                    if order != 0 { break }
                    place += 1
                }
                if order == 0 {
                    if words[place] == Self.space { return Float(Int(words[place + 1]) - 48) / 1.5 }
                    order = 1
                }
                if order < 0 {
                    while words[place] != Self.newline { place += 1 }
                    low = place + 1
                } else {
                    high = start
                }
            }
            return nil
        }
    }
}
