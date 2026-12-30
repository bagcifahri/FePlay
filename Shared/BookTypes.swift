import Foundation
import UniformTypeIdentifiers

/// Sesli okunabilen belge türleri. Paylaşım eklentisi de uygulama da buna bakar.
enum BookTypes {
    /// Paylaşılabilen ve Dosyalar'dan seçilebilen türler.
    static let all: [UTType] = [
        .pdf, .epub, .plainText, .rtf, .html,
        UTType("org.openxmlformats.wordprocessingml.document"), UTType("com.microsoft.word.doc"),
        UTType("org.oasis-open.opendocument.text"), UTType("app.feplay.fictionbook"), UTType("net.daringfireball.markdown"),
        // Kâğıdın fotoğrafı; yazısı resimden okunur.
        .image,
    ].compactMap { $0 }

    private static let extensions: Set = [
        "pdf", "epub", "txt", "text", "md", "markdown", "rtf", "html", "htm", "xhtml", "docx", "docm", "dotx", "doc", "dot",
        "odt", "ott", "fb2", "log", "nfo",
    ]

    /// Listede olmayan ama iOS'un yazı saydığı türler (kaynak kodu gibi) de okunur.
    static func contains(fileExtension: String) -> Bool {
        let name = fileExtension.lowercased()
        if extensions.contains(name) { return true }
        guard let type = UTType(filenameExtension: name) else { return false }
        if type.conforms(to: .image) { return true }
        return type.conforms(to: .text) && !type.conforms(to: .audiovisualContent) && !type.conforms(to: .playlist)
    }

    static func contains(_ type: UTType) -> Bool { all.contains { type.conforms(to: $0) } }
}
