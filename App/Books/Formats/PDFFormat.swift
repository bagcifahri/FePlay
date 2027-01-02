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
        let isTurkish = ScanSpelling.isTurkish(sample(of: pages))
        let repaired = BrokenLetters.repaired(pages, words: isTurkish ? TurkishWords.shared : nil)
        pages = repaired.pages
        // Kendi yazısında harfleri eksik olan sayfalar; resimlerinden okunan yazı, uzun olmasa da doğrudur.
        var unsound = Set(repaired.unsure)
        if !scan.prefersImages, isTurkish, try await hasLostLetters(pages, data, scan) { unsound.formUnion(pages.indices.filter { !pages[$0].isEmpty }) }

        let needed = scan.prefersImages ? Array(pages.indices) : unsound.union(scannedPages(pages)).sorted()
        if !needed.isEmpty {
            let hasText = pages.contains { !$0.isEmpty }
            let text = try await scan.text(of: { try PageImages(data, isPDF: true) }, needed, isOptional: hasText)
            for index in needed {
                guard let lines = text[index], !lines.isEmpty else { continue }
                // Belgenin kendi yazısı kesindir; resimde ondan belirgin biçimde fazlası varsa bırakılır.
                let (own, seen) = (letterCount(pages[index]), letterCount(lines))
                if scan.prefersImages || seen > own * 3 / 2 || (unsound.contains(index) && seen > own / 2) { pages[index] = lines }
            }
        }

        var draft = BookDraft()
        draft.author = (document.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String).flatMap { $0.isEmpty ? nil : $0 }
        // Bölümler belgenin içindekiler listesinden gelir; başlığı bulunamayan, sayfanın başından başlar.
        let chapters = outline(of: document)
        draft.addPages(pages, headings: Dictionary(grouping: chapters, by: \.page).mapValues { $0.map(\.title) })
        for (title, page) in chapters where page < draft.pages.count {
            let heading = heading(title, in: draft, draft.paragraphRange(onPage: page))
            draft.beginChapter(title, at: heading.map { BookDraft.Place(paragraph: $0, offset: 0) } ?? draft.pages[page])
        }
        draft.chapters.sort { $0.place < $1.place }
        return draft
    }

    /// Dilin anlaşılmasına yetecek kadar yazı. Bozuk karakterler çıkarılır; sıfır karakteri yazıyı kestirebilir.
    private static func sample(of pages: [[String]]) -> String {
        var text = String.UnicodeScalarView()
        var length = 0
        for line in pages.joined() where length < 20_000 {
            text.append(contentsOf: line.unicodeScalars.filter { !BrokenLetters.isBroken($0) })
            text.append("\n")
            length += line.utf8.count
        }
        return String(text)
    }

    /// Yazıda hiç gelmemiş harfler var mı? Bütün belge taranmadan önce tek bir sayfanın resmine bakılıp emin olunur.
    private static func hasLostLetters(_ pages: [[String]], _ data: Data, _ scan: PageScan) async throws -> Bool {
        guard let lost = LostLetters(in: pages), let longest = pages.indices.max(by: { letterCount(pages[$0]) < letterCount(pages[$1]) }) else { return false }
        let text = try await scan.text(of: { try PageImages(data, isPDF: true) }, [longest], isOptional: true)
        return lost.areFound(in: text[longest] ?? [], of: pages[longest])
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

    private static func letters(_ text: some StringProtocol) -> String {
        Book.folded(String(text)).filter { $0.isLetter || $0.isNumber }
    }

    /// Başlığın harfleri; sayfada numarasız yazılmış olabilir.
    private static func forms(of title: String) -> [String] {
        let title = letters(title)
        return [title, String(title.drop(while: \.isNumber))].filter { !$0.isEmpty }
    }

    /// Başlıkların önüne ve arkasına boş satır koyar; yoksa başlık önceki sayfadan süren paragrafa yapışabilirdi.
    static func separating(_ titles: [String], in lines: [String]) -> [String] {
        var lines = lines
        var start = 0
        for title in titles {
            let forms = forms(of: title)
            // Uzun başlık birkaç satıra yayılır.
            func end(from first: Int) -> Int? {
                var text = ""
                for index in first..<min(first + 4, lines.count) {
                    text += letters(lines[index])
                    if forms.contains(text) { return index }
                    guard !text.isEmpty, forms.contains(where: { $0.hasPrefix(text) }) else { return nil }
                }
                return nil
            }
            guard let first = (start..<max(start, lines.count)).first(where: { end(from: $0) != nil }), let last = end(from: first) else { continue }
            lines.insert("", at: last + 1)
            lines.insert("", at: first)
            start = last + 2
        }
        return lines
    }

    /// Başlığın sayfadaki paragrafı. Bir sayfada birkaç bölüm başlayabilir.
    private static func heading(_ title: String, in draft: BookDraft, _ paragraphs: Range<Int>) -> Int? {
        let forms = forms(of: title)
        guard let full = forms.first else { return nil }
        let texts = paragraphs.map { letters(draft.paragraphs[$0].prefix(300)) }
        let index = texts.firstIndex { forms.contains($0) }
            // Başlık altındaki yazıyla birleşmiş ya da iki paragrafa bölünmüş olabilir.
            ?? texts.firstIndex { $0.hasPrefix(full) || ($0.count >= 5 && full.hasPrefix($0)) }
        return index.map { paragraphs.lowerBound + $0 }
    }

    /// İçindekiler listesinin ilk iki düzeyi: kısımlar ve bölümleri.
    private static func outline(of document: PDFDocument) -> [(title: String, page: Int)] {
        guard var root = document.outlineRoot else { return [] }
        func children(_ item: PDFOutline) -> [PDFOutline] { (0..<item.numberOfChildren).compactMap { item.child(at: $0) } }
        // Bazı belgelerde bütün liste tek bir başlığın, kitabın adının altındadır.
        for _ in 0..<3 {
            let items = children(root)
            guard items.count == 1, items[0].numberOfChildren > 0 else { break }
            root = items[0]
        }
        return children(root).flatMap { [$0] + children($0) }.compactMap { item in
            guard
                let title = item.label,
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
    /// Bu sayfada başlayan paragraflar.
    fileprivate func paragraphRange(onPage page: Int) -> Range<Int> {
        func first(_ place: Place) -> Int { place.offset == 0 ? place.paragraph : place.paragraph + 1 }
        let start = min(first(pages[page]), paragraphs.count)
        let end = page + 1 < pages.count ? first(pages[page + 1]) : paragraphs.count
        return start..<max(start, min(end, paragraphs.count))
    }

    /// Sayfa sayfa satırlar; boş satır paragrafın bittiği yerdir.
    /// `headings`: sayfalarda başlayan bölümlerin başlıkları.
    mutating func addPages(_ pages: [[String]], headings: [Int: [String]] = [:]) {
        hasFixedPages = true
        var pages = PDFFormat.withoutRunningLines(pages)
        for (page, titles) in headings where pages.indices.contains(page) {
            pages[page] = PDFFormat.separating(titles, in: pages[page])
        }
        let lines = pages.flatMap { page in
            [LineReflow.Line.page] + page.map { $0.isEmpty ? LineReflow.Line.blank : .text($0) }
        }
        LineReflow(lines, isWrapped: true).add(lines, to: &self)
    }
}
