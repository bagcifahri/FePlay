import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Kamerayla çekilen ya da Fotoğraflar'dan seçilen sayfaları tek bir PDF'te toplar.
enum ScannedDocument {
    private static let maxSide = 3600
    /// A4 kâğıdının uzun kenarı, nokta.
    private static let paperSide = 842.0

    /// `pages`: her sayfanın resim dosyası, sırayla. Açılamayan resim atlanır; hiçbiri açılamazsa hata verir.
    static func write(_ pages: [Data], named name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "\(name).pdf")
        guard let context = CGContext(file as CFURL, mediaBox: nil, nil) else { throw CocoaError(.fileWriteUnknown) }
        var count = 0
        for page in pages {
            autoreleasepool {
                guard let image = compressed(page) else { return }
                let scale = paperSide / Double(max(image.width, image.height))
                var box = CGRect(x: 0, y: 0, width: Double(image.width) * scale, height: Double(image.height) * scale)
                context.beginPage(mediaBox: &box)
                context.draw(image, in: box)
                context.endPage()
                count += 1
            }
        }
        context.closePDF()
        guard count > 0 else { throw BookError.damaged }
        return try TemporaryCopies.add(file, moving: true)
    }

    /// "Tarama 30 Aralık 2026 14.05"
    static func name(at date: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "tr_TR")
        formatter.dateFormat = "d MMMM yyyy HH.mm"
        return "Tarama \(formatter.string(from: date))"
    }

    /// PDF'e JPEG olarak girer; yoksa her sayfa onlarca megabayt tutardı.
    private static func compressed(_ data: Data) -> CGImage? {
        guard
            let source = CGImageSourceCreateWithData(data as CFData, nil), let image = source.upright(at: 0, maxSide: maxSide)
        else { return nil }
        let jpeg = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil) else { return image }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(destination), let provider = CGDataProvider(data: jpeg) else { return image }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) ?? image
    }
}
