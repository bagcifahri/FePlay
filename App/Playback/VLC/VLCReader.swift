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
        let types = (media.tracksInformation as? [[String: Any]] ?? []).compactMap { $0[VLCMediaTracksInformationType] as? String }
        let hasVideo = types.contains(VLCMediaTracksInformationTypeVideo)
        guard hasVideo || types.contains(VLCMediaTracksInformationTypeAudio) else { return nil }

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
