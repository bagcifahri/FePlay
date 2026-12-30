import Foundation
import UniformTypeIdentifiers

/// Voice Dream'in iCloud'daki kitaplığını okur. Oradaki hiçbir şeyi değiştirmez.
///
/// Her kitap kendi klasöründedir: özgün dosya ile `Metadata.vdrmetadata` klasörü. Onun içinde kaldığı yer ve yer işaretleri
/// (`UserMetadata`), dosyanın bilgileri (`StaticMetadata`) ve kitabın düz yazısı (`AbsoluteText.txt`) durur.
/// Yerler, düz yazının başından sayılan harflerdir (UTF-16).
enum VoiceDreamLibrary {
    struct Mark: Equatable, Sendable {
        /// Düz yazıdaki yeri.
        let place: Int
        let name: String?
        let note: String
        let isHighlight: Bool
    }

    struct Record: Sendable {
        var title: String?
        var fileName: String?
        /// Kaldığı yer.
        var place = 0
        var openedAt: Date?
        var marks: [Mark] = []
        var text = ""
    }

    /// Geçici bir kopyası alınmış, eklenmeye hazır kitap.
    struct Prepared: Sendable {
        let file: URL
        let title: String
        var duration: Double?
        var position: Double?
        var openedAt: Date?
        var bookmarks: [Bookmark] = []
    }

    static let metadataExtension = "vdrmetadata"
    private static let temporary = FileManager.default.temporaryDirectory.appending(path: "VoiceDream", directoryHint: .isDirectory)

    static func removeLeftovers() { try? FileManager.default.removeItem(at: temporary) }

    // MARK: Klasörler

    /// Kitap klasörleri. Voice Dream'in klasörü de, içindeki Library de, tek bir kitabınki de seçilmiş olabilir.
    static func folders(in root: URL, depth: Int = 3) async throws -> [URL] {
        let contents = try await contents(of: root)
        if contents.contains(where: { $0.pathExtension == metadataExtension }) { return [root] }
        guard depth > 0 else { return [] }
        var found: [URL] = []
        for folder in contents where !folder.lastPathComponent.hasPrefix(".") {
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            // Okunamayan bir klasör, ötekilerin aktarılmasını engellemesin.
            found += (try? await folders(in: folder, depth: depth - 1)) ?? []
        }
        return found
    }

