import Foundation
import UIKit

/// Belgenin sayfalarını sırayla resme çevirip yazısını okur. Okunan sayfalar saklanır; yarıda kalan iş kaldığı yerden sürer.
struct PageScanner: Sendable {
    typealias Progress = @MainActor @Sendable (_ done: Int, _ count: Int) -> Void

    /// Bir sayfa çizilirken diğeri okunur; daha fazlası telefonu ısıtır, hızlandırmaz.
    private static let parallelPages = 2
    /// Uygulama birden kapanırsa en çok bu kadar sayfa yeniden okunur.
    private static let pagesPerSave = 8

    let images: PageImages
    let fingerprint: String
    var store = ScanStore.shared

    /// `needed` sayfalarının yazısı; okunamayan sayfa sonuçta bulunmaz.
    func scan(_ needed: [Int], onProgress: Progress) async throws -> ScanStore.Pages {
        var pages = store.pages(of: fingerprint)
        let missing = needed.filter { pages[$0] == nil }
        guard !missing.isEmpty else { return pages }

        var done = needed.count - missing.count
        var unsaved = 0
        await onProgress(done, needed.count)
        // İptal edilse de okunmuş sayfalar boşa gitmez.
        defer { if unsaved > 0 { store.save(pages, of: fingerprint) } }

        try await withThrowingTaskGroup(of: (Int, [String]?).self) { group in
            var next = missing.makeIterator()
            func addNext() {
                guard let index = next.next() else { return }
                group.addTask { (index, try await read(index)) }
            }
            for _ in 0..<Self.parallelPages { addNext() }
            while let (index, lines) = try await group.next() {
                try Task.checkCancellation()
                if let lines {
                    pages[index] = lines
                    unsaved += 1
                    if unsaved >= Self.pagesPerSave {
                        store.save(pages, of: fingerprint)
                        unsaved = 0
                    }
                }
                done += 1
                await onProgress(done, needed.count)
                addNext()
            }
        }
        return pages
    }

    /// Tek bir sayfanın okunamaması bütün kitabı açılmaz yapmaz; o sayfa bir sonraki açılışta yeniden denenir.
    private func read(_ index: Int) async throws -> [String]? {
        for attempt in 1...2 {
            try Task.checkCancellation()
            // Çizilemeyen sayfa yeniden denense de çizilemez; boş sayılır.
            guard let image = await images.image(at: index) else { return [] }
            do {
                return try await PageText.lines(in: image)
            } catch {
                try Task.checkCancellation()
                NSLog("FePlay: %d. sayfa okunamadı (%d. deneme): %@", index + 1, attempt, String(describing: error))
                // iOS, uygulama arkadayken yazı tanımayı durdurabilir; öne gelince yeniden denenir.
                while await UIApplication.shared.applicationState == .background { try await Task.sleep(for: .seconds(1)) }
            }
        }
        return nil
    }
}
