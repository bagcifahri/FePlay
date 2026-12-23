import XCTest
@testable import FePlay

final class InboxTests: XCTestCase {
    private var root: URL!
    private var inbox: Inbox!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        inbox = try Inbox(directory: root.appending(path: "Gelenler"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func makeSource(_ name: String = "kaynak.m4a", contents: String = "ses") throws -> URL {
        let url = root.appending(path: name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    func testAddKeepsOriginalAndCopiesContents() throws {
        let source = try makeSource()
        let added = try inbox.add(copying: source)

        XCTAssertEqual(added.lastPathComponent, "kaynak.m4a")
        XCTAssertEqual(try Data(contentsOf: added), Data("ses".utf8))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path(percentEncoded: false)))
    }

    func testSameNameNeverOverwrites() throws {
        let source = try makeSource("Şarkı.mp3")
        let names = try (0..<3).map { _ in try inbox.add(copying: source).lastPathComponent }

        XCTAssertEqual(names, ["Şarkı.mp3", "Şarkı 2.mp3", "Şarkı 3.mp3"])
        XCTAssertEqual(try inbox.items().count, 3)
    }

    func testFileNames() {
        let source = URL(filePath: "/tmp/IMG_1.MOV")
        XCTAssertEqual(Inbox.fileName(for: source, suggestedName: nil), "IMG_1.MOV")
        XCTAssertEqual(Inbox.fileName(for: source, suggestedName: "  "), "IMG_1.MOV")
        XCTAssertEqual(Inbox.fileName(for: source, suggestedName: "Tatil"), "Tatil.MOV")
        XCTAssertEqual(Inbox.fileName(for: source, suggestedName: "Tatil.mov"), "Tatil.mov")
        XCTAssertEqual(Inbox.fileName(for: source, suggestedName: "Bölüm 1.5"), "Bölüm 1.5.MOV")
        XCTAssertEqual(Inbox.fileName(for: source, suggestedName: "../a/b"), "-a-b.MOV")
    }

    func testPartialCopiesAreHiddenAndRecentOnesAreKept() throws {
        let partial = inbox.directory.appending(path: "x.yarim")
        try Data().write(to: partial)

        XCTAssertTrue(try inbox.items().isEmpty)
        inbox.removeAbandonedCopies()
        XCTAssertTrue(FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)))
        inbox.removeAbandonedCopies(olderThan: -1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: partial.path(percentEncoded: false)))
    }

    func testFailedCopyLeavesNothingBehind() throws {
        XCTAssertThrowsError(try inbox.add(copying: root.appending(path: "yok.mp3")))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: inbox.directory.path(percentEncoded: false)).isEmpty)
    }

    func testRemove() throws {
        try inbox.add(copying: makeSource())
        try inbox.remove(XCTUnwrap(inbox.items().first))
        XCTAssertTrue(try inbox.items().isEmpty)
    }
}
