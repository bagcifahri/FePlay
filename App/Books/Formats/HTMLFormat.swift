import Foundation

enum HTMLFormat {
    private static let skipped: Set = ["head", "script", "style", "svg", "template", "noscript", "rt", "rp", "audio", "video", "select"]
    private static let blocks: Set = [
        "p", "div", "li", "ul", "ol", "dl", "dt", "dd", "blockquote", "pre", "table", "tr", "td", "th", "caption", "section",
        "article", "aside", "header", "footer", "main", "nav", "address", "figure", "figcaption", "hr", "body",
        "h1", "h2", "h3", "h4", "h5", "h6",
    ]
    private static let headings: Set = ["h1", "h2", "h3"]

    static func read(_ text: String) -> BookDraft {
        var draft = BookDraft()
        draft.title = add(text, to: &draft)
        return draft
    }

    /// Sayfanın yazısını taslağa ekler, `<title>` içindeki adını döner.
    /// `marks`: yeri aranan `id`ler; `onMark` her birinin olduğu paragrafı bildirir.
    @discardableResult
    static func add(
        _ text: String, to draft: inout BookDraft, marks: Set<String> = [], onMark: (String, Int) -> Void = { _, _ in }
    ) -> String? {
        var skipping: (name: String, depth: Int)?
        var title = ""
        var isInTitle = false
        var lineBreaks = 0

        Markup.scan(text, isHTML: true) { token in
            switch token {
            case let .open(tag):
                if tag.name == "title", skipping?.name == "head" { isInTitle = true }
                if tag.name == "body" { skipping = nil }
                if let current = skipping {
                    if tag.name == current.name, !tag.isSelfClosing { skipping?.depth += 1 }
                    return
                }
                // Dipnot numarası sözcüğe yapışık okunurdu.
                let isNoteNumber = tag.name == "a" && tag.attribute("type")?.contains("noteref") == true
                if skipped.contains(tag.name) || isNoteNumber {
                    if !tag.isSelfClosing { skipping = (tag.name, 1) }
                } else if blocks.contains(tag.name) {
                    draft.endParagraph()
                } else if tag.name == "br" {
                    // Tek satır başı cümleyi bölmez, art arda iki tanesi paragraf ayırır.
                    lineBreaks += 1
                    if lineBreaks > 1 { draft.endParagraph() } else { draft.add(" ") }
                }
                if !marks.isEmpty, let mark = tag.mark, marks.contains(mark) { onMark(mark, draft.nextParagraph) }
            case let .close(name):
                if name == "title" { isInTitle = false }
                if let current = skipping {
                    guard name == current.name else { return }
                    if current.depth > 1 { skipping?.depth -= 1 } else { skipping = nil }
                } else if headings.contains(name) {
                    draft.endHeading()
                } else if blocks.contains(name) {
                    draft.endParagraph()
                }
            case let .text(text):
                if isInTitle { title += text }
                guard skipping == nil else { return }
                if text.contains(where: { !$0.isWhitespace }) { lineBreaks = 0 }
                draft.add(text)
            }
        }
        draft.endParagraph()
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
