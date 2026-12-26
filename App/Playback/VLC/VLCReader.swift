import MobileVLCKit
import UIKit

/// Dosyanın uzunluğunu, türünü ve etiketlerini VLC ile okur.
@MainActor
final class VLCReader: NSObject {
    /// VLC'nin de tanımadığı dosyada `nil`. Uzunluk baştan anlaşılmıyorsa 0'dır.
    static func details(of url: URL) async -> MediaDetails? {
        await VLCRuntime.prepare()
        return await VLCReader(url).read()
    }

    /// Dosyanın ses ve görüntüsünün özellikleri; VLC'nin de tanımadığı dosyada `nil`.
    static func content(of url: URL) async -> MediaContent? {
        await VLCRuntime.prepare()
        let reader = VLCReader(url)
        await reader.parse()
        return reader.content
    }

    private static let timeout = 15.0
    private let url: URL
    private let media: VLCMedia
    private var continuation: CheckedContinuation<Void, Never>?

    private init(_ url: URL) {
        self.url = url
        media = VLCMedia(url: url)
    }

    private func read() async -> MediaDetails? {
        await parse()
        let hasVideo = track(VLCMediaTracksInformationTypeVideo) != nil
        guard hasVideo || track(VLCMediaTracksInformationTypeAudio) != nil else { return nil }

        let exact = OggLength.seconds(of: url)
        var details = MediaDetails(duration: exact ?? media.seconds)
        details.isDurationExact = exact != nil
        details.hasVideo = hasVideo
        details.artist = media.metaData.artist
        if !hasVideo, let cover = media.metaData.artworkURL, cover.isFileURL {
            details.artwork = await Self.image(at: cover)
        }
        return details
    }

    private var content: MediaContent? {
        let video = track(VLCMediaTracksInformationTypeVideo)
        let audio = track(VLCMediaTracksInformationTypeAudio)
        guard video != nil || audio != nil else { return nil }

        var content = MediaContent(duration: OggLength.seconds(of: url) ?? media.seconds)
        content.artist = media.metaData.artist
        content.album = media.metaData.album
        content.video = video.map { track in
            let divisor = Self.number(track, VLCMediaTracksInformationFrameRateDenominator)
            return MediaContent.Video(
                codec: Self.codec(track, VLCMediaTracksInformationTypeVideo),
                width: Int(Self.number(track, VLCMediaTracksInformationVideoWidth)),
                height: Int(Self.number(track, VLCMediaTracksInformationVideoHeight)),
                frameRate: divisor > 0 ? Self.number(track, VLCMediaTracksInformationFrameRate) / divisor : 0
            )
        }
        content.audio = audio.map { track in
            MediaContent.Audio(
                codec: Self.codec(track, VLCMediaTracksInformationTypeAudio),
                sampleRate: Self.number(track, VLCMediaTracksInformationAudioRate),
                channels: Int(Self.number(track, VLCMediaTracksInformationAudioChannelsNumber))
            )
        }
        return content
    }

    private func track(_ type: String) -> [String: Any]? {
        (media.tracksInformation as? [[String: Any]])?.first { $0[VLCMediaTracksInformationType] as? String == type }
    }

    private static func number(_ track: [String: Any], _ key: String) -> Double {
        (track[key] as? NSNumber)?.doubleValue ?? 0
    }

    private static func codec(_ track: [String: Any], _ type: String) -> String? {
        guard let code = (track[VLCMediaTracksInformationCodec] as? NSNumber)?.uint32Value else { return nil }
        let name = VLCMedia.codecName(forFourCC: code, trackType: type)
        return name.isEmpty ? nil : name
    }

    private func parse() async {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            media.delegate = self
            // 2: kapağı yalnızca dosyanın kendisinden ve yanından al, internetten değil.
            let status = media.parse(options: VLCMediaParsingOptions(rawValue: 2), timeout: Int32(Self.timeout * 1000))
            if status != 0 { finish() }
            Task {
                try? await Task.sleep(for: .seconds(Self.timeout + 2))
                finish()
            }
        }
    }

    private func finish() {
        continuation?.resume()
        continuation = nil
    }

    private static func image(at url: URL) async -> UIImage? {
        await Task.detached { UIImage(contentsOfFile: url.path(percentEncoded: false)) }.value?
            .byPreparingThumbnail(ofSize: CGSize(width: 1000, height: 1000))
    }
}

extension VLCReader: VLCMediaDelegate {
    nonisolated func mediaDidFinishParsing(_ aMedia: VLCMedia) {
        MainActor.assumeIsolated { finish() }
    }
}

extension VLCMedia {
    /// Bilinmiyorsa 0.
    var seconds: Double { max(0, (length.value?.doubleValue ?? 0) / 1000) }
}
