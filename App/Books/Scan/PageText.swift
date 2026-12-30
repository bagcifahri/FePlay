import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Vision

/// Sayfa resmindeki yazıyı iOS'un kendi tanımasıyla okur. Hiçbir şey telefondan çıkmaz.
enum PageText {
    fileprivate struct Reading {
        var paragraphs: [[Item]] = []
        /// Yazının düz durması için resmin çevrilmesi gereken yön.
        var turn = CGImagePropertyOrientation.up
    }

    fileprivate struct Item {
        var line: PageLayout.Line
        var alternatives: [String]
    }

    /// Şüpheli sözcüğü kalan sayfa bu boylarda yeniden okunur; her okumanın yanlışları genellikle başka yerdedir.
    private static let furtherLooks = [0.72, 1.3]

    /// Satırlar okuma sırasıyla; boş satır paragrafın bittiği yerdir.
    static func lines(in image: CGImage) async throws -> [String] {
        var image = image
        var reading = try await read(image)
        // iOS yan ve ters duran yazıyı da okur ama Türkçe harflerin işaretlerini kaçırır; sayfa düzeltilip yeniden okunur.
        if reading.turn != .up, let upright = turned(image, reading.turn) {
            let turned = try await read(upright)
            if turned.turn == .up, !turned.paragraphs.isEmpty { (reading, image) = (turned, upright) }
        }
        guard !reading.paragraphs.isEmpty else { return [] }

        let isTurkish = ScanSpelling.isTurkish(reading.paragraphs.joined().map(\.line.text).joined(separator: " "))
        if isTurkish, let words = TurkishWords.shared {
            var spelling = ScanSpelling(words: words)
            let boxes = reading.paragraphs.joined().map(\.line.box)
            var lines = reading.paragraphs.joined().map { ScanSpelling.Line(text: $0.line.text, alternatives: $0.alternatives) }
            var texts = spelling.corrected(lines)
            for scale in furtherLooks {
                guard spelling.doubtful(texts) > 0, let copy = scaled(image, by: scale) else { continue }
                let others = try await read(copy).paragraphs.joined().map(\.line)
                for index in lines.indices {
                    guard let other = others.first(where: { isSameLine($0.box, boxes[index]) }) else { continue }
                    lines[index] = spelling.merged(lines[index], with: other.text)
                }
                texts = spelling.corrected(lines)
            }
            var next = texts.makeIterator()
            for paragraph in reading.paragraphs.indices {
                for line in reading.paragraphs[paragraph].indices {
                    if let text = next.next() { reading.paragraphs[paragraph][line].line.text = text }
                }
            }
        }
        return PageLayout.text(reading.paragraphs.map { PageLayout.joiningRows($0.map(\.line)) })
    }

    private static func read(_ image: CGImage) async throws -> Reading {
        var request = RecognizeDocumentsRequest()
        request.textRecognitionOptions.recognitionLanguages = [Locale.Language(identifier: "tr-TR"), Locale.Language(identifier: "en-US")]
        request.textRecognitionOptions.useLanguageCorrection = true
        request.textRecognitionOptions.maximumCandidateCount = 5
        guard let document = try await request.perform(on: image).first?.document else { return Reading() }

        var alternatives: [String: [String]] = [:]
        func key(_ box: CGRect) -> String { "\(box)" }
        /// Yazının aktığı yönlerdeki harf sayısı.
        var turns: [CGImagePropertyOrientation: Int] = [:]
        func line(_ observation: RecognizedTextObservation) -> PageLayout.Line? {
            let candidates = observation.topCandidates(5)
            guard let best = candidates.first, let text = cleaned(best.string) else { return nil }
            let box = observation.boundingBox.cgRect
            alternatives[key(box)] = candidates.dropFirst().map(\.string)
            // Köşeler yazının kendi yönüne göredir: ters duran satırın sol üstü, sayfanın sağ altındadır.
            let x = (observation.topRight.x - observation.topLeft.x) * CGFloat(image.width)
            let y = (observation.topRight.y - observation.topLeft.y) * CGFloat(image.height)
            turns[abs(x) >= abs(y) ? (x >= 0 ? .up : .down) : (y < 0 ? .left : .right), default: 0] += text.count
            return PageLayout.Line(text: text, box: box)
        }
        let paragraphs = document.paragraphs.map { $0.lines.compactMap(line) }.filter { !$0.isEmpty }
        let covered = Set(paragraphs.joined().map { key($0.box) })
        let loose = document.text.lines.filter { !covered.contains(key($0.boundingBox.cgRect)) }.compactMap(line)

        var reading = Reading()
        reading.paragraphs = PageLayout.inserting(loose, into: paragraphs).map { $0.map { Item(line: $0, alternatives: alternatives[key($0.box)] ?? []) } }
        // Çoğunluk gerekir; kenardaki tek bir dikey yazı sayfayı çevirmez.
        let total = turns.values.reduce(0, +)
        reading.turn = turns.first { $0.value * 2 > total }?.key ?? .up
        return reading
    }

    /// Lekelerden okunan tek başına işaretler atılır; "—" yerine okunan "(" düzeltilir.
    static func cleaned(_ text: String) -> String? {
        // Romen dilinin virgüllü harfleri, bizimkilerin çengellisidir.
        let text = text.replacingOccurrences(of: "ș", with: "ş").replacingOccurrences(of: "Ș", with: "Ş")
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        words.removeAll { $0.allSatisfy { "|_~^`¦".contains($0) } }
        if words.count > 1, !text.contains(")"), ["(", "=", "~", "«-", "_"].contains(words[0]) { words[0] = "—" }
        for index in words.indices where words[index].count > 2 && words[index].hasSuffix("|") && !words[index].dropLast(1).last!.isLetter { words[index].removeLast() }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    private static func isSameLine(_ a: CGRect, _ b: CGRect) -> Bool {
        let shared = a.intersection(b)
        return !shared.isNull && PageLayout.isSameRow(a, b) && shared.width > 0.8 * max(a.width, b.width)
    }

    private static func turned(_ image: CGImage, _ turn: CGImagePropertyOrientation) -> CGImage? {
        let turned = CIImage(cgImage: image).oriented(turn)
        return CIContext().createCGImage(turned, from: turned.extent)
    }

    private static func scaled(_ image: CGImage, by scale: Double) -> CGImage? {
        let (width, height) = (Int(Double(image.width) * scale), Int(Double(image.height) * scale))
        guard min(width, height) > 400, let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }
}
