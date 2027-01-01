import Foundation

/// HTML ve XML'i etiketlerine ve yazılarına böler. Kitaplardaki HTML çoğu zaman kurallara uymaz;
/// iOS'un XML okuyucusu ilk hatada durduğu için bu, bozuk yerleri atlayıp sürer.
enum Markup {
    struct Tag {
        /// Küçük harfli ve ön eksiz: `w:p` ve `P`, `p` olur.
        let name: String
        let isSelfClosing: Bool
        fileprivate let source: String

        /// Özelliğin değeri. Ad, ön eksiz ve küçük harfle verilir.
        func attribute(_ name: String) -> String? {
            for match in source.matches(of: #/([\w:.\-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/#)
            where Markup.localName(String(match.1)) == name {
                return Markup.decodeEntities(String(match.2 ?? match.3 ?? match.4 ?? ""))
            }
            return nil
        }

        /// Bağlantıların gösterebildiği adı: `id`, eski sayfalarda `name`.
        var mark: String? {
            source.contains("id") || source.contains("name") ? attribute("id") ?? attribute("name") : nil
        }
    }

    enum Token {
        case open(Tag)
        case close(String)
        case text(String)
    }

    /// `isHTML`: betik ve stil etiketlerinin içi etiket olarak okunmaz.
    static func scan(_ text: String, isHTML: Bool, _ handle: (Token) -> Void) {
        let bytes = Array(text.utf8)
        let count = bytes.count
        var position = 0

        func string(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }
        func find(_ pattern: String, from start: Int) -> Int? {
            let pattern = Array(pattern.utf8)
            guard count >= pattern.count, start <= count - pattern.count else { return nil }
            return (start...(count - pattern.count)).first { index in
                bytes[index] == pattern[0] && bytes[index..<(index + pattern.count)].elementsEqual(pattern)
            }
        }
        func starts(_ pattern: String) -> Bool {
            let pattern = Array(pattern.utf8)
            return position + pattern.count <= count && bytes[position..<(position + pattern.count)].elementsEqual(pattern)
        }
        /// Tırnak içindeki ">" etiketi bitirmez. Tırnak hiç kapanmıyorsa ilk ">" geçerlidir.
        func tagEnd(from start: Int) -> Int? {
            var quote: UInt8?
            var first: Int?
            for index in start..<count {
                let byte = bytes[index]
                if byte == UInt8(ascii: ">") {
                    if quote == nil { return index }
                    first = first ?? index
                } else if byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'") {
                    if quote == nil { quote = byte } else if quote == byte { quote = nil }
                }
                if first != nil, index - start > 20_000 { break }
            }
            return first
        }

        while position < count {
            guard bytes[position] == UInt8(ascii: "<") else {
                var end = position
                while end < count, bytes[end] != UInt8(ascii: "<") { end += 1 }
                handle(.text(decodeEntities(string(position..<end))))
                position = end
                continue
            }
            if starts("<!--") {
                position = find("-->", from: position + 4).map { $0 + 3 } ?? count
            } else if starts("<![CDATA[") {
                let end = find("]]>", from: position + 9) ?? count
                handle(.text(string((position + 9)..<end)))
                position = min(count, end + 3)
            } else if starts("<!") || starts("<?") {
                let end = tagEnd(from: position) ?? count
                // Belge türü bildirimi köşeli ayraç içinde başka bildirimler taşıyabilir.
                let isNested = bytes[position..<end].contains(UInt8(ascii: "["))
                position = min(count, (isNested ? find("]>", from: position).map { $0 + 1 } ?? end : end) + 1)
            } else if starts("</"), let end = tagEnd(from: position) {
                let name = string((position + 2)..<end).prefix { !$0.isWhitespace }
                handle(.close(localName(String(name))))
                position = end + 1
            } else if position + 1 < count, isNameStart(bytes[position + 1]), let end = tagEnd(from: position) {
                let source = string((position + 1)..<end)
                let rawName = source.prefix { !$0.isWhitespace && $0 != "/" }
                let tag = Tag(
                    name: localName(String(rawName)), isSelfClosing: source.hasSuffix("/"),
                    source: String(source.dropFirst(rawName.count))
                )
                handle(.open(tag))
                position = end + 1
                if isHTML, !tag.isSelfClosing, tag.name == "script" || tag.name == "style" {
                    position = find("</", from: position) ?? count
                    while position < count, !string(position..<min(count, position + 8)).lowercased().hasPrefix("</\(tag.name)") {
                        position = find("</", from: position + 2) ?? count
                    }
                }
            } else {
                handle(.text("<"))
                position += 1
            }
        }
    }

