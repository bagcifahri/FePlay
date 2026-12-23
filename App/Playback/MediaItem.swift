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
    let title: String
    let kind: Kind
    let size: Int64
    /// Gelenler'deki dosyalar zaten listede durduğu için Son Açılanlar'a eklenmez.
    let isInInbox: Bool

    var id: URL { url }

    /// Aynı dosyayı, farklı bir yerden açılsa bile tanımak için.
    var fingerprint: String { "\(url.lastPathComponent)|\(size)" }

    init(url: URL, isInInbox: Bool = false) {
        self.url = url
        self.isInInbox = isInInbox
        title = url.deletingPathExtension().lastPathComponent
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
