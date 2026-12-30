import Foundation
import UniformTypeIdentifiers

enum BookError: LocalizedError, Equatable {
    case locked, protected, empty, scanned, unreadable, damaged, unsupported

    var errorDescription: String? {
        switch self {
        case .locked: "Bu belge parolayla korunuyor. Parolasını kaldırıp yeniden dene."
        case .protected: "Bu kitap kopya korumalı (DRM). Yalnızca satın alındığı uygulamada açılabilir."
        case .empty: "Bu belgede okunacak yazı yok."
        case .scanned: "Bu belgede yalnızca sayfaların resmi var. Belgeyi açtığında sayfalardaki yazı okunur, bilgileri de o zaman görünür."
        case .unreadable: "Sayfaların resminde okunabilen bir yazı bulunamadı."
        case .damaged: "Bu belge açılamadı. Dosya bozuk olabilir."
        case .unsupported: "Bu belge türü desteklenmiyor."
        }
    }

    static func message(for error: Error) -> String { (error as? BookError ?? .damaged).localizedDescription }
}

/// Belgeyi okunacak yazıya çevirir. Türü uzantısından önce içeriğinden anlar; adı yanlış konmuş belge de açılır.
enum BookReader {
    /// Büyük belgelerde saniyeler sürebilir; ana iş parçacığını tutmaz, iptal edilebilir.
    /// Taranmış sayfalardaki yazı yalnızca `onScan` verilirse okunur, çünkü dakikalar sürebilir; verilmezse
    /// daha önce okunmuş olan kullanılır.
    static func read(
        _ url: URL, prefersImages: Bool = false, store: ScanStore = .shared, onScan: PageScanner.Progress? = nil
    ) async throws -> Book {
        let task = Task.detached(priority: .userInitiated) {
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            guard let (data, isPDF) = try pageData(of: url) else { return try Book(draft(of: url)) }
            let scan = PageScan(fingerprint: MediaItem(url: url).fingerprint, prefersImages: prefersImages, store: store, onProgress: onScan)
            return try await Book(isPDF ? PDFFormat.read(data, scan) : ImageFormat.read(data, scan))
        }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    /// Belge sayfa resimlerinden oluşabiliyorsa (PDF ya da resim) içeriği, başka türdeyse `nil`.
    private static func pageData(of url: URL) throws -> (data: Data, isPDF: Bool)? {
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true else { return nil }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !data.isEmpty else { return nil }
        // Bazı PDF'lerin başında fazladan bayt vardır.
        if data.starts(with: "%PDF".utf8) || url.pathExtension.lowercased() == "pdf" { return (data, true) }
        return UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true ? (data, false) : nil
    }

    private static func draft(of url: URL) throws -> BookDraft {
        // Bazı EPUB'lar sıkıştırılmamış bir klasördür.
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return try EPUBFormat.read(FolderPackage(root: url))
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !data.isEmpty else { throw BookError.empty }
        let name = url.pathExtension.lowercased()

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
