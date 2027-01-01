import Foundation

enum EPUBFormat {
    private struct Item {
        let path: String
        let type: String
        let properties: String
    }

    static func read(_ package: BookPackage) throws -> BookDraft {
        guard
            let container = package.data("META-INF/container.xml"), let opfPath = opfPath(in: container),
            let opf = package.data(opfPath)
        else { throw BookError.damaged }

        var draft = BookDraft()
        var items: [String: Item] = [:]
        var spine: [String] = []
        var coverID: String?
        var contentsID: String?
        var element = ""
        var values: [String: String] = [:]
        Markup.scan(TextDecoding.markup(opf), isHTML: false) { token in
            switch token {
            case let .open(tag):
                element = tag.isSelfClosing ? "" : tag.name
                switch tag.name {
                case "item":
                    guard let id = tag.attribute("id"), let href = tag.attribute("href") else { return }
                    items[id] = Item(
                        path: resolve(href, from: opfPath), type: tag.attribute("media-type") ?? "",
                        properties: tag.attribute("properties") ?? ""
                    )
                case "spine": contentsID = tag.attribute("toc")
                case "itemref":
                    if tag.attribute("linear") != "no", let id = tag.attribute("idref") { spine.append(id) }
                case "meta":
                    if tag.attribute("name") == "cover" { coverID = tag.attribute("content") }
                default: break
                }
            case .close: element = ""
            case let .text(text):
                // Birden çok yazar olabilir; ad ve dilin ilki yeter.
                let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                if element == "creator", let known = values["creator"] {
                    values["creator"] = "\(known), \(text)"
                } else if ["title", "creator", "language"].contains(element), values[element] == nil {
                    values[element] = text
                }
            }
        }
        draft.title = values["title"]
        draft.author = values["creator"]
        draft.language = values["language"].map { String($0.prefix { $0 != "-" }).lowercased() }

        let pages = spine.compactMap { items[$0] }.filter { !$0.properties.contains("nav") }
        guard !pages.isEmpty else { throw BookError.damaged }
        if isProtected(package, pages) { throw BookError.protected }

        let contents = tableOfContents(package, items, contentsID)
        /// Her paragrafta tek bölüm başlar; aynı yeri gösterenlerin ilki kalır.
        var listed: [Int: String] = [:]
        for page in pages {
            try Task.checkCancellation()
            guard let data = package.data(page.path) else { continue }
            let start = draft.nextParagraph
            let links = contents[page.path] ?? []
            var places: [String: Int] = [:]
            HTMLFormat.add(TextDecoding.markup(data), to: &draft, marks: Set(links.compactMap(\.mark))) { mark, paragraph in
                if places[mark] == nil { places[mark] = paragraph }
            }
            for link in links {
                let paragraph = link.mark.flatMap { places[$0] } ?? start
                if paragraph < draft.nextParagraph, listed[paragraph] == nil { listed[paragraph] = link.title }
            }
        }
        // Başlıklar bazı kitaplarda etiketsizdir, bazılarında içindekiler eksiktir; ayrıntılı olan kullanılır.
        if listed.count > draft.chapters.count {
            draft.chapters = []
            for (paragraph, title) in listed.sorted(by: { $0.key < $1.key }) {
                draft.beginChapter(title, at: BookDraft.Place(paragraph: paragraph, offset: 0))
            }
        }

        let cover = items.values.first { $0.properties.contains("cover-image") } ?? coverID.flatMap { items[$0] }
        if let cover, cover.type.hasPrefix("image/") { draft.cover = package.data(cover.path) }
        return draft
    }

    private static func opfPath(in container: Data) -> String? {
        var path: String?
        Markup.scan(TextDecoding.markup(container), isHTML: false) { token in
            if path == nil, case let .open(tag) = token, tag.name == "rootfile" { path = tag.attribute("full-path") }
        }
        return path
    }

    /// Yalnızca yazı tipleri şifrelenmiş kitaplar da vardır; onlar okunabilir.
    private static func isProtected(_ package: BookPackage, _ pages: [Item]) -> Bool {
        guard let data = package.data("META-INF/encryption.xml") else { return false }
        let paths = Set(pages.map(\.path))
        var isProtected = false
        Markup.scan(TextDecoding.markup(data), isHTML: false) { token in
            guard case let .open(tag) = token, tag.name == "cipherreference", let path = tag.attribute("uri") else { return }
            if paths.contains(path.removingPercentEncoding ?? path) { isProtected = true }
        }
        return isProtected
    }

    /// İçindekiler listesinin bir satırı.
    private struct ContentsLink {
        let title: String
        /// Dosyanın içindeki yer (`1.xhtml#bolum2` → `bolum2`); dosyanın başıysa `nil`.
        let mark: String?
    }

    /// Kitabın içindekiler listesi, dosya yollarına göre. Eski kitaplarda NCX, yenilerde HTML dosyasıdır.
    private static func tableOfContents(
        _ package: BookPackage, _ items: [String: Item], _ contentsID: String?
    ) -> [String: [ContentsLink]] {
        let ncx = contentsID.flatMap { items[$0] } ?? items.values.first { $0.type == "application/x-dtbncx+xml" }
        guard
            let item = items.values.first(where: { $0.properties.contains("nav") }) ?? ncx, let data = package.data(item.path)
        else { return [:] }
        var links: [String: [ContentsLink]] = [:]
        /// Aynı dosyada basılı sayfaların ve şekillerin listesi de olabilir; onlar bölüm değildir.
        var skipping: String?
        var label = ""
        var link: String?
        var isInLabel = false
        func finish() {
            let title = label.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if let link, !title.isEmpty {
                let parts = link.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
                let mark = parts.count > 1 && !parts[1].isEmpty ? parts[1].removingPercentEncoding ?? parts[1] : nil
                links[resolve(parts[0], from: item.path), default: []].append(ContentsLink(title: title, mark: mark))
            }
        }
        Markup.scan(TextDecoding.markup(data), isHTML: false) { token in
            if let name = skipping {
                if case .close(name) = token { skipping = nil }
                return
            }
            switch token {
            case let .open(tag):
                switch tag.name {
                case "pagelist", "navlist": if !tag.isSelfClosing { skipping = tag.name }
                case "nav":
                    if let type = tag.attribute("type"), !type.split(separator: " ").contains("toc") { skipping = tag.name }
                case "a":
                    link = tag.attribute("href")
                    label = ""
                    isInLabel = true
                case "navlabel":
                    label = ""
                    isInLabel = true
                case "content" where link == nil && !label.isEmpty:
                    link = tag.attribute("src")
                    finish()
                    link = nil
                default: break
                }
            case let .close(name):
                if name == "a" {
                    finish()
                    link = nil
                    isInLabel = false
                } else if name == "navlabel" {
                    isInLabel = false
                }
            case let .text(text): if isInLabel { label += text }
            }
        }
        return links
    }

    /// `OEBPS/metin/1.xhtml` içindeki `../resim/a.jpg` → `OEBPS/resim/a.jpg`
    static func resolve(_ link: String, from file: String) -> String {
        let link = link.removingPercentEncoding ?? link
        var parts = link.hasPrefix("/") ? [] : file.split(separator: "/").dropLast().map(String.init)
        for part in link.split(separator: "/") {
            switch part {
            case ".": continue
            case "..": _ = parts.popLast()
            default: parts.append(String(part))
            }
        }
        return parts.joined(separator: "/")
    }
}
