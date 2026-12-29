import Foundation
import UniformTypeIdentifiers

/// Oynatılabilecek bir dosya. Dosyanın kendisi uygulamanın dışında da olabilir.
struct MediaItem: Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case audio, video, book

        init(fileExtension: String) {
            if BookTypes.contains(fileExtension: fileExtension) {
                self = .book
                return
            }
            let isAudio = UTType(filenameExtension: fileExtension)?.conforms(to: .audio) == true
            self = isAudio || Self.otherAudio.contains(fileExtension.lowercased()) ? .audio : .video
        }

        /// iOS'un tanımadığı ya da başka bir uygulamanın farklı bildirebildiği ses türleri.
        private static let otherAudio: Set = ["ogg", "oga", "opus", "wma", "mka", "ape", "wv", "tta", "mpc", "dts", "spx"]

        var name: String {
            switch self {
            case .audio: "Ses"
            case .video: "Video"
            case .book: "Kitap"
            }
        }

        var symbol: String {
            switch self {
            case .audio: "waveform"
            case .video: "film"
            case .book: "book.closed"
            }
        }
    }

    let url: URL
    var title: String
    let kind: Kind
    let size: Int64
    /// Kaydedilenler'deki ve paylaşılan dosyalar Son Açılanlar'a eklenmez.
    let isListed: Bool

    var id: URL { url }

    /// Aynı dosyayı, farklı bir yerden açılsa bile tanımak için.
    var fingerprint: String { Self.fingerprint(fileName: url.lastPathComponent, size: size) }

    static func fingerprint(fileName: String, size: Int64) -> String { "\(fileName)|\(size)" }

    /// `size` biliniyorsa verilir; büyük bir liste açılırken her dosya için diske bakılmaz.
    init(url: URL, title: String? = nil, size: Int64? = nil, isListed: Bool = false) {
        self.url = url
        self.isListed = isListed
        self.title = (title ?? url.deletingPathExtension().lastPathComponent).withWholeLetters
        kind = Kind(fileExtension: url.pathExtension)
        self.size = size ?? url.withSecurityScope { url in
            Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }
}

extension String {
    /// Dosya adlarında "ş", "s" ile ayrı bir çengel olarak yazılmış olabilir; VoiceOver'ın sesleri çengeli atlayıp "s" okur.
    /// Burada tek harfe çevrilir.
    var withWholeLetters: String { precomposedStringWithCanonicalMapping }

    /// iOS'un kendi araması "ikinci" yazınca "İkinci"yi bulmuyor. Burada "isik" da "Işık"ı bulur.
    func matches(search: String) -> Bool { Book.folded(self).contains(Book.folded(search)) }
}
