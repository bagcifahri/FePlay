import CoreText
import PDFKit
import XCTest
@testable import FePlay

/// Taranmış belgeler: yazı resme çevrilir, yeniden okunur ve harf harf karşılaştırılır.
@MainActor
final class ScanTests: XCTestCase {
    private var folder: URL!
    private var store: ScanStore { ScanStore(directory: folder.appending(path: "yazilar")) }

    /// Türkçenin bütün harfleri, karıştırılmaya en yatkın yan yana gelişleriyle.
    private static let first = [
        "Kristin o sabah İstanbul'a giden trene bindiğinde ığıl ığıl akan ırmağın üstünde ince bir sis vardı. Istıraplı bir gecenin ardından ılık rüzgâr yüzünü okşuyor, uzaktaki köyün ışıkları birer birer sönüyordu.",
        "Yaşlı adam cebinden buruşuk bir mektup çıkardı; üstünde bir tarih yazıyordu. Öğretmen Işıl Hanım, İhsan Bey'in söylediklerini düşünüp güldü.",
    ]
    private static let second = [
        "Çarşıdaki fırıncı, üzümlü çöreklerin fiyatını artırmıştı. Müşteriler söylenerek kuyruğa girdiler. Bağdaş kurup oturan dedesi, ağır ağır başını salladı.",
        "Üşüyen ellerini ovuşturdu, ağzındaki lokmayı yuttu, sonra eşiğe doğru yürüdü. Şoför kapıyı açtı; içeriden hafif bir ıhlamur kokusu yayıldı.",
    ]

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: folder) }

    // MARK: Örnekler

    /// Kitap sayfası gibi dizilmiş yazının resmi.
    private func page(_ paragraphs: [String], dpi: Double = 200, font: String = "TimesNewRomanPSMT", ink: Double = 0) -> UIImage {
        let size = CGSize(width: 420, height: 595)
        let format = UIGraphicsImageRendererFormat()
        format.scale = dpi / 72
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.97, green: 0.95, blue: 0.9, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let style = NSMutableParagraphStyle()
            style.alignment = .justified
            style.firstLineHeadIndent = 14
            style.lineSpacing = 3
            (paragraphs.joined(separator: "\n") as NSString).draw(
                in: CGRect(x: 40, y: 40, width: 340, height: 515),
                withAttributes: [
                    .font: UIFont(name: font, size: 11) ?? .systemFont(ofSize: 11), .paragraphStyle: style,
                    .foregroundColor: UIColor(white: ink, alpha: 1),
                ]
            )
        }
    }

    private func pdf(_ images: [UIImage]) -> Data {
        let bounds = CGRect(x: 0, y: 0, width: 420, height: 595)
        return UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            for image in images {
                context.beginPage()
                image.draw(in: bounds)
            }
        }
    }

    private func file(_ data: Data, _ name: String) throws -> URL {
        let url = folder.appending(path: name)
        try data.write(to: url)
        return url
    }

    private func scan(_ url: URL, prefersImages: Bool = false) async throws -> (book: Book, progress: [Int]) {
        var progress: [Int] = []
        let book = try await BookReader.read(url, prefersImages: prefersImages, store: store) { done, _ in progress.append(done) }
        return (book, progress)
    }

    private func text(_ book: Book) -> String { book.sentences.map(\.text).joined(separator: " ") }

    /// Kaç harfin yanlış, eksik ya da fazla okunduğu.
    private func mistakes(_ got: String, _ expected: String) -> Int {
        let (a, b) = (Array(expected), Array(got))
        var row = Array(0...b.count)
        for i in a.indices {
            var diagonal = row[0]
            row[0] = i + 1
            for j in b.indices {
                let value = min(row[j + 1] + 1, row[j] + 1, diagonal + (a[i] == b[j] ? 0 : 1))
                diagonal = row[j + 1]
                row[j + 1] = value
            }
        }
        return row[b.count]
    }

    // MARK: Testler

    func testScannedPDFIsReadOnceAndRemembered() async throws {
        let url = try file(pdf([page(Self.first), page(Self.second)]), "tarama.pdf")
        do {
            _ = try await BookReader.read(url, store: store)
            XCTFail("sayfalar izin verilmeden okunmamalı")
        } catch { XCTAssertEqual(error as? BookError, .scanned) }

        let (book, progress) = try await scan(url)
        XCTAssertEqual(progress, [0, 1, 2])
        XCTAssertEqual(book.pageStarts.count, 2)
        XCTAssertEqual(book.language, "tr")
        XCTAssertEqual(text(book), (Self.first + Self.second).joined(separator: " "))

        // İkinci kez hiçbir sayfa okunmaz; dosya bilgisi de saklanan yazıyı kullanır.
        let second = try await scan(url)
        XCTAssertEqual(second.progress, [])
        let again = try await BookReader.read(url, store: store)
        XCTAssertEqual(text(again), text(book))
    }

    func testInterruptedScanContinues() async throws {
        let url = try file(pdf([page(Self.first), page(Self.second)]), "yarim.pdf")
        store.save([0: ["Önceden okunmuş sayfa."]], of: MediaItem(url: url).fingerprint)
        let (book, progress) = try await scan(url)
        XCTAssertEqual(progress, [1, 2])
        XCTAssertTrue(text(book).hasPrefix("Önceden okunmuş sayfa."), text(book))
        XCTAssertTrue(text(book).contains("ıhlamur kokusu yayıldı."), text(book))
    }

    /// Soluk, küçük ve kötü sıkıştırılmış sayfalar.
    func testPoorScansKeepTurkishLetters() async throws {
        let expected = Self.first.joined(separator: " ")
        for (name, font, dpi, ink, quality) in [
            ("normal", "TimesNewRomanPSMT", 150.0, 0.0, 0.5), ("soluk", "Georgia", 200.0, 0.45, 0.4),
            ("eğik", "Baskerville-Italic", 200.0, 0.1, 0.4), ("daktilo", "Courier", 150.0, 0.1, 0.4),
        ] {
            let data = try XCTUnwrap(page(Self.first, dpi: dpi, font: font, ink: ink).jpegData(compressionQuality: quality))
            let got = text(try await scan(try file(data, "\(name).jpg")).book)
            let count = mistakes(got, expected)
            print("FePlay: \(name): \(count) yanlış harf\n\(got)")
            XCTAssertLessThanOrEqual(count, 3, "\(name): \(got)")
        }
    }

    /// Yan ya da ters çekilmiş sayfa, düz sayfa kadar doğru okunur.
    func testTurnedPhotosAreRead() async throws {
        let upright = page(Self.second)
        for (name, turns) in [("sağa yatık", 1.0), ("ters", 2.0), ("sola yatık", 3.0)] {
            let isSideways = turns != 2
            let size = isSideways ? CGSize(width: 595, height: 420) : CGSize(width: 420, height: 595)
            let turned = UIGraphicsImageRenderer(size: size, format: upright.imageRendererFormat).image { context in
                context.cgContext.translateBy(x: size.width / 2, y: size.height / 2)
                context.cgContext.rotate(by: turns * .pi / 2)
                upright.draw(at: CGPoint(x: -210, y: -297.5))
            }
            let data = try XCTUnwrap(turned.jpegData(compressionQuality: 0.9))
            let got = text(try await scan(try file(data, "\(name).jpg")).book)
            XCTAssertLessThanOrEqual(mistakes(got, Self.second.joined(separator: " ")), 3, "\(name): \(got)")
        }
    }

    func testPageWithoutTextIsReported() async throws {
        let url = try file(pdf([UIGraphicsImageRenderer(size: CGSize(width: 420, height: 595)).image { _ in }]), "bos.pdf")
        do {
            _ = try await scan(url)
            XCTFail("boş belge açılmamalı")
        } catch { XCTAssertEqual(error as? BookError, .unreadable) }
    }

    func testScannedPagesAreChosen() {
        let full = [String(repeating: "yazı ", count: 50)]
        XCTAssertEqual(PDFFormat.scannedPages([full, full, full]), [])
        XCTAssertEqual(PDFFormat.scannedPages([[], full, full, []]), [], "yalnızca kapaklar resim")
        XCTAssertEqual(PDFFormat.scannedPages([[], full, [], full]), [0, 2])
        XCTAssertEqual(PDFFormat.scannedPages([["site.com"], ["site.com"], full]), [0, 1])
        XCTAssertEqual(PDFFormat.scannedPages([full, ["İKİNCİ BÖLÜM"], full]), [])
    }

    func testRealTextIsNotReplacedByItsPicture() async throws {
        let bounds = CGRect(x: 0, y: 0, width: 420, height: 595)
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            context.beginPage()
            ("Kısa bir not: yarın görüşürüz." as NSString).draw(at: CGPoint(x: 40, y: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 14)])
        }
        let book = try await scan(try file(data, "not.pdf")).book
        XCTAssertEqual(text(book), "Kısa bir not: yarın görüşürüz.")
    }

    /// iOS'un hiç vermediği ya da birbirine karışan harfler sayfanın resminden okunur.
    func testLostLettersAreReadFromThePicture() async throws {
        let first = [
            "Yaşlı adam kapıyı açtı ve sabahın ılık rüzgârını içine çekti.", "Işık bahçedeki ağaçların altına kadar yayılmıştı.",
            "Kızı arkasından baktı, sonra ağır ağır yanına vardı.", "Kıyıdaki kayıkların ipleri yıllardır aynı kazığa bağlıydı.",
            "Balıkçılar akşam çıkardıkları ağları kıyıda kuruttular.", "Uzaktan bakınca sarı ışıklar hâlâ yanıyordu.",
        ]
        let second = ["Ertesi sabah kızın sesi kapının arkasından duyuldu.", "Kadın ayağa kalktı, yavaşça kapıyı araladı."]
        // Türkçenin bütün harfleri birden karışınca belgenin tek bir harfi öne çıkmaz.
        let mixed = [
            [
                "Öğretmen Işıl Hanım, küçük çocuğun söylediklerini düşünüp güldü.", "Çarşıdaki fırıncı, üzümlü çöreklerin fiyatını artırmıştı.",
                "Müşteriler söylenerek kuyruğa girdiler, şoför kapıyı açtı.",
            ],
            ["Bağdaş kurup oturan dedesi, ağır ağır başını salladı.", "Üşüyen ellerini ovuşturdu, ağzındaki lokmayı yuttu, güneşe doğru yürüdü."],
        ]
        let letters = "ıİşŞğĞüÜöÖçÇ".map { ($0, "FFFD" as String?) }
        for (name, data, pages, steps) in [
            ("gelmeyen", BrokenPDF.data([first, second], codes: ["ı": nil], isComposite: true), [first, second], [0, 1, 1, 2]),
            ("karışan", BrokenPDF.data(mixed, codes: Dictionary(uniqueKeysWithValues: letters)), mixed, [0, 1, 2]),
        ] {
            let url = try file(data, "\(name).pdf")
            // Yazısı olan belge, resimleri okunmadan da açılır.
            let quick = try await BookReader.read(url, store: store)
            XCTAssertEqual(quick.pageStarts.count, 2, name)
            let (book, progress) = try await scan(url)
            let expected = pages.joined().joined(separator: " ")
            XCTAssertLessThanOrEqual(mistakes(text(book), expected), 3, "\(name): \(text(book))")
            print("FePlay: \(name): \(progress)\nönce: \(text(quick))\nsonra: \(text(book))")
            // Harfi hiç gelmeyen belgede önce tek bir sayfaya bakılır.
            XCTAssertEqual(progress, steps, name)
            let secondTime = try await scan(url)
            XCTAssertEqual(secondTime.progress, [], name)
            let again = try await BookReader.read(url, store: store)
            XCTAssertEqual(text(again), text(book), name)
        }
    }

    /// İşaretsiz harflerle yazılmış belgenin yazısı olduğu gibi kalır, bütün sayfaları taranmaz.
    func testPlainLettersAreNotLostLetters() async throws {
        let lines = [
            "Yasli adam kapiyi acti ve sabahin ilik havasini icine cekti.", "Isik bahcedeki agaclarin altina kadar yayilmisti.",
            "Kizi arkasindan bakti, sonra agir agir yanina vardi.", "Balikcilar aksam cikardiklari aglari kiyida kuruttular.",
            "Uzaktan bakinca sari isiklar daha yaniyordu.", "Kadin ayaga kalkti, yavasca kapiyi araladi.",
        ]
        let (book, progress) = try await scan(try file(BrokenPDF.data([lines, lines.reversed()], codes: [:]), "isaretsiz.pdf"))
        XCTAssertEqual(text(book), (lines + lines.reversed()).joined(separator: " "))
        XCTAssertLessThanOrEqual(progress.count, 2)
    }

    func testChosenPhotosBecomeOneDocument() async throws {
        let pages = try [Self.first, Self.second].map { try XCTUnwrap(page($0).jpegData(compressionQuality: 0.8)) }
        let url = try ScannedDocument.write([pages[0], Data("resim değil".utf8), pages[1]], named: "Tarama")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertEqual(url.lastPathComponent, "Tarama.pdf")
        XCTAssertEqual(PDFDocument(url: url)?.pageCount, 2)
        let book = try await scan(url).book
        XCTAssertEqual(book.pageStarts.count, 2)
        XCTAssertThrowsError(try ScannedDocument.write([Data()], named: "Boş"))
    }

    // MARK: Düzeltme

    func testWordFrequencies() throws {
        let words = try XCTUnwrap(TurkishWords.shared)
        func value(_ word: String) -> Float { words.frequency(of: word) ?? -1 }
        XCTAssertGreaterThan(value("aynı"), 18)
        XCTAssertGreaterThan(value("üstünde"), 14)
        XCTAssertGreaterThan(value("kristin"), 9)
        for word in ["krıstın", "ağzındakı", "zzzz", ""] { XCTAssertEqual(value(word), -1, word) }
        // Listenin ilk ve son satırı da bulunur.
        XCTAssertGreaterThan(value("aa"), 0)
        // Listede olmayan ekli sözcükler kökünden tanınır; ünlü uyumuna uymayan ek tanınmaz.
        XCTAssertGreaterThan(value("maymunlarımızı"), 0)
        XCTAssertEqual(value("maymunlerimizi"), -1)
        XCTAssertTrue(words.isUndottedName("Isabelle"))
        XCTAssertFalse(words.isUndottedName("Istanbul"))
    }

    func testConfusedLettersAreCorrected() throws {
        var spelling = ScanSpelling(words: try XCTUnwrap(TurkishWords.shared))
        func check(_ text: String, _ expected: String, _ alternatives: [String] = [], line: UInt = #line) {
            XCTAssertEqual(spelling.corrected([.init(text: text, alternatives: alternatives)]), [expected], line: line)
        }
        check("rüzgår hålå Käğıtlarını hâlå", "rüzgâr hâlâ Kâğıtlarını hâlâ")
        check("Istanbul'a, \"Ihsan\" Iki gün", "İstanbul'a, \"İhsan\" İki gün")
        check("ağzındakı eşığe 1lık vard1.", "ağzındaki eşiğe ılık vardı.")
        check("Oğretmen aymı yürüdüi üüstünde", "Öğretmen aynı yürüdü üstünde")
        check("BIRINCI BOLUM: ISTANBUL", "BİRİNCİ BÖLÜM: İSTANBUL")
        check("cocugun gozlugunu", "çocuğun gözlüğünü")
        // Doğru sözcükler, yabancı adlar ve sayılar olduğu gibi kalır.
        for text in [
            "Kristin Martin Isabelle Irene Ingrid Käthe 1957 A1 sayfa 11", "Işıl ılık bir gecede ığıl ığıl akan ırmağa baktı.", "Kızım, kışın kısa günlerini sevmez misin?",
            "Yaşlı balıkçının kayığındaki ağları kurutmuşlardı.", "Samimî bir hâl, manevî bir güç; ölüm ile olum, kar ile kâr.",
        ] { check(text, text) }
        for text in ["II. Bölüm, XVI. yüzyıl, VIII", String(repeating: "I", count: 200), String(repeating: "Il1", count: 9)] {
            let start = Date.now
            check(text, text)
            XCTAssertLessThan(Date.now.timeIntervalSince(start), 2, text)
        }
        // Başka okunuş, tek başına yetmeyen değişikliği inandırıcı kılar.
        check("yaprakların kapah kısmı", "yaprakların kapalı kısmı", ["yaprakların kapalı kısmı"])
        let merged = spelling.merged(.init(text: "1g1 igil akan urmagin"), with: "ığıl ığıl akan ırmağın")
        XCTAssertEqual(merged.text, "ığıl ığıl akan ırmağın")
        XCTAssertEqual(merged.alternatives, ["1g1 igil akan urmagin"])
        XCTAssertEqual(spelling.merged(.init(text: "ığıl akan ırmağın kıyısı"), with: "akan ırmağın").text, "ığıl akan ırmağın kıyısı")
        XCTAssertEqual(spelling.merged(.init(text: "bir gökyüzüi vardı"), with: "Günışığı, bir gökyüzü vardı").text, "bir gökyüzüi vardı")
        // Satır sonunda bölünmüş sözcük birlikte düzeltilir.
        XCTAssertEqual(spelling.corrected([.init(text: "ılık çocuk-"), .init(text: "larımız geldi")]), ["ılık çocuk-", "larımız geldi"])
        XCTAssertEqual(spelling.corrected([.init(text: "ılık cocuk-"), .init(text: "lar, kız")]), ["ılık çocuk-", "lar, kız"])
    }

    func testParagraphsAreFoundFromThePage() {
        func line(_ text: String, x: Double = 0.1, y: Double, width: Double = 0.8) -> PageLayout.Line {
            .init(text: text, box: CGRect(x: x, y: y, width: width, height: 0.02))
        }
        // iOS'un ortasından ayırdığı paragraf birleşir, içeriden başlayan yeni paragraf ayrılır.
        XCTAssertEqual(
            PageLayout.text([
                [line("BİRİNCİ BÖLÜM", x: 0.4, y: 0.9, width: 0.2)],
                [line("Üstünde şöyle yazıyordu,", y: 0.8)],
                [line("Ağustos ayında geldi.", y: 0.77), line("Sonra gitti.", x: 0.14, y: 0.74), line("Bitti.", y: 0.71)],
            ]),
            ["BİRİNCİ BÖLÜM", "", "Üstünde şöyle yazıyordu,", "Ağustos ayında geldi.", "", "Sonra gitti.", "Bitti."]
        )
        XCTAssertEqual(
            PageLayout.joiningRows([line("Sol", y: 0.5, width: 0.2), line("sağ", x: 0.35, y: 0.501, width: 0.2), line("alt", y: 0.4)]).map(\.text),
            ["Sol sağ", "alt"]
        )
        XCTAssertEqual(
            PageLayout.inserting([line("çizelge", y: 0.6)], into: [[line("üst", y: 0.8)], [line("alt", y: 0.3)]]).map { $0.map(\.text) },
            [["üst"], ["çizelge"], ["alt"]]
        )
        XCTAssertEqual(PageText.cleaned("( Şu dağ |"), "— Şu dağ")
        XCTAssertEqual(PageText.cleaned("(Şu dağ)"), "(Şu dağ)")
        XCTAssertNil(PageText.cleaned("| ~"))
    }

    func testOldScansAreRemoved() throws {
        let store = store
        XCTAssertEqual(store.pages(of: "a.pdf|1"), [:])
        store.save([0: ["Bir"], 3: []], of: "a.pdf|1")
        XCTAssertEqual(store.pages(of: "a.pdf|1"), [0: ["Bir"], 3: []])
        XCTAssertEqual(store.pages(of: "a.pdf|2"), [:])
        try Data("bozuk".utf8).write(to: XCTUnwrap(FileManager.default.contentsOfDirectory(at: store.directory, includingPropertiesForKeys: nil).first))
        XCTAssertEqual(store.pages(of: "a.pdf|1"), [:])
    }
}
