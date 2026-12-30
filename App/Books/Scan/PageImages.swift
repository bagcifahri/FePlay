import CoreGraphics
import Foundation
import ImageIO

/// Yazısı okunacak sayfaların resimleri: bir PDF'in sayfaları ya da resim dosyasının kendisi.
/// CoreGraphics'in belgesi aynı anda iki yerden kullanılamaz; sayfalar sırayla çizilir.
actor PageImages {
    private enum Source {
        case pdf(CGPDFDocument)
        case images(CGImageSource)
    }

    /// Kâğıttaki en küçük yazının da seçilebildiği çözünürlük.
    private static let dotsPerInch = 300.0
    private static let sides = 2000.0...4200.0

    nonisolated let count: Int
    private let source: Source

    init(_ data: Data, isPDF: Bool) throws {
        if isPDF {
            guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider) else { throw BookError.damaged }
            if !document.isUnlocked, !document.unlockWithPassword("") { throw BookError.locked }
            source = .pdf(document)
            count = document.numberOfPages
        } else {
            guard let images = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(images) > 0 else { throw BookError.damaged }
            source = .images(images)
            // Telefonun fotoğraflarında asıl resmin yanında küçük kopyalar da olur; yalnızca TIFF çok sayfalıdır.
            let isTIFF = CGImageSourceGetType(images) as String? == "public.tiff"
            count = isTIFF ? CGImageSourceGetCount(images) : 1
        }
    }

    /// Sayfanın dik duran resmi; çizilemiyorsa `nil`.
    func image(at index: Int) -> CGImage? {
        switch source {
        case let .pdf(document): document.page(at: index + 1).flatMap(Self.draw)
        case let .images(images): images.upright(at: index, maxSide: Int(Self.sides.upperBound))
        }
    }

    private static func draw(_ page: CGPDFPage) -> CGImage? {
        let box = page.getBoxRect(.cropBox)
        guard box.width > 1, box.height > 1 else { return nil }
        let isTurned = page.rotationAngle % 180 != 0
        let size = isTurned ? CGSize(width: box.height, height: box.width) : box.size
        let side = max(size.width, size.height)
        let scale = min(sides.upperBound, max(sides.lowerBound, side * dotsPerInch / 72)) / side
        guard let context = CGContext(
            data: nil, width: Int((size.width * scale).rounded(.up)), height: Int((size.height * scale).rounded(.up)),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.interpolationQuality = .high
        context.scaleBy(x: scale, y: scale)
        // Bu dönüşüm sayfayı büyütmez, yalnızca döndürüp yerine oturtur; büyütme yukarıda yapıldı.
        context.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        return context.makeImage()
    }
}

extension CGImageSource {
    /// Fotoğraf makinesinin yan kaydettiği resmi de dik verir.
    func upright(at index: Int, maxSide: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(self, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ] as CFDictionary)
    }
}
