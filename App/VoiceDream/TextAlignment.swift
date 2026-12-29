import Foundation

/// Aynı kitabın iki ayrı uygulamada çıkarılmış yazısını eşleştirir. Satır sonları, boşluklar ve sayfa başlıkları farklı olabildiği
/// için yalnızca harf ve rakamlara bakılır.
struct TextAlignment {
    private struct Letters {
        private(set) var letters: [UInt32] = []
        /// Her harfin yazıdaki yeri (UTF-16).
        private(set) var places: [Int] = []

        init(_ parts: [(text: String, start: Int)]) {
            var folded: [Unicode.Scalar: UInt32] = [:]
            for part in parts {
                var place = part.start
                for scalar in part.text.unicodeScalars {
                    defer { place += scalar.value > 0xFFFF ? 2 : 1 }
                    let properties = scalar.properties
                    guard properties.isAlphabetic || properties.numericType != nil else { continue }
                    let letter = folded[scalar] ?? Book.folded(String(scalar)).unicodeScalars.first?.value ?? scalar.value
                    folded[scalar] = letter
                    letters.append(letter)
                    places.append(place)
                }
            }
        }
    }

    /// Aranan söz bu kadar harftir.
    private static let length = 40

    private let source: Letters
    private let target: Letters
    private let book: Book

    /// `text`, kitabın öteki uygulamadaki yazısıdır.
    init(_ text: String, to book: Book) {
        self.book = book
        source = Letters([(text, 0)])
        target = Letters(book.sentences.map { ($0.text, $0.start) })
    }

    /// Öteki yazıdaki yerin kitaptaki karşılığı. Sözler bulunamazsa oranla tahmin edilir.
    func offset(matching place: Int) -> Int {
        guard !target.letters.isEmpty, let next = source.places.firstIndex(notBefore: place) else { return place > 0 ? book.length : 0 }
        let expected = Int(Double(next) * Double(target.letters.count) / Double(source.letters.count))
        let length = min(Self.length, source.letters.count, target.letters.count)
        // Tam oradaki söz iki yazıda farklı çıkmış olabilir; o zaman çevresindekiler aranır.
        for step in 0..<40 {
            for shift in step == 0 ? [0] : [step * Self.length, -step * Self.length] {
                let start = min(max(0, next + shift), source.letters.count - length)
                guard let found = self.place(of: source.letters[start..<(start + length)], near: expected + start - next) else { continue }
                return offset(ofLetter: found + next - start)
            }
        }
        return offset(ofLetter: expected)
    }

    private func offset(ofLetter index: Int) -> Int {
        book.wordStart(at: target.places[min(max(0, index), target.places.count - 1)])
    }

    /// Söz kitapta birkaç kez geçiyorsa beklenen yere en yakını.
    private func place(of words: ArraySlice<UInt32>, near expected: Int) -> Int? {
        let letters = target.letters
        let last = letters.count - words.count
        let middle = min(max(0, expected), last)
        func matches(_ start: Int) -> Bool {
            letters[start] == words[words.startIndex] && letters[start..<(start + words.count)].elementsEqual(words)
        }
        for distance in 0...max(middle, last - middle) {
            if middle + distance <= last, matches(middle + distance) { return middle + distance }
            if distance > 0, middle - distance >= 0, matches(middle - distance) { return middle - distance }
        }
        return nil
    }
}

private extension Array where Element == Int {
    /// Sıralı dizide `value`dan küçük olmayan ilk öğenin sırası.
    func firstIndex(notBefore value: Int) -> Int? {
        let index = lastIndex(notAfter: value - 1).map { $0 + 1 } ?? 0
        return index < count ? index : nil
    }
}
