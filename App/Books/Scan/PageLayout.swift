import CoreGraphics

/// Sayfadaki satırların yerinden paragrafları çıkarır.
enum PageLayout {
    struct Line: Equatable {
        var text: String
        /// Sayfanın sol altından, 0 ile 1 arasında.
        var box: CGRect
    }

    /// iOS'un bulduğu paragrafların satırları; araya boş satır, paragrafın gerçekten bittiği yere konur.
    static func text(_ paragraphs: [[Line]]) -> [String] {
        var result: [String] = []
        var previous: [Line] = []
        for paragraph in paragraphs where !paragraph.isEmpty {
            if let last = previous.last, !continues(previous, last, paragraph[0]) { result.append("") }
            for index in paragraph.indices {
                if index > 0, isIndented(paragraph, at: index) { result.append("") }
                result.append(paragraph[index].text)
            }
            previous = paragraph
        }
        return result
    }

    /// iOS bazen tek paragrafı ortasından ikiye ayırır.
    private static func continues(_ previous: [Line], _ last: Line, _ next: Line) -> Bool {
        guard let end = last.text.last, let first = next.text.first else { return false }
        if first.isLowercase || ",;-\u{2010}".contains(end) { return true }
        guard !".!?…:\"”»’'".contains(end), !"-–—•".contains(first), previous.count > 1 else { return false }
        // Cümle bitmeden sayfanın sağ kenarına dayanan satır sürüyordur.
        let right = previous.map(\.box.maxX).max() ?? 1
        return last.box.maxX > right - 0.03
    }

    /// Yeni paragrafın içeriden başlayan ilk satırı. Sayfa eğik olabilir; yalnızca komşu satırlara bakılır.
    private static func isIndented(_ lines: [Line], at index: Int) -> Bool {
        guard let end = lines[index - 1].text.last, ".!?…:\"”»".contains(end) else { return false }
        let left = lines[index].box.minX
        guard left - lines[index - 1].box.minX > 0.015 else { return false }
        return index + 1 == lines.count || left - lines[index + 1].box.minX > 0.015
    }

    /// Aynı hizada iki parça okunmuş satırları birleştirir.
    static func joiningRows(_ lines: [Line]) -> [Line] {
        var result: [Line] = []
        for line in lines {
            if let last = result.last, isSameRow(last.box, line.box), line.box.minX >= last.box.maxX - 0.01 {
                result[result.count - 1].text += " " + line.text
                result[result.count - 1].box = last.box.union(line.box)
            } else {
                result.append(line)
            }
        }
        return result
    }

    static func isSameRow(_ a: CGRect, _ b: CGRect) -> Bool {
        min(a.maxY, b.maxY) - max(a.minY, b.minY) > 0.6 * min(a.height, b.height)
    }

    /// Hiçbir paragrafa girmemiş satırları (çizelge gibi) yerlerine koyar.
    static func inserting(_ loose: [Line], into paragraphs: [[Line]]) -> [[Line]] {
        var result = paragraphs
        for line in loose {
            let place = result.lastIndex { paragraph in
                guard let last = paragraph.last else { return false }
                return last.box.midY >= line.box.midY && last.box.minX < line.box.maxX && line.box.minX < last.box.maxX
            }
            result.insert([line], at: place.map { $0 + 1 } ?? 0)
        }
        return result
    }
}
