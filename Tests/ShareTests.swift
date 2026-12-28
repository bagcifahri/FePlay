import XCTest
@testable import FePlay

@MainActor
final class ShareTests: XCTestCase {
    private var root: URL!
    private var inbox: Inbox!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        inbox = try Inbox(directory: root.appending(path: "Gelenler"))
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: root)
    }

    private func provider(_ name: String, contents: String = "ses") throws -> NSItemProvider {
        let folder = root.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try Data(contents.utf8).write(to: url)
        let provider = try XCTUnwrap(NSItemProvider(contentsOf: url))
        provider.suggestedName = name
        return provider
    }

    private func share(_ providers: [NSItemProvider]) async -> ShareModel.Summary? {
        let model = ShareModel()
        await model.importFiles(from: providers, to: inbox)
        guard case let .finished(summary) = model.phase else { return nil }
        return summary
    }

    func testMixedFilesAreReportedSeparately() async throws {
        let result = await share([
            try provider("Bir.mp3"), try provider("Arşiv.zip"), try provider("İki.mp4"), NSItemProvider(object: "yazı" as NSString),
        ])
        let summary = try XCTUnwrap(result)
        XCTAssertEqual(summary.added, 2)
        XCTAssertEqual(summary.failures, [ShareModel.Failure(name: "Arşiv.zip", reason: .notSupported)])
        XCTAssertEqual(Set(try inbox.items().map(\.name)), ["Bir", "İki"])
        XCTAssertEqual(ShareText.title(summary), "2 dosya eklendi")
        XCTAssertTrue(ShareText.detail(summary).hasPrefix("1 dosya eklenemedi."))
    }

    func testDocumentsAndPlainText() async throws {
        let files = await share([try provider("Kitap.pdf"), try provider("Not.txt"), NSItemProvider(object: "yazı" as NSString)])
        XCTAssertEqual(files?.added, 2)
        let text = await share([NSItemProvider(object: "Seçilen yazı." as NSString)])
        XCTAssertEqual(text?.added, 1, "\(String(describing: text))")
        XCTAssertEqual(Set(try inbox.items().map(\.url.lastPathComponent)), ["Kitap.pdf", "Not.txt", "Paylaşılan metin.txt"])
    }

    func testSameFileIsNotAddedTwiceButDifferentContentsAre() async throws {
        _ = await share([try provider("Bir.mp3", contents: "aaa")])
        let again = await share([try provider("Bir.mp3", contents: "aaa")])
        XCTAssertEqual(again, ShareModel.Summary(added: 0, existing: 1))
        XCTAssertEqual(ShareText.title(try XCTUnwrap(again)), "Bu dosya zaten eklenmiş")

        let other = await share([try provider("Bir.mp3", contents: "bbb")])
        XCTAssertEqual(other?.added, 1)
        XCTAssertEqual(try inbox.items().count, 2)
    }

    func testMissingStorageAndCancel() async throws {
        let model = ShareModel()
        await model.importFiles(from: [try provider("Bir.mp3")], to: nil)
        XCTAssertEqual(model.phase, .storageUnavailable)

        let cancelled = ShareModel()
        await cancelled.importFiles(from: [try provider("Bir.mp3")], to: inbox)
        await cancelled.cancel()
        XCTAssertTrue(try inbox.items().isEmpty)
    }

    /// "Şimdi Oynat", yeni eklenen ve zaten duran dosyaları paylaşıldıkları sırayla çalar.
    func testPlayLinkCarriesFileNames() async throws {
        _ = await share([try provider("Bir.mp3", contents: "eski")])
        let model = ShareModel()
        await model.importFiles(
            from: [try provider("Şarkı & söz? 1+1.mp3"), try provider("Bir.mp3", contents: "eski"), try provider("Bir.mp3", contents: "yeni")],
            to: inbox
        )
        XCTAssertEqual(model.fileNames, ["Şarkı & söz? 1+1.mp3", "Bir.mp3", "Bir 2.mp3"])
        let link = try XCTUnwrap(PlayLink.url(for: model.fileNames))
        XCTAssertEqual(PlayLink.fileNames(in: link), model.fileNames)
        XCTAssertNil(PlayLink.fileNames(in: URL(filePath: "/tmp/a.mp3")))
    }

    func testChosenPlacesAreWrittenAtOnce() async throws {
        let desk = ShareDesk(directory: root)
        XCTAssertTrue(ShareModel(desk: desk).targets.isEmpty)
        let folder = ShareTarget(id: UUID(), name: "Dersler", isLocked: true)
        let lists = ["Akşam", "Spor", "Yolculuk"].map { ShareTarget(id: UUID(), name: $0, isLocked: false) }
        try desk.write(ShareTargets(folders: [folder], playlists: lists))

        let model = ShareModel(desk: desk)
        XCTAssertEqual(model.targets.folders, [folder])
        await model.importFiles(from: [try provider("Bir.mp3")], to: inbox)
        XCTAssertTrue(desk.requests().isEmpty)
        XCTAssertTrue(model.choose(folder: folder.id))
        model.toggle(playlist: lists[2].id)
        model.toggle(playlist: lists[0].id)
        let saved = desk.requests().map(\.destination)
        XCTAssertEqual(saved, [ShareDestination(fileNames: ["Bir.mp3"], folderID: folder.id, playlistIDs: [lists[2].id, lists[0].id])])
        XCTAssertEqual(model.chosenPlaylists.map(\.name), ["Akşam", "Yolculuk"])

        model.choose(folder: nil)
        model.toggle(playlist: lists[2].id)
        model.toggle(playlist: lists[0].id)
        XCTAssertTrue(desk.requests().isEmpty, "seçim kalmayınca istek de silinir")
    }

    func testPlaceText() {
        let summary = ShareModel.Summary(added: 1)
        XCTAssertEqual(ShareText.detail(summary), "FePlay'i açtığında Kaydedilenler'de bulabilirsin.")
        XCTAssertEqual(ShareText.detail(summary, folder: "Dersler"), "FePlay'i açtığında Dersler klasörüne eklenecek.")
        XCTAssertEqual(
            ShareText.detail(summary, playlists: ["Akşam", "Spor", "Yolculuk"]),
            "FePlay'i açtığında Akşam, Spor ve Yolculuk listelerine eklenecek."
        )
    }

    func testReasonIsFoundInsideOtherErrors() {
        let full = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: 512, userInfo: [NSUnderlyingErrorKey: full])
        XCTAssertEqual(ShareModel.reason(for: wrapped), .noSpace)
        XCTAssertEqual(ShareModel.reason(for: URLError(.notConnectedToInternet)), .notDownloaded)
        XCTAssertEqual(ShareModel.reason(for: CocoaError(.fileReadCorruptFile)), .unreadable)
    }

    /// iOS'un bıraktığı kopya taşınır, yerinde açılan dosyaya dokunulmaz.
    func testIncomingCopiesAreMovedAndOriginalsStay() throws {
        let original = root.appending(path: "Asıl.mp3")
        try Data("ses".utf8).write(to: original)
        XCTAssertEqual(try TemporaryCopies.adopt(original, from: inbox.directory), original)

        let left = try inbox.add(copying: original)
        let adopted = try TemporaryCopies.adopt(left, from: inbox.directory)
        XCTAssertEqual(adopted.lastPathComponent, "Asıl.mp3")
        XCTAssertFalse(FileManager.default.fileExists(atPath: left.path(percentEncoded: false)))
        XCTAssertEqual(try Data(contentsOf: adopted), Data("ses".utf8))
        try FileManager.default.removeItem(at: adopted.deletingLastPathComponent())
    }
}
