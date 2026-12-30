import Foundation

/// Sayfanın fotoğrafı ya da taranmış resmi.
enum ImageFormat {
    static func read(_ data: Data, _ scan: PageScan) async throws -> BookDraft {
        let images = try PageImages(data, isPDF: false)
        let text = try await scan.text(of: { images }, Array(0..<images.count), isOptional: false)
        var draft = BookDraft()
        draft.addPages((0..<images.count).map { text[$0] ?? [] })
        return draft
    }
}
