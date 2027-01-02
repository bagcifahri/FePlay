import CoreText
import Foundation

/// Bazı harflerinin hangi harf olduğu dosyada yazmayan ya da yanlış yazan PDF'ler. Sayfada harfler doğru görünür.
enum BrokenPDF {
    private static let letters: [(letter: Character, name: String)] = [
        ("ı", "dotlessi"), ("İ", "Idotaccent"), ("ş", "scedilla"), ("Ş", "Scedilla"), ("ğ", "gbreve"), ("Ğ", "Gbreve"),
        ("ü", "udieresis"), ("Ü", "Udieresis"), ("ö", "odieresis"), ("Ö", "Odieresis"), ("ç", "ccedilla"), ("Ç", "Ccedilla"),
        ("â", "acircumflex"), ("•", "bullet"),
    ]

    private static let font = CTFontCreateWithName("Helvetica" as CFString, 1000, nil)

    /// Harfin yazı tipindeki sıra numarası.
    private static func glyph(_ letter: Character) -> CGGlyph {
        var units = Array(String(letter).utf16)
        var glyph = CGGlyph()
        CTFontGetGlyphsForCharacters(font, &units, &glyph, 1)
        return glyph
    }

    private static func width(_ letter: Character) -> Int {
        var glyph = glyph(letter)
        return Int(CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, nil, 1).rounded())
    }

    /// `codes`: bozuk harfler ve dosyada yazan karşılıkları (onaltılık); `nil` ise karşılığı hiç yazmaz.
    /// `isComposite`: harfler yazı tipindeki sıra numaralarıyla yazılır ve adları bilinmez; karşılığı yazmayan harfi iOS hiç vermez.
    static func data(_ pages: [[String]], codes: [Character: String?], isComposite: Bool = false) -> Data {
        func code(_ letter: Character) -> Int {
            isComposite ? Int(glyph(letter)) : letters.firstIndex { $0.letter == letter }.map { $0 + 128 } ?? Int(letter.asciiValue ?? 63)
        }
        func hex(_ code: Int) -> String { String(format: isComposite ? "%04X" : "%02X", code) }

        let all = (32...126).map { Character(Unicode.Scalar(UInt8($0))) } + letters.map(\.letter)
        let maps = all.compactMap { letter -> String? in
            let target: String? = codes[letter] ?? String(format: "%04X", letter.unicodeScalars.first!.value)
            return target.map { "<\(hex(code(letter)))> <\($0)>" }
        }
        let unicode = """
        /CIDInit /ProcSet findresource begin 12 dict begin begincmap /CMapName /A def /CMapType 2 def
        1 begincodespacerange <\(hex(0))> <\(isComposite ? "FFFF" : "FF")> endcodespacerange
        \(stride(from: 0, to: maps.count, by: 100).map { start in
            let part = maps[start..<min(start + 100, maps.count)]
            return "\(part.count) beginbfchar\n\(part.joined(separator: "\n"))\nendbfchar"
        }.joined(separator: "\n"))
        endcmap CMapName currentdict /CMap defineresource pop end end
        """
        func stream(_ text: String) -> String { "<< /Length \(text.utf8.count) >>\nstream\n\(text)\nendstream" }

        let differences = letters.map { "/\($0.name)" }.joined(separator: " ")
        var objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Count \(pages.count) /Kids [\(pages.indices.map { "\(7 + $0 * 2) 0 R" }.joined(separator: " "))] >>",
            isComposite
                ? "<< /Type /Font /Subtype /Type0 /BaseFont /Helvetica /Encoding /Identity-H /DescendantFonts [5 0 R] /ToUnicode 4 0 R >>"
                : "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding << /Type /Encoding /BaseEncoding /WinAnsiEncoding /Differences [128 \(differences)] >> /ToUnicode 4 0 R >>",
            stream(unicode),
            "<< /Type /Font /Subtype /CIDFontType2 /BaseFont /Helvetica /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> /FontDescriptor 6 0 R /W [\(all.map { "\(glyph($0)) [\(width($0))]" }.joined(separator: " "))] >>",
            "<< /Type /FontDescriptor /FontName /Helvetica /Flags 4 /FontBBox [0 -200 1000 900] /ItalicAngle 0 /Ascent 800 /Descent -200 /CapHeight 700 /StemV 80 >>",
        ]
        for (index, lines) in pages.enumerated() {
            let text = lines.map { "<\($0.map { hex(code($0)) }.joined())> Tj T*" }.joined(separator: "\n")
            objects.append("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F 3 0 R >> >> /Contents \(8 + index * 2) 0 R >>")
            objects.append(stream("BT /F 14 Tf 20 TL 50 780 Td\n\(text)\nET"))
        }
        var file = "%PDF-1.5\n"
        var places: [Int] = []
        for (index, object) in objects.enumerated() {
            places.append(file.utf8.count)
            file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let start = file.utf8.count
        file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n" + places.map { String(format: "%010d 00000 n \n", $0) }.joined()
        file += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(start)\n%%EOF\n"
        return Data(file.utf8)
    }
}
