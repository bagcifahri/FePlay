import PDFKit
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

    private struct Package: BookPackage {
        let files: [String: String]

        func contains(_ path: String) -> Bool { files[path] != nil }
        func data(_ path: String) -> Data? { files[path].map { Data($0.utf8) } }
    }

    /// Başlıkları etiketsiz bir EPUB: bölümler, içindekiler listesinin dosya içinde gösterdiği yerlerden bulunur.
    private func chapters(contents: String, isOld: Bool) throws -> [String] {
        let page = { (body: String) in "<html><body>\(body)</body></html>" }
        let item = isOld
            ? "<item id=\"c\" href=\"c.xml\" media-type=\"application/x-dtbncx+xml\"/>"
            : "<item id=\"c\" href=\"c.xml\" properties=\"nav\" media-type=\"application/xhtml+xml\"/>"
        let draft = try EPUBFormat.read(Package(files: [
            "META-INF/container.xml": "<container><rootfiles><rootfile full-path=\"o/k.opf\"/></rootfiles></container>",
            "o/k.opf": "<package><manifest>\(item)<item id=\"a\" href=\"a.xhtml\"/><item id=\"b\" href=\"b.xhtml\"/></manifest>"
                + "<spine toc=\"c\"><itemref idref=\"a\"/><itemref idref=\"b\"/></spine></package>",
            "o/c.xml": contents,
            "o/a.xhtml": page("""
            <p>Başlamadan önce.</p><p id="k1" class="x">Kısım bir</p><p>Giriş yazısı burada.</p><p><a name="ğ1"></a>Bölüm bir</p>
            <p>Deniz sakindi.</p><div id='k2'><p>Bölüm iki</p></div><p>Gemi geldi.</p><p id="s9">Gece oldu.</p>
            """),
            "o/b.xhtml": page("<p>Bölüm üç</p><p>Sabah oldu.</p>"),
        ]))
        let book = try Book(draft)
        for chapter in book.chapters { XCTAssertEqual(book.sentence(at: chapter.start).text, chapter.title) }
        return book.chapters.map(\.title)
    }

    func testChaptersInsideOneFile() throws {
        let expected = ["Kısım bir", "Bölüm bir", "Bölüm iki", "Bölüm üç"]
        let links = [
            ("Kısım bir", "a.xhtml#k1"), ("Bölüm bir", "a.xhtml#%C4%9F1"), ("Yine bölüm bir", "a.xhtml#ğ1"), ("Bölüm iki", "a.xhtml#k2"),
            ("Bölüm üç", "b.xhtml"),
        ]
        let points = links.map { "<navPoint><navLabel><text>\($0.0)</text></navLabel><content src=\"\($0.1)\"/></navPoint>" }.joined()
        XCTAssertEqual(try chapters(contents: """
        <ncx><navMap>\(points)</navMap><pageList><pageTarget><navLabel><text>9</text></navLabel><content src="a.xhtml#s9"/></pageTarget></pageList></ncx>
        """, isOld: true), expected)
        let list = links.map { "<li><a href=\"\($0.1)\">\($0.0)</a></li>" }.joined()
        XCTAssertEqual(try chapters(contents: """
        <html><body><nav epub:type="landmarks"><a href="a.xhtml">Başlangıç</a></nav><nav epub:type="toc"><ol>\(list)</ol></nav>
        <nav epub:type="page-list"><a href="a.xhtml#s9">9</a></nav></body></html>
        """, isOld: false), expected)
    }

    /// PDF'in içindekiler listesindeki kısımlar ve onların bölümleri; hepsini saran kitap adı sayılmaz.
    func testNestedPDFOutline() async throws {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
        let pdf = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for page in 1...5 {
                context.beginPage()
                ("Burada, kitabın \(page) numaralı sayfasının yazısı var." as NSString).draw(
                    at: CGPoint(x: 20, y: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 12)]
                )
            }
        }
        let document = try XCTUnwrap(PDFDocument(data: pdf))
        func item(_ title: String, _ page: Int, _ children: [PDFOutline] = []) throws -> PDFOutline {
            let item = PDFOutline()
            item.label = title
            item.destination = PDFDestination(page: try XCTUnwrap(document.page(at: page - 1)), at: CGPoint(x: 0, y: 300))
            for (index, child) in children.enumerated() { item.insertChild(child, at: index) }
            return item
        }
        let root = PDFOutline()
        root.insertChild(try item("Kitap", 1, [
            try item("Kısım 1", 1, [try item("Bölüm 1", 2), try item("Bölüm 2", 3)]), try item("Kısım 2", 4, [try item("Bölüm 3", 5)]),
        ]), at: 0)
        document.outlineRoot = root
        let book = try await book(try XCTUnwrap(document.dataRepresentation()), "a.pdf")
        XCTAssertEqual(book.chapters.map(\.title), ["Kısım 1", "Bölüm 1", "Bölüm 2", "Kısım 2", "Bölüm 3"])
        XCTAssertEqual(book.chapters.map { book.page(at: $0.start) }, [1, 2, 3, 4, 5])
    }

    /// Önceki sayfanın tam satırla biten paragrafına başlık yapışmaz; numarasız ya da iki satırlık başlık da bulunur.
    func testPDFHeadingsAreSeparated() {
        let lines = ["12", "Uzun bir", "Yolculuğun Sonu", "Ertesi gün deniz sakindi."]
        XCTAssertEqual(
            PDFFormat.separating(["3. UZUN BİR YOLCULUĞUN SONU"], in: lines),
            ["12", "", "Uzun bir", "Yolculuğun Sonu", "", "Ertesi gün deniz sakindi."]
        )
        XCTAssertEqual(PDFFormat.separating(["Ertesi gün", "Yok", ""], in: lines), lines, "yazının içindeki söz başlık değildir")
        XCTAssertEqual(PDFFormat.separating(["Bir"], in: []), [])

        var draft = BookDraft()
        let first = "Bu satır sayfanın sonuna dek uzanıyor ve burada bitiyor."
        let second = "Sonraki satır da sayfanın sonuna dek sürüyor ve bitiyor."
        let third = "Ertesi sabah deniz sakin, gökyüzü ise açık ve maviydi."
        draft.addPages([[first, second], ["Yeni Bölüm", third]], headings: [1: ["Yeni Bölüm"]])
        XCTAssertEqual(draft.paragraphs, ["\(first) \(second)", "Yeni Bölüm", third])
    }

    /// Aynı sayfada başlayan iki bölüm, başlıklarının yerinden başlar.
    func testTwoChaptersOnOnePDFPage() async throws {
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 500)).pdfData { context in
            context.beginPage()
            for (text, y) in [
                ("Önceki öykünün sonu burada.", 40.0), ("1. Işıklı Köy", 120), ("Köyde ışıklar yandı.", 160), ("2. Deniz", 260),
                ("Deniz sakindi.", 300),
            ] { (text as NSString).draw(at: CGPoint(x: 20, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: 12)]) }
        }
        let document = try XCTUnwrap(PDFDocument(data: pdf))
        let root = PDFOutline()
        for (index, title) in ["1. IŞIKLI KÖY", "2. Deniz"].enumerated() {
            let item = PDFOutline()
            item.label = title
            item.destination = PDFDestination(page: try XCTUnwrap(document.page(at: 0)), at: .zero)
            root.insertChild(item, at: index)
        }
        document.outlineRoot = root
        let book = try await book(try XCTUnwrap(document.dataRepresentation()), "a.pdf")
        XCTAssertEqual(book.chapters.map { book.sentence(at: $0.start).text }, ["1. Işıklı Köy", "2. Deniz"], "\(book.sentences)")
    }

    /// Harfin yerine başka bir karakter yazan PDF'ler.
    func testBrokenLettersInPDFAreRepaired() async throws {
        let lines = [
            "Yaşlı adam kapıyı açtı ve ılık rüzgârı içine çekti.", "Sabah ışığı bahçedeki ağaçların altına yayılmıştı.",
            "Kızı arkasından baktı, sonra ağır ağır yanına vardı.",
        ]
        for isComposite in [false, true] {
            for target in ["0000", "FFFD", "0001", "E0C5"] {
                // Aynı satırla başlayan sayfalarda o satır kitabın adı sayılırdı.
                let data = BrokenPDF.data([lines, lines.reversed()], codes: ["ı": target], isComposite: isComposite)
                let texts = try await book(data, "a.pdf").sentences.map(\.text)
                print("FePlay: bozuk harf \(target) \(isComposite): \(texts.count) cümle")
                XCTAssertEqual(texts, lines + lines.reversed(), "\(target) \(isComposite)")
            }
        }
    }

    func testBrokenLetters() {
        /// Her sayfada tek satır.
        func repaired(_ lines: [String]) -> [String] { BrokenLetters.repaired(lines.map { [$0] }, words: TurkishWords.shared).pages.map { $0[0] } }
        let proof = "Kap� aç�k kald�, �ş�k yand�, k�z uyand�."
        let sound = "Kapı açık kaldı, ışık yandı, kız uyandı."
        for (line, expected) in [
            ("Çocuk anlatt�. �nsanlar �yi dinledi.", "Çocuk anlattı. İnsanlar iyi dinledi."), ("KAPI AÇ�K", "KAPI AÇIK"),
            ("�Madde ve � imi", "�Madde ve � imi"), ("Breuer’� gördüm", "Breuer’ı gördüm"), ("Avrupa�nın yarısı", "Avrupa’nın yarısı"),
            ("Zorbalıkzurnası Mıknat�slıyan", "Zorbalıkzurnası Mıknatıslıyan"), ("Bu satır sağlam.", "Bu satır sağlam."),
        ] {
            for sign in ["�", "\0", "\u{1}", "\u{9D}", "\u{F0C5}"] {
                func signed(_ text: String) -> String { text.replacingOccurrences(of: "�", with: sign) }
                XCTAssertEqual(repaired([signed(proof), signed(line)]), [sound, signed(expected)], "\(sign.unicodeScalars.first!.value)")
            }
        }

        // Farklı harflerin farklı işaretleri ayrı ayrı bulunur.
        XCTAssertEqual(
            repaired(["Ba\u{1}ka bir ki\u{1}i ko\u{1}tu, k\u{2}rm\u{2}z\u{2} kap\u{2} aç\u{2}k kald\u{2}, sand\u{2}k ta\u{1}\u{2}d\u{2}."]),
            ["Başka bir kişi koştu, kırmızı kapı açık kaldı, sandık taşıdı."]
        )

        // Hepsi aynı işaret olmuş harfler bilinen sözcüklerden bulunur ama sayfanın resmine de bakılması istenir.
        let mixed = BrokenLetters.repaired([["Ya�l� adam d���nd�, a�a�lar�n alt�ndaki k�z g�l�ms�yordu, �imdi �ocuk k���k bir ku� g�rd�."], ["Sağlam sayfa."]], words: TurkishWords.shared)
        XCTAssertEqual(mixed.unsure, [0])
        XCTAssertEqual(mixed.pages[1], ["Sağlam sayfa."])

        // Türkçe olmayan yazıda harf uydurulmaz.
        let english = BrokenLetters.repaired([["The o�ce di�ers, they �nd a su�cient e�ect."], ["� One", "� Two", "�Three"]], words: nil)
        XCTAssertEqual(english.pages[0], ["The o�ce di�ers, they �nd a su�cient e�ect."])
        XCTAssertEqual(english.unsure, [0])
    }

    /// Her sözcüğü bozuk kalın bir kitap da makul sürede onarılır.
    func testLargeBrokenBook() {
        let page = Array(repeating: "Yaşlı adam kapıyı açtı, �ş�klar yand�; k�z�n sesi uzaktan duyuluyordu.", count: 30)
        let signs: [Character] = ["�", "\u{1}"]
        // Harfleri rastgele yitmiş, hiçbiri öbürüne benzemeyen sözcükler.
        var seed = 7
        func next(_ limit: Int) -> Int {
            seed = (seed * 1_103_515_245 + 12345) % 2_147_483_648
            return seed / 65536 % limit
        }
        let letters = Array("aeiıoöuübcçdfgğhjklmnprsştvyz")
        var noise: [[String]] = []
        for _ in 0..<300 {
            var lines: [String] = []
            for _ in 0..<30 {
                var line = ""
                for place in 1...64 {
                    line.append(place % 8 == 0 ? " " : next(5) == 0 ? signs[next(2)] : letters[next(letters.count)])
                }
                lines.append(line)
            }
            noise.append(lines)
        }
        let start = Date.now
        let result = BrokenLetters.repaired(Array(repeating: page, count: 300) + noise, words: TurkishWords.shared)
        let seconds = Date.now.timeIntervalSince(start)
        print("FePlay: bozuk kitap: \(seconds) sn")
        XCTAssertLessThan(seconds, 30)
        XCTAssertEqual(result.pages.count, 600)
    }

    func testLostLettersAreNoticed() throws {
        let page = Array(repeating: "Yaşlı adam kapıyı açtı ve ılık rüzgârı içine çekti; ağaçların altında üç çocuk gördü.", count: 10)
        XCTAssertNil(LostLetters(in: [page]))
        XCTAssertNil(LostLetters(in: [["Kitab aldı."]]), "kısa yazıdan anlaşılmaz")
        XCTAssertNil(LostLetters(in: [page.map(\.decomposedStringWithCanonicalMapping)]), "ayrı yazılmış işaretler eksik değildir")
        let broken = page.map { $0.filter { $0 != "ı" } }
        let lost = try XCTUnwrap(LostLetters(in: [broken]))
        XCTAssertTrue(lost.areFound(in: page, of: broken))
        XCTAssertFalse(lost.areFound(in: broken, of: broken))
        XCTAssertFalse(lost.areFound(in: [], of: broken))
        // İşaretsiz harflerle yazılmış belge eksik değildir; resmi düzeltilerek okunsa da yazısı kalır.
        let plain = page.map { $0.replacingOccurrences(of: "ı", with: "i") }
        XCTAssertFalse(try XCTUnwrap(LostLetters(in: [plain])).areFound(in: page, of: plain))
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

    /// Satır başındaki sayı, liste numarası gibi görünse de okunmadan geçilmez.
    func testMarkdownNumbers() {
        func check(_ text: String, _ expected: [String], line: UInt = #line) {
            XCTAssertEqual(MarkdownFormat.read(text).paragraphs, expected, line: line)
        }
        check("19. yüzyıl başında.", ["19. yüzyıl başında."])
        check("19. Yüzyıl Avrupası", ["19. Yüzyıl Avrupası"])
        check("Bu olay\n19. yüzyılda oldu.", ["Bu olay 19. yüzyılda oldu."])
        check("Tahta\n3. Selim çıktı.", ["Tahta 3. Selim çıktı."])
        check("Savaş\n1. dünya savaşıydı.", ["Savaş 1. dünya savaşıydı."])
        check("Cumhuriyet\n1923. Sonrası bilinir.", ["Cumhuriyet 1923. Sonrası bilinir."])
        check("> Alıntı\n> 20. yüzyıldan", ["Alıntı 20. yüzyıldan"])
        // Listeler madde madde kalır.
        check("Liste:\n1. Elma\n2. Armut", ["Liste:", "1. Elma", "2. Armut"])
        check("Liste\n1) Elma\n2) Armut", ["Liste", "1) Elma", "2) Armut"])
        check("1. elma\n2. armut\n- kiraz", ["1. elma", "2. armut", "kiraz"])
        check("Şunlar:\n1. elma\n1. armut", ["Şunlar:", "1. elma", "1. armut"])
        check("1. Elma\n   kırmızı\n\n   ve tatlı\n\n2. Armut\n3. Ayva", ["1. Elma kırmızı", "ve tatlı", "2. Armut", "3. Ayva"])
        check("- Uzun bir madde\n  19. yüzyıldan\n- Öbürü", ["Uzun bir madde 19. yüzyıldan", "Öbürü"])
        check("1. Elma\n\nSonra\n3. Selim geldi.", ["1. Elma", "Sonra 3. Selim geldi."])
        check("99999999999999999999. sayı", ["99999999999999999999. sayı"])
    }

    func testMarkdownKeepsEscapedAndPlainMarks() {
        func text(_ text: String) -> [String] { MarkdownFormat.read(text).paragraphs }
        XCTAssertEqual(text("Breuer\\'in \\*yıldızlı\\* sözü \\[1\\] ve 5 \\< 6"), ["Breuer'in *yıldızlı* sözü [1] ve 5 < 6"])
        XCTAssertEqual(text("1986\\. Güzel bir yıl \\\\ son"), ["1986. Güzel bir yıl \\ son"])
        XCTAssertEqual(text("# C#\n## Giriş ##\n**Kalın** _yazı_ ve [bağ](http://x)"), ["C#", "Giriş", "Kalın yazı ve bağ"])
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
