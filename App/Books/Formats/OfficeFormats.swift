import Foundation

/// Word belgesi (DOCX).
enum WordFormat {
    static func read(_ package: BookPackage) throws -> BookDraft {
        guard let data = package.data("word/document.xml") else { throw BookError.damaged }
        var draft = BookDraft()
        (draft.title, draft.author) = properties(package.data("docProps/core.xml"))
        var isHeading = false
        var isInText = false
        var skipping: (name: String, depth: Int)?

        Markup.scan(TextDecoding.markup(data), isHTML: false) { token in
            switch token {
            case let .open(tag):
                if let current = skipping {
                    if tag.name == current.name, !tag.isSelfClosing { skipping?.depth += 1 }
                    return
                }
                switch tag.name {
                // Metin kutuları eski sürümler için ikinci kez yazılır; taşınan yazının eski yeri de belgede durur.
                case "fallback", "movefrom": if !tag.isSelfClosing { skipping = (tag.name, 1) }
                case "p":
                    draft.endParagraph()
                    isHeading = false
                case "pstyle": if let style = tag.attribute("val"), isHeadingStyle(style) { isHeading = true }
                case "outlinelvl": if let level = tag.attribute("val"), ["0", "1", "2"].contains(level) { isHeading = true }
                case "t": isInText = !tag.isSelfClosing
                case "tab", "cr": draft.add(" ")
                case "nobreakhyphen": draft.add("-")
                case "br": if tag.attribute("type") == "page" { draft.breakPage(skippingEmpty: true) } else { draft.add(" ") }
                case "lastrenderedpagebreak": draft.breakPage(skippingEmpty: true)
                default: break
                }
            case let .close(name):
                if let current = skipping {
                    guard name == current.name else { return }
                    if current.depth > 1 { skipping?.depth -= 1 } else { skipping = nil }
                } else if name == "t" {
                    isInText = false
                } else if name == "p" {
                    if isHeading { draft.endHeading() } else { draft.endParagraph() }
                    isHeading = false
                }
            case let .text(text):
                if isInText, skipping == nil { draft.add(text) }
            }
        }
        draft.endParagraph()
        return draft
    }

    /// Türkçe Word'de başlık biçeminin kimliği "Balk1"dir; Türkçe harfler kimlikten atılır.
    private static func isHeadingStyle(_ style: String) -> Bool {
        style.lowercased().wholeMatch(of: #/(heading|balk|başlık|konubal|title)[1-3]?/#) != nil
    }

    /// Belgenin adı ve yazarı.
    fileprivate static func properties(_ data: Data?) -> (title: String?, author: String?) {
        guard let data else { return (nil, nil) }
        var values: [String: String] = [:]
        var element = ""
        Markup.scan(TextDecoding.markup(data), isHTML: false) { token in
            switch token {
            case let .open(tag): element = tag.isSelfClosing ? "" : tag.name
            case .close: element = ""
            case let .text(text):
                let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty, values[element] == nil { values[element] = text }
            }
        }
        return (values["title"], values["creator"] ?? values["initial-creator"])
    }
}

/// OpenDocument yazısı (ODT).
enum OpenDocumentFormat {
    private static let skipped: Set = ["annotation", "tracked-changes", "sequence-decls", "note-citation", "forms"]

    static func read(_ package: BookPackage) throws -> BookDraft {
        // Parolalı belgenin içeriği şifrelidir; bunu yalnızca dizini söyler.
        if let manifest = package.data("META-INF/manifest.xml"),
           String(decoding: manifest, as: UTF8.self).contains("encryption-data") { throw BookError.locked }
        guard let data = package.data("content.xml") else { throw BookError.damaged }
        var draft = BookDraft()
        (draft.title, draft.author) = WordFormat.properties(package.data("meta.xml"))
        var depth = 0
        var skipping: String?

        Markup.scan(TextDecoding.markup(data), isHTML: false) { token in
            switch token {
            case let .open(tag):
                guard skipping == nil else { return }
                switch tag.name {
                case "p", "h":
                    draft.endParagraph()
                    if !tag.isSelfClosing { depth += 1 }
                case "s", "tab", "line-break": draft.add(" ")
                case "soft-page-break": draft.breakPage(skippingEmpty: true)
                default: if skipped.contains(tag.name), !tag.isSelfClosing { skipping = tag.name }
                }
            case let .close(name):
                if let current = skipping {
                    if name == current { skipping = nil }
                } else if name == "h" || name == "p" {
                    depth = max(0, depth - 1)
                    if name == "h" { draft.endHeading() } else { draft.endParagraph() }
                }
            case let .text(text):
                if depth > 0, skipping == nil { draft.add(text) }
            }
        }
        draft.endParagraph()
        return draft
    }
}
