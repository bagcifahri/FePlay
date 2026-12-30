import Foundation
import PDFKit

enum PDFFormat {
    /// Bundan az harfi olan sayfanın asıl yazısı resimdedir: taranmış sayfalara eklenen numara ya da site adı gibi.
    private static let fewLetters = 100

    static func read(_ data: Data, _ scan: PageScan) async throws -> BookDraft {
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
        let needed = scan.prefersImages ? Array(pages.indices) : scannedPages(pages)
        if !needed.isEmpty {
            let hasText = pages.contains { !$0.isEmpty }
            let text = try await scan.text(of: { try PageImages(data, isPDF: true) }, needed, isOptional: hasText)
            for index in needed {
                guard let lines = text[index], !lines.isEmpty else { continue }
                // Belgenin kendi yazısı kesindir; resimde ondan belirgin biçimde fazlası varsa bırakılır.
                if scan.prefersImages || letterCount(lines) > letterCount(pages[index]) * 3 / 2 { pages[index] = lines }
            }
        }

        var draft = BookDraft()
        draft.author = (document.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String).flatMap { $0.isEmpty ? nil : $0 }
        draft.addPages(pages)

        // Bölümler belgenin içindekiler listesinden gelir; sayfanın ilk paragrafından başlar.
        for (title, page) in outline(of: document) where page < draft.pages.count {
            let place = draft.pages[page]
            draft.beginChapter(title, at: place.offset == 0 ? place.paragraph : place.paragraph + 1)
        }
        draft.chapters.sort { $0.paragraph < $1.paragraph }
        return draft
    }

    /// Yazısı resminden okunması gereken sayfalar.
    static func scannedPages(_ pages: [[String]]) -> [Int] {
        let sparse = pages.indices.filter { letterCount(pages[$0]) < fewLetters }
        if sparse.count * 2 > pages.count { return sparse }
        // Yazılı bir kitabın kapakları çoğu zaman resimdir; yalnızca onlar için kitap bekletilmez.
        let empty = pages.indices.filter { pages[$0].isEmpty }
        return empty.contains { $0 != 0 && $0 != pages.count - 1 } ? empty : []
    }

    private static func letterCount(_ lines: [String]) -> Int { lines.reduce(0) { $0 + $1.filter(\.isLetter).count } }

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
            // Çıkarılan satırla birlikte onu yazıdan ayıran boşluk da gider; yoksa sayfadan sayfaya süren paragraf bölünür.
            func removeFirst() { lines = Array(lines.dropFirst().drop(while: \.isEmpty)) }
            func removeLast() {
                lines.removeLast()
                while lines.last?.isEmpty == true { lines.removeLast() }
            }
            if lines.count > 1, isRunning(lasts, index) { removeLast() }
            if lines.count > 1, isRunning(firsts, index) { removeFirst() }
            // Başlığın altında ya da üstünde ayrıca sayfa numarası kalmış olabilir.
            if lines.count > 1, pattern(lines[0]).isEmpty { removeFirst() }
            if lines.count > 1, pattern(lines[lines.count - 1]).isEmpty { removeLast() }
            return lines
        }
    }

    /// Satırın rakam ve noktalama dışında kalanı; yalnızca sayfa numarası olan satırda boş.
    private static func pattern(_ line: String) -> String { line.lowercased().filter(\.isLetter) }
}

extension BookDraft {
    /// Sayfa sayfa satırlar; boş satır paragrafın bittiği yerdir.
    mutating func addPages(_ pages: [[String]]) {
        hasFixedPages = true
        let lines = PDFFormat.withoutRunningLines(pages).flatMap { page in
            [LineReflow.Line.page] + page.map { $0.isEmpty ? LineReflow.Line.blank : .text($0) }
        }
        LineReflow(lines, isWrapped: true).add(lines, to: &self)
    }
}
