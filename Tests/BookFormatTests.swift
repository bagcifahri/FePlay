import XCTest
@testable import FePlay

/// Aynı kitabın farklı türlerdeki dosyaları ve bozuk ya da alışılmadık belgeler.
final class BookFormatTests: XCTestCase {
    private func sample(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: nil), name)
    }

    private func book(_ text: String, _ name: String = "a.txt") async throws -> Book { try await book(Data(text.utf8), name) }

    private func book(_ data: Data, _ name: String) async throws -> Book {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: name)
        try data.write(to: url)
        return try await BookReader.read(url)
    }

    private func assertFails(_ expected: BookError, _ data: Data, _ name: String, line: UInt = #line) async {
        do {
            _ = try await book(data, name)
            XCTFail("\(name) açılmamalıydı", line: line)
        } catch { XCTAssertEqual(error as? BookError, expected, line: line) }
    }

    func testEveryFormatGivesTheSameText() async throws {
        for name in ["epub", "docx", "doc", "odt", "rtf", "pdf", "fb2", "txt"] {
            let book = try await BookReader.read(try sample("kitap.\(name)"))
            let sentences = book.sentences.map(\.text)
            print("FePlay: \(name): \(sentences.count) cümle, \(book.pageStarts.count) sayfa, bölümler \(book.chapters.map(\.title))")
            for expected in [
                "Yaşlı balıkçı o sabah erkenden uyandı.",
                "Prof. Dr. Ayşe Yılmaz’ın kitabı hâlâ masanın üzerinde duruyordu.",
                "Pencereyi açtı ve ılık rüzgârı içine çekti.",
                "II. Mahmut döneminden kalma fener, uzaktan hayal meyal görünüyordu.",
                "Yağmur, güğümden boşanırcasına yağmaya başladı.",
                "Yaşlı adam, zümrüt yeşili bir ışığın kıyıdan ona göz kırptığını gördü.",
            ] {
                XCTAssertTrue(sentences.contains(expected), "\(name): \(expected)\n\(sentences)")
            }
            XCTAssertEqual(sentences.last, "Hikâye de burada bitti.", name)
            XCTAssertEqual(book.language, "tr", name)
            XCTAssertFalse(sentences.contains { $0.contains("Dipnot") || $0.contains("color") }, name)

            if name == "pdf" { XCTAssertEqual(book.pageStarts.count, 3, name) }
            if !["rtf", "doc", "txt"].contains(name) {
                XCTAssertEqual(
                    book.chapters.map(\.title), ["Birinci Bölüm: Deniz Kıyısı", "İkinci Bölüm: Fırtına", "Üçüncü Bölüm: Eve Dönüş"], name
                )
            }
            if ["epub", "fb2"].contains(name) {
                XCTAssertEqual(book.title, "Deniz Hikâyesi", name)
                XCTAssertEqual(book.author, "Örnek Yazar", name)
                XCTAssertNotNil(book.cover.flatMap(UIImage.init(data:)), name)
            }
        }
    }

    func testEncodings() async throws {
        let text = "Çığ gibi büyüdü. Şöyle İstanbul’a baktı, ağladı."
        for encoding in [String.Encoding.utf8, .utf16, .utf16LittleEndian, .utf16BigEndian, TextDecoding.windowsTurkish] {
            let data = try XCTUnwrap(text.data(using: encoding))
            XCTAssertEqual(TextDecoding.text(data), text, "\(encoding)")
        }
        // Tek bir bozuk bayt bütün Türkçe harfleri bozmamalı.
        var damaged = Data(text.utf8)
        damaged.append(0xC4)
        XCTAssertTrue(TextDecoding.text(damaged).hasPrefix(text))
        let old = "Çığ gibi büyüdü. Şöyle İstanbul'a baktı, ağladı."
        XCTAssertEqual(TextDecoding.text(try XCTUnwrap(old.data(using: TextDecoding.dosTurkish))), old)
        let page = "<html><head><meta charset=\"windows-1254\"></head><body><p>\(text)</p></body></html>"
        let book = try await book(try XCTUnwrap(page.data(using: TextDecoding.windowsTurkish)), "a.html")
        XCTAssertEqual(book.sentences.map(\.text), ["Çığ gibi büyüdü.", "Şöyle İstanbul’a baktı, ağladı."])
    }

    func testBrokenHTMLIsStillRead() async throws {
        let html = """
        <!DOCTYPE html><HTML><head><title>Ad</title><script>if (a < b) { "<p>yok</p>" }</script></head>
        <body class=ana><!-- <p>gizli</p> --><h2>Bir &amp; iki</h2><p>İlk c&uuml;mle<br>s&#252;r&#xFC;yor.<P>İkinci <b>kal</b>ın 3 < 5 doğru.
        <img alt="a > b" src=x><div>Son<a epub:type="noteref" href="#n1"><sup>12</sup></a></div></body>
        """
        let book = try await book(html, "a.html")
        XCTAssertEqual(book.title, "Ad")
        XCTAssertEqual(book.chapters.map(\.title), ["Bir & iki"])
        XCTAssertEqual(book.sentences.map(\.text), ["Bir & iki", "İlk cümle sürüyor.", "İkinci kalın 3 < 5 doğru.", "Son"])
    }

    /// Kalın bir roman makul sürede açılmalı.
    func testLargeBook() async throws {
        let paragraph = "Yaşlı adam denize baktı. Dr. Kemal “Fırtına geliyor…” dedi. Sonra <i>yavaşça</i> eve döndü &amp; kapıyı örttü."
        let html = "<html><body>" + String(repeating: "<p>\(paragraph)</p>\n", count: 15_000) + "</body></html>"
        let start = Date.now
        let book = try await book(Data(html.utf8), "roman.html")
        let seconds = Date.now.timeIntervalSince(start)
        print("FePlay: roman: \(book.length) harf, \(book.sentences.count) cümle, \(seconds) sn")
        XCTAssertLessThan(seconds, 30)
        let searchStart = Date.now
        XCTAssertEqual(book.search("olmayan söz").count, 0)
        print("FePlay: romanda arama: \(Date.now.timeIntervalSince(searchStart)) sn")
    }

    func testMarkdown() async throws {
        let book = try await book("# Başlık\n\nBir **kalın** ve [bağlantı](https://a.b)\naynı paragraf.\n\n- Madde bir\n- Madde iki\n\n---\n\n`kod` son.", "a.md")
        XCTAssertEqual(book.sentences.map(\.text), ["Başlık", "Bir kalın ve bağlantı aynı paragraf.", "Madde bir", "Madde iki", "kod son."])
        XCTAssertEqual(book.chapters.map(\.title), ["Başlık"])
    }

    /// Satır başları paragraf olan yazı ile satırları kırılmış yazı ayrılmalı.
    func testLineBreaks() async throws {
        let list = try await book("Birinci satır\nİkinci satır\nÜçüncü satır")
        XCTAssertEqual(list.sentences.count, 3)
        let wrapped = try await book("Bu uzun cümle satırın sonuna gelin-\nce bölünmüş ve bir sonraki satırda\nsürüp gitmiş olan bir cümledir. Bu da\nikinci cümle.")
        XCTAssertEqual(wrapped.sentences.map(\.text), [
            "Bu uzun cümle satırın sonuna gelince bölünmüş ve bir sonraki satırda sürüp gitmiş olan bir cümledir.", "Bu da ikinci cümle.",
        ])
    }

    func testRunningHeadersAreRemoved() {
        let pages = (1...6).map { ["\($0 % 2 == 0 ? "Kitabın Adı" : "Yazar")", "Metin \($0) a", "Son satır \(String(repeating: "x", count: $0))", "\($0)"] }
        for (index, page) in PDFFormat.withoutRunningLines(pages).enumerated() {
            XCTAssertEqual(page, Array(pages[index][1...2]))
        }
    }

    func testUnreadableFiles() async throws {
        await assertFails(.empty, Data(), "a.txt")
        await assertFails(.empty, Data("  \n ... \n".utf8), "a.txt")
        await assertFails(.damaged, Data("bozuk".utf8), "a.pdf")
        await assertFails(.damaged, Data("bozuk".utf8), "a.epub")
        await assertFails(.damaged, Data([0x50, 0x4B, 3, 4, 1, 2, 3]), "a.docx")
        await assertFails(.damaged, Data([0xD0, 0xCF, 0x11, 0xE0] + [UInt8](repeating: 7, count: 2000)), "a.doc")
        // Yarıda kesilmiş dosyalar uygulamayı kapatmamalı.
        for name in ["epub", "docx", "doc", "odt", "pdf", "rtf"] {
            let data = try Data(contentsOf: sample("kitap.\(name)"))
            for part in [data.count / 5, data.count / 2, data.count * 9 / 10] { _ = try? await book(data.prefix(part), "a.\(name)") }
            var damaged = data
            for place in stride(from: 600, to: damaged.count, by: 97) { damaged[place] = damaged[place] ^ 0x5A }
            _ = try? await book(damaged, "a.\(name)")
        }
    }

    func testScannedAndLockedPDF() async throws {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 200)
        let blank = UIGraphicsPDFRenderer(bounds: bounds).pdfData { $0.beginPage() }
        await assertFails(.scanned, blank, "a.pdf")
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextUserPassword as String: "parola", kCGPDFContextOwnerPassword as String: "sahip"]
        let locked = UIGraphicsPDFRenderer(bounds: bounds, format: format).pdfData { context in
            context.beginPage()
            ("Gizli yazı" as NSString).draw(at: .zero, withAttributes: nil)
        }
        await assertFails(.locked, locked, "a.pdf")
    }

    func testFileTypes() {
        for name in ["jpg", "HEIC", "png", "pdf", "EPUB", "txt", "docx", "doc", "odt", "rtf", "html", "md", "fb2", "csv"] {
            XCTAssertEqual(MediaItem.Kind(fileExtension: name), .book, name)
        }
        for name in ["mp4", "mkv", "ts", "avi", ""] { XCTAssertEqual(MediaItem.Kind(fileExtension: name), .video, name) }
        for name in ["mp3", "m4b", "ogg"] { XCTAssertEqual(MediaItem.Kind(fileExtension: name), .audio, name) }
    }
}
