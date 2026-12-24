import Foundation

/// Ogg dosyalarının (WhatsApp ses kayıtları gibi) kesin uzunluğu. Dosyada yazmadığı için oynatıcılar onu
/// boyuttan tahmin edip yanılabiliyor; oysa son sayfa, o ana dek kaç ses örneği geçtiğini söyler.
enum OggLength {
    /// Tek bir Opus veya Vorbis sesi içermeyen dosyada `nil`.
    static func seconds(of url: URL) -> Double? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        let page = Data("OggS".utf8)
        guard let start = try? file.read(upToCount: 4096), start.starts(with: page) else { return nil }

        let rate: Double, skipped: Double
        if let head = start.range(of: Data("OpusHead".utf8)), let value = number(in: start, at: head.lowerBound + 10, bytes: 2) {
            (rate, skipped) = (48000, Double(value))
        } else if let head = start.range(of: Data("\u{1}vorbis".utf8)), let value = number(in: start, at: head.lowerBound + 12, bytes: 4) {
            (rate, skipped) = (Double(value), 0)
        } else {
            return nil
        }
        // Yanında görüntü gibi ikinci bir akış varsa son sayfa sesin olmayabilir.
        guard rate > 0, start.range(of: Data("theora".utf8)) == nil, start.range(of: Data("Skeleton".utf8)) == nil else { return nil }

        // Bir sayfa en çok 65307 bayttır; sonda en az bir sayfa başı bulunur.
        guard
            let size = try? file.seekToEnd(), (try? file.seek(toOffset: size > 65536 ? size - 65536 : 0)) != nil,
            let end = try? file.readToEnd(), let last = end.range(of: page, options: .backwards),
            let samples = number(in: end, at: last.lowerBound + 6, bytes: 8), samples < UInt64(Int64.max)
        else { return nil }
        let seconds = (Double(samples) - skipped) / rate
        return seconds > 0 ? seconds : nil
    }

    private static func number(in data: Data, at offset: Int, bytes: Int) -> UInt64? {
        guard offset + bytes <= data.endIndex else { return nil }
        return data[offset..<(offset + bytes)].reversed().reduce(0) { $0 << 8 | UInt64($1) }
    }
}
