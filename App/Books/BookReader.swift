import Foundation

enum BookError: LocalizedError, Equatable {
    case locked, protected, empty, scanned, damaged, unsupported

    var errorDescription: String? {
        switch self {
        case .locked: "Bu belge parolayla korunuyor. Parolasını kaldırıp yeniden dene."
        case .protected: "Bu kitap kopya korumalı (DRM). Yalnızca satın alındığı uygulamada açılabilir."
        case .empty: "Bu belgede okunacak yazı yok."
        case .scanned: "Bu PDF'te yazı yok, yalnızca sayfaların resmi var. Taranmış belgeler okunamıyor."
        case .damaged: "Bu belge açılamadı. Dosya bozuk olabilir."
        case .unsupported: "Bu belge türü desteklenmiyor."
        }
    }

    static func message(for error: Error) -> String { (error as? BookError ?? .damaged).localizedDescription }
}

/// Belgeyi okunacak yazıya çevirir. Türü uzantısından önce içeriğinden anlar; adı yanlış konmuş belge de açılır.
enum BookReader {
    /// Büyük belgelerde saniyeler sürebilir; ana iş parçacığını tutmaz, iptal edilebilir.
    static func read(_ url: URL) async throws -> Book {
        let task = Task.detached(priority: .userInitiated) {
            try url.withSecurityScope { try Book(draft(of: $0)) }
        }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    static func draft(of url: URL) throws -> BookDraft {
        // Bazı EPUB'lar sıkıştırılmamış bir klasördür.
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return try EPUBFormat.read(FolderPackage(root: url))
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !data.isEmpty else { throw BookError.empty }
        let name = url.pathExtension.lowercased()

        if data.starts(with: "%PDF".utf8) || name == "pdf" { return try PDFFormat.read(data) }
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) {
            let package = try ZipArchive(data)
            if package.contains("META-INF/container.xml") { return try EPUBFormat.read(package) }
            if package.contains("word/document.xml") { return try WordFormat.read(package) }
            if package.contains("content.xml") { return try OpenDocumentFormat.read(package) }
            throw BookError.unsupported
        }
        if data.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) { return try OldWordFormat.read(data) }
        if data.starts(with: "{\\rtf".utf8) { return try RichTextFormat.read(data) }

        switch name {
        // İçinden zip ya da Word belgesi çıkmadıysa dosya eksiktir.
        case "epub", "docx", "docm", "dotx", "odt", "ott": throw BookError.damaged
        case "html", "htm", "xhtml": return HTMLFormat.read(TextDecoding.markup(data))
        case "fb2": return FictionBookFormat.read(TextDecoding.markup(data))
        case "md", "markdown": return MarkdownFormat.read(TextDecoding.text(data))
        case "doc", "dot":
            // Uzantısı .doc olan bazı dosyalar aslında web sayfasıdır.
            let text = TextDecoding.markup(data)
            return text.prefix(1000).lowercased().contains("<html") ? HTMLFormat.read(text) : PlainTextFormat.read(text)
        default: return PlainTextFormat.read(TextDecoding.text(data))
        }
    }
}
