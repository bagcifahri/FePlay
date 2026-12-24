import Foundation

extension URL {
    /// Dosyalar uygulamasından gelen adreslere erişim izni ister, iş bitince bırakır.
    func withSecurityScope<Result>(_ body: (URL) throws -> Result) rethrows -> Result {
        let isScoped = startAccessingSecurityScopedResource()
        defer { if isScoped { stopAccessingSecurityScopedResource() } }
        return try body(self)
    }

    /// Boyutu aynı iki dosyanın başını, ortasını ve sonunu karşılaştırır.
    /// Dosyalardan biri okunamıyorsa `nil`.
    func hasSameContents(as other: URL, size: Int64) -> Bool? {
        guard let first = sample(size: size), let second = other.sample(size: size) else { return nil }
        return first == second
    }

    private func sample(size: Int64) -> [Data]? {
        let length = 64 * 1024
        return withSecurityScope { url in
            guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? file.close() }
            let offsets = [0, max(0, size / 2), max(0, size - Int64(length))]
            return try? offsets.map { offset in
                try file.seek(toOffset: UInt64(offset))
                return try file.read(upToCount: length) ?? Data()
            }
        }
    }
}
