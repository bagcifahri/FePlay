import XCTest
@testable import FePlay

/// Voice Dream'in kendi sınıflarının yerine; arşive onun verdiği adlarla yazılır.
@objc(VoiceDreamTestLocation)
private final class Location: NSObject, NSCoding {
    let place: Int

    init(_ place: Int) { self.place = place }
    init?(coder: NSCoder) { nil }
    func encode(with coder: NSCoder) { coder.encode(place, forKey: "absoluteLocation") }
}

@objc(VoiceDreamTestOverlay)
private final class Overlay: NSObject, NSCoding {
    let start: Location
    let note: String?

    init(_ place: Int, note: String? = nil) {
        start = Location(place)
        self.note = note
    }

    init?(coder: NSCoder) { nil }
    func encode(with coder: NSCoder) {
        coder.encode(start, forKey: "startLocation")
        coder.encode(nil as NSString?, forKey: "verificationText")
        coder.encode(note as NSString?, forKey: "note")
    }
}

@MainActor
final class VoiceDreamTests: XCTestCase {
    private var root: URL!
    private var library: LibraryStore!
    private var bookmarks: BookmarkStore!
    private var positions: PositionStore!
    private var importer: VoiceDreamImporter!

    /// Voice Dream'in yazısı, FePlay'inkinden farklı bölünmüştür.
    private let sentences = (1...300).map { "Bu, kitabın \($0) numaralı cümlesidir ve Işık Şehri'nde geçer." }
    private var text: String { "Kapak  Sayfası\n" + sentences.joined(separator: " \n") }

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: "voice-dream")!
        defaults.removePersistentDomain(forName: "voice-dream")
        library = LibraryStore(directory: root.appending(path: "Kaydedilenler"), defaults: defaults)
        bookmarks = BookmarkStore(directory: root)
        positions = PositionStore(defaults: defaults)
        importer = VoiceDreamImporter(library: library, bookmarks: bookmarks, positions: positions)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: root) }

    private func archive(_ values: [String: Any]) throws -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: false)
        archiver.outputFormat = .binary
        archiver.setClassName("DocumentLocation", for: Location.self)
        archiver.setClassName("DocumentOverlayObject", for: Overlay.self)
        archiver.encode(NSMutableDictionary(dictionary: values), forKey: "root")
        archiver.finishEncoding()
        return archiver.encodedData
    }

    private func place(_ sentence: Int) -> Int { (text as NSString).range(of: sentences[sentence]).location }

    /// `Library/<kimlik>/` klasörünü kurar.
    @discardableResult
    private func addBook(
        title: String, file: String?, contents: Data? = nil, cursor: Int = 0, bookmarks: [Overlay] = [], annotations: [Overlay] = []
    ) throws -> URL {
        let folder = root.appending(path: "Voice Dream/Library/\(UUID().uuidString)")
        let metadata = folder.appending(path: "Metadata.vdrmetadata")
        try FileManager.default.createDirectory(at: metadata, withIntermediateDirectories: true)
        try archive([
            "title": title, "cursor": Overlay(cursor), "bookmarks": NSMutableArray(array: bookmarks),
            "annotations": NSMutableArray(array: annotations), "isCompleted": false,
            "lastOpenDate": Date(timeIntervalSinceReferenceDate: 799_348_813),
        ]).write(to: metadata.appending(path: "UserMetadata"))
        try archive(["contentFileName": file ?? "", "format": "PDF"]).write(to: metadata.appending(path: "StaticMetadata"))
        try Data(text.utf8).write(to: metadata.appending(path: "AbsoluteText.txt"))
        if let file { try (contents ?? Data(sentences.joined(separator: "\n\n").utf8)).write(to: folder.appending(path: file)) }
        return folder
    }

    private var voiceDream: URL { root.appending(path: "Voice Dream") }

    func testArchiveIsReadWithoutItsClasses() throws {
        let data = try archive([
            "title": "Işıklı Kitap", "sayı": 70_000, "eksi": -3, "tarih": Date(timeIntervalSinceReferenceDate: 12.5),
            "yer": Overlay(105_438, note: "Not"), "boş": NSNull(), "liste": (0..<40).map { "öğe \($0)" },
        ])
        let root = try XCTUnwrap(KeyedArchive(data)?.root)
        XCTAssertEqual(root["title"]?.text, "Işıklı Kitap")
        XCTAssertEqual(root["sayı"]?.number, 70_000)
        XCTAssertEqual(root["eksi"]?.number, -3)
        XCTAssertEqual(root["tarih"]?.date, Date(timeIntervalSinceReferenceDate: 12.5))
        XCTAssertEqual(root["yer"]?["startLocation"]?["absoluteLocation"]?.number, 105_438)
        XCTAssertEqual(root["yer"]?["note"]?.text, "Not")
        XCTAssertNil(root["yer"]?["verificationText"]?.text)
        XCTAssertEqual(root["liste"]?.items.count, 40)
        XCTAssertEqual(root["liste"]?.items.last?.text, "öğe 39")
        XCTAssertNil(root["yok"])
    }

    /// Bozuk dosya uygulamayı kapatmamalı.
    func testDamagedArchives() throws {
        XCTAssertNil(KeyedArchive(Data()))
        XCTAssertNil(KeyedArchive(Data(repeating: 0xFF, count: 200)))
        let data = try archive(["title": "Kitap", "cursor": Overlay(5), "bookmarks": [Overlay(7)]])
        for index in data.indices {
            for value in [UInt8(0), 0x5F, 0x7F, 0xAF, 0xDF, 0xFF] {
                var damaged = data
                damaged[index] = value
                guard let root = KeyedArchive(damaged)?.root else { continue }
                _ = root["title"]?.text
                _ = root["cursor"]?["startLocation"]?["absoluteLocation"]?.number
                _ = root["bookmarks"]?.items.map { $0["startLocation"]?["absoluteLocation"]?.number }
                _ = root["cursor"]?.date
            }
        }
        for count in 0..<data.count { _ = KeyedArchive(data.prefix(count))?.root["title"]?.text }
    }

    func testPlacesAreFoundByTheirWords() async throws {
        let file = root.appending(path: "kitap.txt")
        try Data(sentences.joined(separator: "\n\n").utf8).write(to: file)
        let book = try await BookReader.read(file)
        let alignment = TextAlignment(text, to: book)
        XCTAssertEqual(alignment.offset(matching: 0), 0)
        for index in [0, 1, 57, 150, 299] {
            XCTAssertEqual(book.sentence(at: alignment.offset(matching: place(index))).text, sentences[index])
        }
        XCTAssertEqual(alignment.offset(matching: text.utf16.count), book.length)
        // Hiç ortak söz yoksa oranla bulunur.
        let other = TextAlignment(String(repeating: "qwx zzk ", count: 1000), to: book)
        XCTAssertEqual(Double(other.offset(matching: 4000)), Double(book.length) / 2, accuracy: Double(book.length) / 20)
    }

    func testBooksComeWithTheirPlacesAndMarks() async throws {
        try addBook(
            title: "Yaşlı Balıkçı", file: "yasli balikci.txt", cursor: place(120),
            bookmarks: [Overlay(place(20)), Overlay(place(10))], annotations: [Overlay(place(30), note: "Önemli")]
        )
        let report = try await importer.importBooks(from: voiceDream)
        XCTAssertEqual(report, .init(added: 1, positions: 1, bookmarks: 3))
        XCTAssertNil(importer.status)

        let saved = try XCTUnwrap(library.items.first)
        XCTAssertEqual(saved.title, "Yaşlı Balıkçı")
        XCTAssertEqual(saved.fileName, "yasli balikci.txt")
        XCTAssertEqual(library.folder(saved.folderID)?.name, "Voice Dream")
        let item = library.mediaItem(for: saved)
        let book = try await BookReader.read(item.url)
        XCTAssertEqual(saved.duration, book.duration)
        func sentence(at time: Double) -> String { book.sentence(at: book.offset(at: time)).text }
        XCTAssertEqual(sentence(at: positions.position(for: item, mode: .always)), sentences[120])
        let marks = bookmarks.bookmarks(for: item)
        XCTAssertEqual(marks.map(\.name), ["Yer işareti 1", "Yer işareti 2", "Vurgu 1"])
        XCTAssertEqual(marks.map(\.note), ["", "", "Önemli"])
        XCTAssertEqual(marks.map { sentence(at: $0.time) }, [sentences[10], sentences[20], sentences[30]])

        // İkinci kez aktarınca hiçbir şey çoğalmaz; FePlay'de okunan yer geri alınmaz.
        positions.save(book.time(at: book.sentences[200].start), duration: book.duration, for: item)
        let again = try await importer.importBooks(from: voiceDream.appending(path: "Library"))
        XCTAssertEqual(again, .init(existing: 1))
        XCTAssertEqual(library.items.count, 1)
        XCTAssertEqual(bookmarks.bookmarks(for: item).count, 3)
        XCTAssertEqual(sentence(at: positions.position(for: item, mode: .always)), sentences[200])
    }

    /// FePlay'in okuyamadığı ya da dosyası olmayan kitabın düz yazısı alınır.
    func testUnreadableBooksUseTheirText() async throws {
        try addBook(title: "Eski / Kitap", file: "kitap.mobi", contents: Data([1, 2, 3]), cursor: place(80))
        try addBook(title: "Dosyasız", file: nil)
        try addBook(title: "Bozuk", file: "bozuk.epub", contents: Data([1, 2, 3]))
        let report = try await importer.importBooks(from: voiceDream)
        XCTAssertEqual(report, .init(added: 3, positions: 1))
        XCTAssertEqual(Set(library.items.map(\.title)), ["Eski / Kitap", "Dosyasız", "Bozuk"])
        XCTAssertEqual(Set(library.items.map(\.fileName)), ["Eski - Kitap.txt", "Dosyasız.txt", "Bozuk.txt"])
    }

    func testOneBadBookDoesNotStopTheOthers() async throws {
        try addBook(title: "İyi", file: "iyi.txt")
        let bad = try addBook(title: "Kötü", file: "kotu.txt")
        try Data("bozuk".utf8).write(to: bad.appending(path: "Metadata.vdrmetadata/UserMetadata"))
        let report = try await importer.importBooks(from: voiceDream)
        XCTAssertEqual(report.added, 1)
        XCTAssertEqual(report.failures.count, 1)
        XCTAssertTrue(report.failures[0].hasPrefix("kotu:"), report.failures[0])
        XCTAssertTrue(VoiceDreamImporter.detail(report).contains("1 kitap alınamadı"))
    }

    func testWrongFolder() async throws {
        try FileManager.default.createDirectory(at: voiceDream, withIntermediateDirectories: true)
        do {
            _ = try await importer.importBooks(from: voiceDream)
            XCTFail("boş klasör kabul edildi")
        } catch {
            XCTAssertTrue(error is VoiceDreamImporter.ImportError)
        }
        XCTAssertTrue(library.folders.isEmpty)
    }
}
