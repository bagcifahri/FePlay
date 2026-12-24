import Foundation
import UniformTypeIdentifiers

/// Oynatılabilecek bir dosya. Dosyanın kendisi uygulamanın dışında da olabilir.
struct MediaItem: Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case audio, video

        init(fileExtension: String) {
            let isAudio = UTType(filenameExtension: fileExtension)?.conforms(to: .audio) == true
            self = isAudio ? .audio : .video
        }

        var name: String { self == .audio ? "Ses" : "Video" }
        var symbol: String { self == .audio ? "waveform" : "film" }
    }

    let url: URL
    var title: String
    let kind: Kind
    let size: Int64
    /// Gelenler'deki ve Kaydedilenler'deki dosyalar zaten listede durduğu için Son Açılanlar'a eklenmez.
    let isListed: Bool

    var id: URL { url }

    /// Aynı dosyayı, farklı bir yerden açılsa bile tanımak için.
    var fingerprint: String { Self.fingerprint(fileName: url.lastPathComponent, size: size) }

    static func fingerprint(fileName: String, size: Int64) -> String { "\(fileName)|\(size)" }

    init(url: URL, title: String? = nil, isListed: Bool = false) {
        self.url = url
        self.isListed = isListed
        self.title = title ?? url.deletingPathExtension().lastPathComponent
        kind = Kind(fileExtension: url.pathExtension)
        size = url.withSecurityScope { url in
            Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }
}

extension URL {
    /// Dosyalar uygulamasından gelen adreslere erişim izni ister, iş bitince bırakır.
    func withSecurityScope<Result>(_ body: (URL) throws -> Result) rethrows -> Result {
        let isScoped = startAccessingSecurityScopedResource()
        defer { if isScoped { stopAccessingSecurityScopedResource() } }
        return try body(self)
    }
}
