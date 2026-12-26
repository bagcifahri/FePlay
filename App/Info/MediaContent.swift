import AVFoundation

/// Dosyanın içindeki ses ve görüntünün özellikleri.
struct MediaContent: Equatable, Sendable {
    struct Video: Equatable, Sendable {
        var codec: String?
        var width = 0
        var height = 0
        var frameRate = 0.0
    }

    struct Audio: Equatable, Sendable {
        var codec: String?
        var sampleRate = 0.0
        var channels = 0
    }

    var duration = 0.0
    var video: Video?
    var audio: Audio?
    var artist: String?
    var album: String?

    /// Önce iOS'un kendisiyle, olmuyorsa VLC ile okur. İkisinin de açamadığı dosyada `nil`.
    static func read(_ url: URL) async -> MediaContent? {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: url)
        if let playable = try? await asset.playableContent() { return await read(asset, playable) }
        guard !Task.isCancelled else { return nil }
        return await VLCReader.content(of: url)
    }

    private static func read(_ asset: AVURLAsset, _ playable: PlayableContent) async -> MediaContent {
        var content = MediaContent(duration: playable.duration)
        if playable.hasVideo { content.video = await video(of: asset) }
        if let track = playable.audioTracks.first { content.audio = await audio(of: track) }
        if let metadata = try? await asset.load(.commonMetadata) {
            content.artist = await text(.commonIdentifierArtist, in: metadata)
            content.album = await text(.commonIdentifierAlbumName, in: metadata)
        }
        return content
    }

    private static func video(of asset: AVURLAsset) async -> Video {
        var video = Video()
        guard let track = try? await asset.loadTracks(withMediaType: .video).first else { return video }
        if let format = (try? await track.load(.formatDescriptions))?.first {
            video.codec = codecName(CMFormatDescriptionGetMediaSubType(format))
        }
        if let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) {
            // Dik çekilen video, yan duran bir görüntü ve onu çeviren bir bilgiyle saklanır.
            let shown = CGRect(origin: .zero, size: size).applying(transform)
            video.width = Int(shown.width.rounded())
            video.height = Int(shown.height.rounded())
        }
        if let rate = try? await track.load(.nominalFrameRate) { video.frameRate = Double(rate) }
        return video
    }

    private static func audio(of track: AVAssetTrack) async -> Audio {
        var audio = Audio()
        guard let format = (try? await track.load(.formatDescriptions))?.first else { return audio }
        audio.codec = codecName(CMFormatDescriptionGetMediaSubType(format))
        if let description = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee {
            audio.sampleRate = description.mSampleRate
            audio.channels = Int(description.mChannelsPerFrame)
        }
        return audio
    }

    private static func text(_ identifier: AVMetadataIdentifier, in metadata: [AVMetadataItem]) async -> String? {
        let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first
        let value = try? await item?.load(.stringValue)
        return value.flatMap { $0.isEmpty ? nil : $0 }
    }

    // MARK: Kodlama adı

    private static let codecNames = [
        "avc1": "H.264", "avc3": "H.264", "hvc1": "HEVC (H.265)", "hev1": "HEVC (H.265)",
        "dvh1": "Dolby Vision", "dvhe": "Dolby Vision", "av01": "AV1", "vp09": "VP9", "mp4v": "MPEG-4",
        "aac": "AAC", "mp4a": "AAC", "aach": "HE-AAC", "aacp": "HE-AAC", ".mp3": "MP3", ".mp2": "MP2",
        "alac": "Apple Lossless", "flac": "FLAC", "opus": "Opus", "lpcm": "PCM (sıkıştırılmamış)",
        "ac-3": "Dolby Digital", "ec-3": "Dolby Digital Plus", "samr": "AMR",
    ]

    /// Dört harflik kodun bilinen adı; bilinmiyorsa kodun kendisi.
    static func codecName(_ code: FourCharCode) -> String? {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }
        guard bytes.allSatisfy({ (0x20..<0x7F).contains($0) }) else { return nil }
        let text = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : codecNames[text.lowercased()] ?? text
    }
}

// MARK: Ekranda gösterilişi

struct InfoLine: Equatable, Identifiable {
    let title: String
    let value: String

    var id: String { title }
}

extension MediaContent {
    var videoLines: [InfoLine] {
        guard let video else { return [] }
        let lines: [InfoLine?] = [
            video.codec.map { InfoLine(title: "Görüntü kodlaması", value: $0) },
            video.width > 0 && video.height > 0
                ? InfoLine(title: "Çözünürlük", value: "\(video.width) × \(video.height)") : nil,
            video.frameRate > 0
                ? InfoLine(title: "Kare hızı", value: "Saniyede \(Self.number(video.frameRate)) kare") : nil,
        ]
        return lines.compactMap { $0 }
    }

    var audioLines: [InfoLine] {
        guard let audio else { return [] }
        let lines: [InfoLine?] = [
            audio.codec.map { InfoLine(title: "Ses kodlaması", value: $0) },
            audio.sampleRate > 0
                ? InfoLine(title: "Örnekleme hızı", value: "\(Self.number(audio.sampleRate / 1000)) kilohertz") : nil,
            audio.channels > 0 ? InfoLine(title: "Ses kanalı", value: Self.channelText(audio.channels)) : nil,
        ]
        return lines.compactMap { $0 }
    }

    var tagLines: [InfoLine] {
        let lines: [InfoLine?] = [
            artist.map { InfoLine(title: "Sanatçı", value: $0) },
            album.map { InfoLine(title: "Albüm", value: $0) },
        ]
        return lines.compactMap { $0 }
    }

    static func channelText(_ count: Int) -> String {
        switch count {
        case 1: "Mono"
        case 2: "Stereo"
        default: "\(count) kanal"
        }
    }

    private static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }
}
