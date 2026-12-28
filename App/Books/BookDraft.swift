import Foundation

/// Belge okuyucularının doldurduğu taslak. Yazı parça parça gelir; boşluklar burada toparlanır.
struct BookDraft: Sendable {
    /// Bir paragrafın içindeki yer.
    struct Place: Comparable, Sendable {
        let paragraph: Int
        let offset: Int

        static func < (a: Place, b: Place) -> Bool { (a.paragraph, a.offset) < (b.paragraph, b.offset) }
    }

    var title: String?
    var author: String?
    var language: String?
    var cover: Data?
    /// Sayfalar kesin mi (PDF)? Değilse çok seyrek sayfa sonları sayfa sayılmaz.
    var hasFixedPages = false

    private(set) var paragraphs: [String] = []
    private(set) var pages: [Place] = []
    var chapters: [(title: String, paragraph: Int)] = []

    private var current = ""
    private var needsSpace = false
    private var hasCombiningMarks = false

    /// Bir sonraki paragrafın sırası.
    var nextParagraph: Int { paragraphs.count }
    /// Süren paragrafın son harfi.
    var lastCharacter: Character? { current.last }

    mutating func add(_ text: String) {
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x21...0x7E: append(scalar)
            case 0x09...0x0D, 0x20, 0x85, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000:
                needsSpace = !current.isEmpty
            // Görünmeyen işaretler sesli okumayı bozar: denetim karakterleri, yumuşak tire, sıfır genişlikli boşluklar.
            case 0...0x1F, 0x7F...0x9F, 0xAD, 0x200B, 0x200E, 0x200F, 0x202A...0x202E, 0x2060...0x206F, 0xFEFF, 0xFFFC, 0xFFFD: break
            // PDF'lerde sık görülen bitişik harfler.
            case 0xFB00...0xFB06:
                for letter in ["ff", "fi", "fl", "ffi", "ffl", "st", "st"][Int(scalar.value) - 0xFB00].unicodeScalars { append(letter) }
            case 0x300...0x36F:
                hasCombiningMarks = true
                append(scalar)
            default: append(scalar)
            }
        }
    }

    private mutating func append(_ scalar: Unicode.Scalar) {
        if needsSpace {
            current.unicodeScalars.append(" ")
            needsSpace = false
        }
        current.unicodeScalars.append(scalar)
    }

    /// Satır sonunda bölünmüş sözcüğün tiresini kaldırır.
    mutating func removeHyphen() {
        if current.last == "-" || current.last == "\u{2010}" { current.removeLast() }
        needsSpace = false
    }

    mutating func endParagraph() {
        if !current.isEmpty {
            // "g" ile ayrı yazılmış bir breve, "ğ" olarak okunmalı.
            paragraphs.append(hasCombiningMarks ? current.precomposedStringWithCanonicalMapping : current)
        }
        current = ""
        needsSpace = false
        hasCombiningMarks = false
    }

    /// Süren paragraf bir bölümün başlığıdır.
    mutating func endHeading() {
        let title = current
        let paragraph = nextParagraph
        endParagraph()
        if paragraph < nextParagraph { beginChapter(title, at: paragraph) }
    }

    mutating func beginChapter(_ title: String, at paragraph: Int? = nil) {
        let title = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard title.contains(where: { $0.isLetter || $0.isNumber }) else { return }
        chapters.append((title.count > 120 ? "\(title.prefix(120))…" : title, paragraph ?? nextParagraph))
    }

    /// `skippingEmpty`: arada yazı yoksa aynı sayfa sonu iki kez bildirilmiştir.
    mutating func breakPage(skippingEmpty: Bool = false) {
        let place = Place(paragraph: nextParagraph, offset: current.utf16.count)
        if skippingEmpty, pages.last == place || (pages.isEmpty && place == Place(paragraph: 0, offset: 0)) { return }
        pages.append(place)
    }
}
