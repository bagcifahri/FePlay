import Foundation

/// Satır satır gelen yazıyı paragraflara çevirir. PDF'te ve bazı TXT'lerde her satırın sonunda satır başı vardır;
/// olduğu gibi okunsa cümleler satır ortalarında bölünürdü.
struct LineReflow {
    enum Line: Equatable {
        case text(String)
        case blank
        case page
    }

    /// Satırların çoğunun uzunluğu; bundan epey kısa satır paragrafın sonudur.
    private let width: Int
    private let isWrapped: Bool

    /// `isWrapped` verilmezse yazıdan anlaşılır: bölünmüş satırların devamı sık sık küçük harfle başlar.
    init(_ lines: [Line], isWrapped: Bool? = nil) {
        var lengths: [Int] = []
        var pairs = 0
        var continued = 0
        var previousIsText = false
        for line in lines {
            guard case let .text(text) = line else {
                if line == .blank { previousIsText = false }
                continue
            }
            lengths.append(text.count)
            if previousIsText {
                pairs += 1
                if text.first(where: { !$0.isWhitespace })?.isLowercase == true { continued += 1 }
            }
            previousIsText = true
        }
        lengths.sort()
        width = lengths.isEmpty ? 0 : lengths[lengths.count * 9 / 10]
        self.isWrapped = isWrapped ?? (pairs > 0 && continued * 4 >= pairs)
    }

    func add(_ lines: [Line], to draft: inout BookDraft) {
        var previous: String?
        for line in lines {
            switch line {
            case .blank:
                draft.endParagraph()
                previous = nil
            case .page:
                draft.breakPage()
            case let .text(text):
                let text = text.trimmingCharacters(in: .whitespaces)
                if let previous {
                    if !isWrapped || startsParagraph(text, after: previous) {
                        draft.endParagraph()
                    } else if Self.isSplitWord(previous, text) {
                        draft.removeHyphen()
                    } else {
                        draft.add(" ")
                    }
                }
                draft.add(text)
                previous = text
            }
        }
        draft.endParagraph()
    }

    private func startsParagraph(_ line: String, after previous: String) -> Bool {
        guard let first = line.first, let last = previous.last else { return true }
        if "–—•▪●*".contains(first) || line.hasPrefix("- ") { return true }
        if first.isLowercase { return false }
        // Kısa kalmış satırdan sonra büyük harf: paragraf bitmiş ya da satır bir başlık.
        if ".!?…:\"”»".contains(last) { return previous.count * 10 < width * 8 }
        return previous.count * 2 < width
    }

    private static func isSplitWord(_ previous: String, _ next: String) -> Bool {
        guard previous.last == "-" || previous.last == "\u{2010}" || previous.last == "\u{AD}" else { return false }
        return previous.dropLast().last?.isLetter == true && next.first?.isLowercase == true
    }
}
