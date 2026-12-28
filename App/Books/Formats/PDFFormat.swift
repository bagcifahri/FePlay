import Foundation
import PDFKit

enum PDFFormat {
    static func read(_ data: Data) throws -> BookDraft {
        guard let document = PDFDocument(data: data) else { throw BookError.damaged }
        // Yalnızca düzenlemesi kısıtlı olan belge boş parolayla açılır.
        if document.isLocked, !document.unlock(withPassword: "") { throw BookError.locked }

        var pages: [[String]] = []
        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            pages.append(autoreleasepool {
                (document.page(at: index)?.string ?? "").components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            })
        }
        guard pages.contains(where: { !$0.isEmpty }) else { throw BookError.scanned }

        var draft = BookDraft()
        draft.hasFixedPages = true
        draft.author = (document.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let lines = withoutRunningLines(pages).flatMap { page in [LineReflow.Line.page] + page.map(LineReflow.Line.text) }
        LineReflow(lines, isWrapped: true).add(lines, to: &draft)

        // Bölümler belgenin içindekiler listesinden gelir; sayfanın ilk paragrafından başlar.
        for (title, page) in outline(of: document) where page < draft.pages.count {
            let place = draft.pages[page]
            draft.beginChapter(title, at: place.offset == 0 ? place.paragraph : place.paragraph + 1)
        }
        draft.chapters.sort { $0.paragraph < $1.paragraph }
        return draft
    }

    private static func outline(of document: PDFDocument) -> [(title: String, page: Int)] {
        guard let root = document.outlineRoot else { return [] }
        return (0..<root.numberOfChildren).compactMap { index in
            guard
                let item = root.child(at: index), let title = item.label,
                let page = (item.destination ?? (item.action as? PDFActionGoTo)?.destination)?.page
            else { return nil }
            let number = document.index(for: page)
            return number == NSNotFound ? nil : (title, number)
        }
    }

    /// Her sayfanın başında ve sonunda yinelenen kitap adını ve sayfa numarasını çıkarır; yoksa cümlelerin ortasında okunurlar.
    static func withoutRunningLines(_ pages: [[String]]) -> [[String]] {
        let firsts = pages.map { $0.first.map(pattern) }
        let lasts = pages.map { $0.last.map(pattern) }

        func isRunning(_ patterns: [String?], _ index: Int) -> Bool {
            guard let pattern = patterns[index] else { return false }
            if pattern.isEmpty { return true }
            // Karşılıklı sayfaların başlıkları farklı olabilir; bir atlayarak da bakılır.
            return [-2, -1, 1, 2].contains { patterns.indices.contains(index + $0) && patterns[index + $0] == pattern }
        }

        return pages.indices.map { index in
            var lines = pages[index]
            if lines.count > 1, isRunning(lasts, index) { lines.removeLast() }
            if lines.count > 1, isRunning(firsts, index) { lines.removeFirst() }
            // Başlığın altında ya da üstünde ayrıca sayfa numarası kalmış olabilir.
            if lines.count > 1, pattern(lines[0]).isEmpty { lines.removeFirst() }
            if lines.count > 1, pattern(lines[lines.count - 1]).isEmpty { lines.removeLast() }
            return lines
        }
    }

    /// Satırın rakam ve noktalama dışında kalanı; yalnızca sayfa numarası olan satırda boş.
    private static func pattern(_ line: String) -> String { line.lowercased().filter(\.isLetter) }
}