    private static func contents(of folder: URL) async throws -> [URL] {
        try await coordinated(folder) {
            try FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.isDirectoryKey])
        }.map { url in
            // Telefona inmemiş dosya ".ad.icloud" diye görünebilir.
            let name = url.lastPathComponent
            guard name.hasPrefix("."), name.hasSuffix(".icloud") else { return url }
            return folder.appending(path: String(name.dropFirst().dropLast(7)))
        }
    }

    // MARK: Kitap

    /// Dosyayı kopyalar, kaldığı yeri ve işaretleri FePlay'in ölçüsüne çevirir.
    static func prepare(_ folder: URL) async throws -> Prepared {
        let contents = try await contents(of: folder)
        guard let metadata = contents.first(where: { $0.pathExtension == metadataExtension }) else { throw CocoaError(.fileNoSuchFile) }
        let record = try await read(metadata)
        let files = contents.filter { $0.pathExtension != metadataExtension && !$0.lastPathComponent.hasPrefix(".") }
        let file = files.first { $0.lastPathComponent.withWholeLetters == record.fileName?.withWholeLetters } ?? files.first
        let title = [record.title, file?.deletingPathExtension().lastPathComponent]
            .compactMap { $0.flatMap(LibraryStore.cleaned)?.withWholeLetters }.first ?? "Adsız kitap"

        let place = temporary.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        do {
            if let file {
                let copy = place.appending(path: file.lastPathComponent)
                try await coordinated(file) { try FileManager.default.copyItem(at: $0, to: copy) }
                if let prepared = try await prepared(copy, title: title, record) { return prepared }
            }
            // Dosya yoksa ya da FePlay onu okuyamıyorsa kitabın düz yazısı alınır.
            guard !record.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw BookError.unsupported }
            let name = title.replacingOccurrences(of: "/", with: "-")
            let copy = place.appending(path: "\(name).txt")
            try Data(record.text.utf8).write(to: copy)
            return aligned(copy, title: title, record, try await BookReader.read(copy))
        } catch {
            try? FileManager.default.removeItem(at: place)
            throw error
        }
    }

    /// Dosya olduğu gibi eklenebiliyorsa. Kopya korumalı kitabın nedeni kullanıcıya söylenir.
    private static func prepared(_ file: URL, title: String, _ record: Record) async throws -> Prepared? {
        let isSound = UTType(filenameExtension: file.pathExtension)?.conforms(to: .audiovisualContent) == true
        if isSound || MediaItem.Kind(fileExtension: file.pathExtension) == .audio { return Prepared(file: file, title: title) }
        guard MediaItem.Kind(fileExtension: file.pathExtension) == .book else { return nil }
        do {
            return aligned(file, title: title, record, try await BookReader.read(file))
        } catch BookError.protected {
            throw BookError.protected
        } catch BookError.scanned where record.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Voice Dream'in de okumadığı taranmış belge; yazısı FePlay'de açılınca okunur.
            return Prepared(file: file, title: title, openedAt: record.openedAt)
        } catch {
            try Task.checkCancellation()
            return nil
        }
    }

    private static func aligned(_ file: URL, title: String, _ record: Record, _ book: Book) -> Prepared {
        var prepared = Prepared(file: file, title: title, duration: book.duration, openedAt: record.openedAt)
        guard record.place > 0 || !record.marks.isEmpty, !record.text.isEmpty else { return prepared }
        let alignment = TextAlignment(record.text, to: book)
        if record.place > 0 { prepared.position = book.time(at: alignment.offset(matching: record.place)) }
        var counts = (bookmarks: 0, highlights: 0)
        prepared.bookmarks = record.marks.sorted { $0.place < $1.place }.map { mark in
            if mark.isHighlight { counts.highlights += 1 } else { counts.bookmarks += 1 }
            let name = mark.isHighlight ? "Vurgu \(counts.highlights)" : "Yer işareti \(counts.bookmarks)"
            return Bookmark(time: book.time(at: alignment.offset(matching: mark.place)), name: mark.name ?? name, note: mark.note)
        }
        return prepared
    }

    // MARK: Kayıtlar

    static func read(_ metadata: URL) async throws -> Record {
        // iCloud, klasörü tek parça olarak da dosya dosya da indirebilir.
        try await coordinated(metadata) { _ in }
        func data(_ name: String) async throws -> Data {
            try await coordinated(metadata.appending(path: name)) { try Data(contentsOf: $0) }
        }
        var record = Record()
        guard let user = KeyedArchive(try await data("UserMetadata"))?.root else { throw BookError.damaged }
        record.title = user["title"]?.text
        record.place = max(0, user["cursor"].flatMap(place) ?? 0)
        record.openedAt = user["lastOpenDate"]?.date
        record.marks = marks(user["bookmarks"], isHighlight: false) + marks(user["annotations"], isHighlight: true)
        if let file = try? await data("StaticMetadata") { record.fileName = KeyedArchive(file)?.root["contentFileName"]?.text }
        do {
            record.text = String(decoding: try await data("AbsoluteText.txt"), as: UTF8.self)
        } catch CocoaError.fileReadNoSuchFile {
            // Ses dosyalarında yazı yoktur.
        }
        return record
    }

    private static func place(_ object: KeyedArchive.Node) -> Int? { object["startLocation"]?["absoluteLocation"]?.number }

    private static func marks(_ list: KeyedArchive.Node?, isHighlight: Bool) -> [Mark] {
        (list?.items ?? []).compactMap { object in
            guard let place = place(object), place >= 0 else { return nil }
            func text(_ keys: [String]) -> String? {
                keys.lazy.compactMap { object[$0]?.text?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
            }
            return Mark(
                place: place, name: text(["title", "name"]), note: text(["note", "comment", "text"]) ?? "", isHighlight: isHighlight
            )
        }
    }

    /// Dosya iCloud'daysa telefona inmesini bekler. Aktarım durdurulursa beklemeyi bırakır.
    private static func coordinated<Value: Sendable>(_ url: URL, _ body: @Sendable (URL) throws -> Value) async throws -> Value {
        // `cancel` başka bir iş parçacığından çağrılabilir.
        nonisolated(unsafe) let coordinator = NSFileCoordinator()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            var failure: NSError?
            var result: Result<Value, Error>?
            coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &failure) { url in
                result = Result { try body(url) }
            }
            if let failure { throw failure }
            guard let result else { throw CocoaError(.fileReadUnknown) }
            return try result.get()
        } onCancel: {
            coordinator.cancel()
        }
    }
}
