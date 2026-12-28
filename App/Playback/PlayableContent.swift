import AVFoundation

/// iOS'un kendi oynatıcısıyla çalınabilen bir dosyanın içeriği.
struct PlayableContent {
    let duration: Double
    let hasVideo: Bool
    let audioTracks: [AVAssetTrack]
}

extension AVURLAsset {
    /// iOS'un oynatamadığı dosyada hata verir. Görüntüsü veya sesi çözülemeyen dosya da böyledir;
    /// yoksa film sessiz ya da simsiyah oynardı.
    func playableContent() async throws -> PlayableContent {
        let (duration, isPlayable) = try await load(.duration, .isPlayable)
        guard isPlayable, duration.isNumeric else { throw CocoaError(.fileReadUnsupportedScheme) }
        let video = try await loadTracks(withMediaType: .video)
        let audio = try await loadTracks(withMediaType: .audio)
        for tracks in [video, audio] where !tracks.isEmpty {
            guard try await Self.hasDecodable(tracks) else { throw CocoaError(.fileReadUnsupportedScheme) }
        }
        return PlayableContent(duration: OggLength.seconds(of: url) ?? duration.seconds, hasVideo: !video.isEmpty, audioTracks: audio)
    }

    private static func hasDecodable(_ tracks: [AVAssetTrack]) async throws -> Bool {
        for track in tracks {
            if try await track.load(.isDecodable) { return true }
        }
        return false
    }
}

/// Bir dosyanın uzunluğu, oynatmadan.
enum MediaProbe {
    /// Oynatılamayan dosyada `nil`; uzunluğu ancak çalarken anlaşılacak dosyada 0.
    static func duration(of url: URL) async -> Double? {
        if MediaItem.Kind(fileExtension: url.pathExtension) == .book { return try? await BookReader.read(url).duration }
        if let content = try? await AVURLAsset(url: url).playableContent() { return content.duration }
        guard !Task.isCancelled else { return nil }
        return await VLCReader.details(of: url)?.duration
    }
}
