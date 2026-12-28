import Compression
import Foundation

/// Belgenin içindeki dosyalar: EPUB, DOCX ve ODT birer zip arşividir.
protocol BookPackage {
    func contains(_ path: String) -> Bool
    /// Dosya yoksa ya da okunamıyorsa `nil`.
    func data(_ path: String) -> Data?
}

struct FolderPackage: BookPackage {
    let root: URL

    func contains(_ path: String) -> Bool { FileManager.default.fileExists(atPath: url(path).path(percentEncoded: false)) }
    func data(_ path: String) -> Data? { LibraryFiles.isPlainPath(path) ? try? Data(contentsOf: url(path)) : nil }
    private func url(_ path: String) -> URL { root.appending(path: path) }
}

struct ZipArchive: BookPackage {
    private struct Entry {
        let method: Int
        let compressedSize: Int
        let size: Int
        let offset: Int
        let isEncrypted: Bool
    }

    /// Küçük bir dosyadan gigabaytlar çıkaran bozuk arşivler belleği doldurmasın.
    private static let sizeLimit = 300 * 1024 * 1024

    private let data: Data
    private var entries: [String: Entry] = [:]

    init(_ data: Data) throws {
        self.data = data
        guard let end = Self.directoryEnd(in: data) else { throw BookError.damaged }
        var position = data.number32(at: end + 16)
        for _ in 0..<data.number16(at: end + 10) {
            guard position + 46 <= data.count, data.number32(at: position) == 0x0201_4B50 else { throw BookError.damaged }
            let nameLength = data.number16(at: position + 28)
            guard position + 46 + nameLength <= data.count else { throw BookError.damaged }
            let start = data.startIndex + position + 46
            let name = String(decoding: data[start..<(start + nameLength)], as: UTF8.self)
            entries[name.replacingOccurrences(of: "\\", with: "/")] = Entry(
                method: data.number16(at: position + 10), compressedSize: data.number32(at: position + 20),
                size: data.number32(at: position + 24), offset: data.number32(at: position + 42),
                isEncrypted: data.number16(at: position + 8) & 1 != 0
            )
            position += 46 + nameLength + data.number16(at: position + 30) + data.number16(at: position + 32)
        }
    }

    /// Dizinin sonu, arşivin en sonundaki kısa kayıttadır; arkasında yalnızca bir açıklama olabilir.
    private static func directoryEnd(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        for position in stride(from: data.count - 22, through: max(0, data.count - 22 - 65535), by: -1)
        where data.number32(at: position) == 0x0605_4B50 {
            return position
        }
        return nil
    }

    func contains(_ path: String) -> Bool { entry(path) != nil }

    /// Bazı kitaplarda adların büyük küçük harfleri tutmaz.
    private func entry(_ path: String) -> Entry? {
        entries[path] ?? entries.first { $0.key.caseInsensitiveCompare(path) == .orderedSame }?.value
    }

    func data(_ path: String) -> Data? {
        guard
            let entry = entry(path), !entry.isEncrypted, entry.size <= Self.sizeLimit,
            entry.offset + 30 <= data.count, data.number32(at: entry.offset) == 0x0403_4B50
        else { return nil }
        let start = entry.offset + 30 + data.number16(at: entry.offset + 26) + data.number16(at: entry.offset + 28)
        guard start + entry.compressedSize <= data.count else { return nil }
        let content = data[(data.startIndex + start)..<(data.startIndex + start + entry.compressedSize)]
        switch entry.method {
        case 0: return Data(content)
        case 8: return Self.inflate(content, size: entry.size)
        default: return nil
        }
    }

    private static func inflate(_ content: Data, size: Int) -> Data? {
        guard size > 0 else { return Data() }
        guard !content.isEmpty else { return nil }
        var result = Data(count: size)
        let written = result.withUnsafeMutableBytes { output in
            content.withUnsafeBytes { input in
                compression_decode_buffer(
                    output.bindMemory(to: UInt8.self).baseAddress!, size,
                    input.bindMemory(to: UInt8.self).baseAddress!, content.count, nil, COMPRESSION_ZLIB
                )
            }
        }
        return written == size ? result : nil
    }
}

extension Data {
    /// Küçük sonlu sayılar; dosyanın dışına taşan yerde 0.
    func number16(at position: Int) -> Int {
        guard position >= 0, position + 2 <= count else { return 0 }
        return Int(self[startIndex + position]) | Int(self[startIndex + position + 1]) << 8
    }

    func number32(at position: Int) -> Int { number16(at: position) | number16(at: position + 2) << 16 }
}
