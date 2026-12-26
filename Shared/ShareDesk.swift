import Foundation

/// Paylaşırken seçilebilecek klasör ya da çalma listesi.
struct ShareTarget: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let isLocked: Bool
}

struct ShareTargets: Codable, Equatable, Sendable {
    var folders: [ShareTarget] = []
    var playlists: [ShareTarget] = []

    var isEmpty: Bool { folders.isEmpty && playlists.isEmpty }
}

/// Bir paylaşımdaki dosyaların konacağı yer.
struct ShareDestination: Codable, Equatable, Sendable {
    /// Ortak alandaki adları.
    var fileNames: [String] = []
    var folderID: UUID?
    var playlistIDs: [UUID] = []

    var isEmpty: Bool { folderID == nil && playlistIDs.isEmpty }
}

/// Eklenti, uygulamanın kitaplığına ulaşamaz. Uygulama buraya klasör ve listelerin adlarını,
/// eklenti de seçilen yeri bırakır; dosyaları yerine uygulama açılınca `ShareDelivery` koyar.
struct ShareDesk: Sendable {
    struct Request: Sendable {
        let file: URL
        let destination: ShareDestination
    }

    let directory: URL

    private var targetsFile: URL { directory.appending(path: "paylasma-hedefleri.json") }
    private var requestsDirectory: URL { directory.appending(path: "Paylasma-istekleri", directoryHint: .isDirectory) }

    // MARK: Hedefler

    func targets() -> ShareTargets {
        (try? Data(contentsOf: targetsFile)).flatMap { try? JSONDecoder().decode(ShareTargets.self, from: $0) } ?? ShareTargets()
    }

    func write(_ targets: ShareTargets) throws {
        try JSONEncoder().encode(targets).write(to: targetsFile, options: .atomic)
    }

    // MARK: İstekler

    /// Aynı paylaşımın isteği her seçimde yeniden yazılır; seçim kalmadıysa silinir.
    func save(_ destination: ShareDestination, for share: UUID) throws {
        let file = requestsDirectory.appending(path: "\(share.uuidString).json")
        if destination.isEmpty {
            if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) { try FileManager.default.removeItem(at: file) }
            return
        }
        try FileManager.default.createDirectory(at: requestsDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(destination).write(to: file, options: .atomic)
    }

    /// Bekleyen istekler, eskiden yeniye.
    func requests() -> [Request] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: requestsDirectory, includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .map { file in
                (file, (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
            }
            .sorted { $0.1 < $1.1 }
            .compactMap { file, _ in
                guard
                    let data = try? Data(contentsOf: file),
                    let destination = try? JSONDecoder().decode(ShareDestination.self, from: data)
                else { return nil }
                return Request(file: file, destination: destination)
            }
    }

    func remove(_ request: Request) { try? FileManager.default.removeItem(at: request.file) }
}
