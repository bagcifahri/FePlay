import Foundation

/// Belge okunurken sayfa resimlerinin yazısını getirir: önce saklananlara bakar, gerekirse ve izin varsa okur.
struct PageScan: Sendable {
    let fingerprint: String
    let prefersImages: Bool
    let store: ScanStore
    /// `nil`: yeni sayfa okunmaz.
    let onProgress: PageScanner.Progress?

    /// `isOptional`: belgenin kendi yazısı da var; resimlerden bir şey çıkmazsa o kullanılır.
    func text(of images: () throws -> PageImages, _ needed: [Int], isOptional: Bool) async throws -> ScanStore.Pages {
        guard let onProgress else {
            let known = store.pages(of: fingerprint)
            // Yarısı okunmuş belge kısa bir kitap gibi görünmesin.
            guard needed.allSatisfy({ known[$0] != nil }) else {
                if isOptional { return [:] }
                throw BookError.scanned
            }
            return known
        }
        let pages = try await PageScanner(images: images(), fingerprint: fingerprint, store: store).scan(needed, onProgress: onProgress)
        if !isOptional, needed.allSatisfy({ pages[$0]?.isEmpty != false }) { throw BookError.unreadable }
        return pages
    }
}
