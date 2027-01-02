import Foundation
import UIKit

enum PlainTextFormat {
    static func read(_ text: String) -> BookDraft {
        var lines: [LineReflow.Line] = []
        for (index, page) in text.split(separator: "\u{0C}", omittingEmptySubsequences: false).enumerated() {
            if index > 0 { lines.append(.page) }
            // "\r\n" Swift'te tek karakterdir; `isNewline` üçünü de tanır.
            for line in page.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
                lines.append(line.allSatisfy(\.isWhitespace) ? .blank : .text(String(line)))
            }
        }
        var draft = BookDraft()
        LineReflow(lines).add(lines, to: &draft)
        return draft
    }
}

enum MarkdownFormat {
    static func read(_ text: String) -> BookDraft {
        var draft = BookDraft()
        var isCode = false
        /// Süren numaralı listenin son numarası.
        var lastNumber: Int?
        var isAfterBlank = false
        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            defer { isAfterBlank = line.isEmpty }
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                draft.endParagraph()
                isCode.toggle()
            } else if isCode {
                draft.add(line)
                draft.endParagraph()
            } else if line.isEmpty || line.wholeMatch(of: #/([-*_=]\s*){3,}/#) != nil {
                draft.endParagraph()
            } else if let heading = line.wholeMatch(of: #/(\#{1,6})\s+(.*?)(?:\s+\#+)?/#) {
                draft.endParagraph()
                lastNumber = nil
                draft.add(plain(String(heading.2)))
                if heading.1.count <= 3 { draft.endHeading() } else { draft.endParagraph() }
            } else {
                // Alıntı işareti düşer; liste maddesi yeni paragraftır.
                let content = line.replacing(#/^(>\s*)+/#, with: "")
                if let item = content.wholeMatch(of: #/[-*+]\s+(.*)/#) {
                    draft.endParagraph()
                    draft.add(plain(String(item.1)))
                } else if let item = content.wholeMatch(of: #/(\d+)[.)]\s+(.*)/#), let number = Int(item.1) {
                    // Numara hep okunur: "19. yüzyıl", "3. Selim" ya da "1. Dünya Savaşı" liste maddesi gibi görünebilir.
                    if startsItem(number, item.2, after: lastNumber) || draft.lastCharacter == ":" { draft.endParagraph() }
                    if draft.lastCharacter == nil { lastNumber = number }
                    draft.add(plain(content))
                } else {
                    // Maddenin devamı girintilidir ya da hemen altındadır; değilse liste bitmiştir.
                    if isAfterBlank, rawLine.first?.isWhitespace == false { lastNumber = nil }
                    draft.add(plain(content))
                }
                draft.add(" ")
            }
        }
        draft.endParagraph()
        return draft
    }

    /// Süren paragrafın altındaki numaralı satır yeni bir madde mi? Değilse numara, cümlenin satır başına düşmüş sayısıdır.
    private static func startsItem(_ number: Int, _ text: Substring, after last: Int?) -> Bool {
        // Ardından küçük harf gelen sayı, sıra sayısı da olabilir; yalnızca listenin sıradaki numarasıysa maddedir.
        if text.first?.isLowercase == true { return last.map { number == $0 || number == $0 + 1 } ?? false }
        return last != nil || number <= 1
    }

    /// Ters bölüyle yazılan işaretler, biçim işareti sanılmasın diye bir süre bu aralıkta durur.
    private static let hidden: UInt32 = 0xE100

    /// Vurgu, bağlantı ve resim işaretlerini kaldırır, yazılarını bırakır.
    private static func plain(_ text: String) -> String {
        let text = text.replacing(#/\\([!-\/:-@\[-`{-~])/#) { match in
            match.1.unicodeScalars.first.flatMap { Unicode.Scalar(hidden + $0.value) }.map { String(Character($0)) } ?? ""
        }
        let clean = Markup.decodeEntities(
            text.replacing(#/!?\[([^\]]*)\]\([^)]*\)/#) { String($0.1) }
                .replacing(#/<[A-Za-z/!][^>]*>/#, with: "")
                .replacing(#/\*{1,3}|_{2,3}|~~|`+/#, with: "")
                .replacing(#/(^|\s)_(\S[^_]*)_/#) { "\($0.1)\($0.2)" }
        )
        var result = String.UnicodeScalarView()
        for scalar in clean.unicodeScalars {
            result.append((hidden..<hidden + 128).contains(scalar.value) ? Unicode.Scalar(UInt8(scalar.value - hidden)) : scalar)
        }
        return String(result)
    }
}

enum RichTextFormat {
    static func read(_ data: Data) throws -> BookDraft {
        guard let text = try? NSAttributedString(
            data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil
        ) else { throw BookError.damaged }
        var draft = BookDraft()
        for (index, page) in text.string.split(separator: "\u{0C}", omittingEmptySubsequences: false).enumerated() {
            if index > 0 { draft.breakPage(skippingEmpty: true) }
            for line in page.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline && $0 != "\u{2028}" }) {
                draft.add(String(line))
                draft.endParagraph()
            }
        }
        return draft
    }
}

/// FictionBook (FB2).
enum FictionBookFormat {
    static func read(_ text: String) -> BookDraft {
        var draft = BookDraft()
        var path: [String] = []
        var title = ""
        var names: [String] = []
        var coverID: String?
        var binary: (id: String, content: String)?
        var isInNotes = false

        Markup.scan(text, isHTML: false) { token in
            let isInBody = path.contains("body") && !isInNotes
            switch token {
            case let .open(tag):
                if tag.name == "body", !tag.isSelfClosing { isInNotes = tag.attribute("name") != nil }
                if tag.name == "image", path.contains("coverpage") {
                    coverID = tag.attribute("href").map { String($0.drop { $0 == "#" }) }
                }
                if tag.name == "binary", let id = tag.attribute("id"), id == coverID { binary = (id, "") }
                if tag.name == "empty-line" || (isInBody && ["p", "v", "title", "subtitle", "td", "th"].contains(tag.name)) {
                    // Başlığın satırları tek bir başlıkta birleşir.
                    if path.contains("title") { draft.add(" ") } else { draft.endParagraph() }
                }
                if !tag.isSelfClosing { path.append(tag.name) }
            case let .close(name):
                if let index = path.lastIndex(of: name) { path.removeSubrange(index...) }
                if name == "binary", let content = binary?.content {
                    draft.cover = Data(base64Encoded: content, options: .ignoreUnknownCharacters)
                    binary = nil
                }
                guard isInBody, !path.contains("title") else { return }
                if name == "title" {
                    draft.endHeading()
                } else if ["p", "v", "subtitle", "td", "th", "section", "body"].contains(name) {
                    draft.endParagraph()
                }
            case let .text(text):
                if binary != nil {
                    binary?.content += text
                } else if isInBody {
                    draft.add(text)
                } else if path.contains("title-info") {
                    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    if path.last == "book-title" { title += text }
                    if path.contains("author"), ["first-name", "middle-name", "last-name"].contains(path.last) { names.append(text) }
                }
            }
        }
        draft.endParagraph()
        if !title.isEmpty { draft.title = title }
        if !names.isEmpty { draft.author = names.joined(separator: " ") }
        return draft
    }
}
