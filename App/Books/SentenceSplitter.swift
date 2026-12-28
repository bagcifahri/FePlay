import Foundation
import NaturalLanguage

/// Paragrafı cümlelere böler. iOS'un böldüğü yerlerden kısaltma, baş harf ve sıra sayısı olanları birleştirir;
/// yoksa "Prof. Dr. Ayşe" ya da "II. Mahmut" ortasında durulurdu.
struct SentenceSplitter {
    /// Noktalaması olmayan uzun bir yazı tek parça okunursa içinde gezinilemez.
    private static let limit = 600

    private static let abbreviations: Set = [
        "dr", "prof", "doç", "yrd", "öğr", "gör", "arş", "uzm", "av", "müh", "mim", "ecz", "org", "alb", "yzb", "tğm",
        "sn", "hz", "bkz", "örn", "çev", "ed", "no", "nr", "cad", "sok", "mah", "apt", "st", "mr", "mrs",
        "ms", "jr", "sf", "ss", "şt", "ltd", "vol",
    ]
    private static let turkish = Locale(identifier: "tr_TR")

    private let tokenizer = NLTokenizer(unit: .sentence)

    init(language: String?) {
        if let language { tokenizer.setLanguage(NLLanguage(rawValue: language)) }
    }

    /// Cümleler ile paragraftaki yerleri (UTF-16). Harf ya da rakam içermeyenler atlanır.
    func split(_ paragraph: String) -> [(location: Int, text: String)] {
        tokenizer.string = paragraph
        var ranges: [Range<String.Index>] = []
        tokenizer.enumerateTokens(in: paragraph.startIndex..<paragraph.endIndex) { range, _ in
            if let last = ranges.last, Self.endsWithAbbreviation(paragraph[last]) {
                ranges[ranges.count - 1] = last.lowerBound..<range.upperBound
            } else {
                ranges.append(range)
            }
            return true
        }
        return ranges.flatMap { Self.atEllipses(paragraph[$0]) }.flatMap(Self.pieces).compactMap { piece in
            guard piece.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
            var piece = piece
            while piece.first?.isWhitespace == true { piece.removeFirst() }
            while piece.last?.isWhitespace == true { piece.removeLast() }
            return (piece.startIndex.utf16Offset(in: paragraph), String(piece))
        }
    }

    static func endsWithAbbreviation(_ sentence: Substring) -> Bool {
        var sentence = sentence
        while sentence.last?.isWhitespace == true { sentence.removeLast() }
        guard sentence.last == "." else { return false }
        let word = sentence.dropLast().reversed().prefix { !$0.isWhitespace && !"(“\"'".contains($0) }.reversed()
        guard !word.isEmpty else { return false }
        let text = String(word)
        if abbreviations.contains(text.lowercased(with: turkish)) { return true }
        // "M. Kemal", "T.C. Ziraat"
        let letters = text.split(separator: ".")
        if !letters.isEmpty, letters.allSatisfy({ $0.count == 1 && $0.first?.isUppercase == true }) { return true }
        // "II. Mahmut", "20. Yüzyıl"
        return text.allSatisfy { "IVXLC".contains($0) } || (text.count <= 3 && text.allSatisfy(\.isNumber))
    }

    /// iOS "Gitti… Kaldı." yazısını tek cümle sayıyor. Üç noktadan sonra büyük harf geliyorsa yeni cümledir.
    private static func atEllipses(_ sentence: Substring) -> [Substring] {
        guard sentence.contains("…") || sentence.contains("...") else { return [sentence] }
        var pieces: [Substring] = []
        var rest = sentence
        while let dots = rest.firstRange(of: #/(?:…|\.{3,})["”’»)]*\s+(?=["“‘«(–—-]*\s*\p{Lu})/#) {
            pieces.append(rest[..<dots.upperBound])
            rest = rest[dots.upperBound...]
        }
        return pieces + [rest]
    }

    /// Çok uzun cümleyi virgülden, o da yoksa boşluktan böler.
    private static func pieces(of sentence: Substring) -> [Substring] {
        var pieces: [Substring] = []
        var rest = sentence
        while let cut = rest.index(rest.startIndex, offsetBy: limit, limitedBy: rest.endIndex), cut < rest.endIndex {
            let head = rest[..<cut]
            let end = head.lastIndex { ",;:".contains($0) } ?? head.lastIndex(where: \.isWhitespace)
            guard let end, end > rest.startIndex else { break }
            let next = rest.index(after: end)
            pieces.append(rest[..<next])
            rest = rest[next...]
        }
        return pieces + [rest]
    }
}