    private static func isNameStart(_ byte: UInt8) -> Bool {
        (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) || byte == 0x5F || byte >= 0x80
    }

    static func localName(_ name: String) -> String {
        (name.lastIndex(of: ":").map { String(name[name.index(after: $0)...]) } ?? name).lowercased()
    }

    // MARK: Karakter adları

    private static let names: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ensp": " ", "emsp": " ", "thinsp": " ",
        "shy": "", "zwnj": "", "zwj": "", "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "ldquo": "“", "rdquo": "”", "bdquo": "„",
        "laquo": "«", "raquo": "»", "lsaquo": "‹", "rsaquo": "›", "hellip": "…", "ndash": "–", "mdash": "—", "bull": "•",
        "middot": "·", "copy": "©", "reg": "®", "trade": "™", "deg": "°", "sect": "§", "para": "¶", "euro": "€", "pound": "£",
        "times": "×", "divide": "÷", "frac12": "½", "frac14": "¼", "frac34": "¾", "prime": "′", "iquest": "¿", "iexcl": "¡",
        "Ccedil": "Ç", "ccedil": "ç", "Gbreve": "Ğ", "gbreve": "ğ", "Idot": "İ", "imath": "ı", "inodot": "ı", "Scedil": "Ş",
        "scedil": "ş", "Ouml": "Ö", "ouml": "ö", "Uuml": "Ü", "uuml": "ü", "Acirc": "Â", "acirc": "â", "Icirc": "Î", "icirc": "î",
        "Ucirc": "Û", "ucirc": "û", "Ecirc": "Ê", "ecirc": "ê", "Ocirc": "Ô", "ocirc": "ô", "Auml": "Ä", "auml": "ä",
        "Euml": "Ë", "euml": "ë", "iuml": "ï", "Agrave": "À", "agrave": "à", "Aacute": "Á", "aacute": "á", "atilde": "ã",
        "aring": "å", "aelig": "æ", "Eacute": "É", "eacute": "é", "Egrave": "È", "egrave": "è", "iacute": "í", "igrave": "ì",
        "oacute": "ó", "ograve": "ò", "otilde": "õ", "oslash": "ø", "uacute": "ú", "ugrave": "ù", "ntilde": "ñ", "szlig": "ß",
        "yacute": "ý",
    ]

    static func decodeEntities(_ text: String) -> String {
        guard text.utf8.contains(UInt8(ascii: "&")) else { return text }
        return text.replacing(#/&(\#[xX]?[0-9a-fA-F]+|[A-Za-z][A-Za-z0-9]*);?/#) { match in
            let name = String(match.1)
            guard name.hasPrefix("#") else { return names[name] ?? String(match.0) }
            let isHex = name.dropFirst().first?.lowercased() == "x"
            let code = isHex ? UInt32(name.dropFirst(2), radix: 16) : UInt32(name.dropFirst())
            // Eski sayfalar Windows'un noktalama işaretlerini Unicode sayısı sanıp yazar.
            if let code, (0x80...0x9F).contains(code) {
                return String(data: Data([UInt8(code)]), encoding: .windowsCP1252) ?? ""
            }
            return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
        }
    }
}
