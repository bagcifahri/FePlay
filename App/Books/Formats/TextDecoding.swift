import Foundation

/// Yazı dosyasının hangi kodlamayla kaydedildiğini bulur. Eski Türkçe belgeler çoğunlukla UTF-8 değildir.
enum TextDecoding {
    private static func encoding(_ encoding: CFStringEncodings) -> String.Encoding {
        String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue)))
    }

    static let windowsTurkish = encoding(.windowsLatin5)
    static let dosTurkish = encoding(.dosTurkish)

    static func text(_ data: Data) -> String { decode(data, declared: nil) }

    /// HTML ve XML kodlamasını başında yazabilir.
    static func markup(_ data: Data) -> String {
        let head = String(decoding: data.prefix(2048), as: UTF8.self)
        let match = head.firstMatch(of: #/(?i)(?:charset|encoding)\s*=\s*["']?\s*([a-z0-9_\-]+)/#)
        let declared = match.flatMap { match -> String.Encoding? in
            let found = CFStringConvertIANACharSetNameToEncoding(String(match.1) as CFString)
            guard found != kCFStringEncodingInvalidId else { return nil }
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(found))
        }
        return decode(data, declared: declared)
    }

    private static func decode(_ data: Data, declared: String.Encoding?) -> String {
        let marks: [([UInt8], String.Encoding)] = [
            ([0xEF, 0xBB, 0xBF], .utf8), ([0xFF, 0xFE, 0, 0], .utf32), ([0xFF, 0xFE], .utf16), ([0xFE, 0xFF], .utf16),
        ]
        for (mark, encoding) in marks where data.starts(with: mark) {
            if let text = String(data: data, encoding: encoding) { return text }
        }
        if let wide = wideEncoding(of: data), let text = String(data: data, encoding: wide) { return text }
        // Türkçe harfli başka bir kodlama rastlantıyla geçerli UTF-8 olmaz; bu yüzden bildirilenden önce denenir.
        if let text = String(data: data, encoding: .utf8) { return text }
        // Kesilmiş ya da birkaç baytı bozuk UTF-8; başka kodlama sanılsa bütün Türkçe harfler bozulurdu.
        let repaired = String(decoding: data, as: UTF8.self)
        var letters = (broken: 0, sound: 0)
        for scalar in repaired.unicodeScalars where !scalar.isASCII {
            if scalar == "\u{FFFD}" { letters.broken += 1 } else { letters.sound += 1 }
        }
        if letters.broken * 10 < letters.sound { return repaired }
        if let declared, declared != .utf8, let text = String(data: data, encoding: declared) { return text }
        if looksLikeDOS(data), let text = String(data: data, encoding: dosTurkish) { return text }
        return String(data: data, encoding: windowsTurkish)
            ?? String(data: data, encoding: .windowsCP1252)
            ?? repaired
    }

    /// İşareti olmayan UTF-16: harflerin bir baytı hep sıfırdır.
    private static func wideEncoding(of data: Data) -> String.Encoding? {
        let sample = Array(data.prefix(4096))
        guard sample.count >= 4 else { return nil }
        var zeros = (even: 0, odd: 0)
        for (index, byte) in sample.enumerated() where byte == 0 {
            if index.isMultiple(of: 2) { zeros.even += 1 } else { zeros.odd += 1 }
        }
        let limit = sample.count / 6
        if zeros.odd > limit, zeros.even < limit / 4 { return .utf16LittleEndian }
        if zeros.even > limit, zeros.odd < limit / 4 { return .utf16BigEndian }
        return nil
    }

    /// Türkçe harfler DOS'ta ve Windows'ta farklı baytlardır; hangileri çoksa odur.
    private static func looksLikeDOS(_ data: Data) -> Bool {
        let dos: Set<UInt8> = [0x81, 0x87, 0x8D, 0x94, 0x98, 0x9A, 0x9E, 0x9F, 0xA6, 0xA7]
        let windows: Set<UInt8> = [0xC7, 0xD0, 0xD6, 0xDC, 0xDD, 0xDE, 0xE7, 0xF0, 0xF6, 0xFC, 0xFD, 0xFE]
        var counts = (dos: 0, windows: 0)
        for byte in data.prefix(200_000) where byte >= 0x80 {
            if dos.contains(byte) { counts.dos += 1 } else if windows.contains(byte) { counts.windows += 1 }
        }
        return counts.dos > counts.windows * 2
    }
}
