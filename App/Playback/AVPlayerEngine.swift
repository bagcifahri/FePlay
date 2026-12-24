import AVFoundation
import UIKit

/// iOS'un kendi oynatıcısı. Küçük pencere ve AirPlay ile görüntü yalnızca bununla çalışır.
@MainActor
final class AVPlayerEngine: PlaybackEngine {
    var onEvent: ((PlaybackEvent) -> Void)?
    var videoPlayer: AVPlayer? { player }
    var videoView: UIView? { nil }

    var rate: Float = 1 {
        didSet {
            player.defaultRate = rate
            if player.rate != 0 { player.rate = rate }
        }
    }

    var volume: Float {
        get { player.volume }
        set { if player.volume != newValue { player.volume = newValue } }
    }

    var boundary: Double? {
        didSet {
            guard boundary != oldValue else { return }
            if let boundaryObserver { player.removeTimeObserver(boundaryObserver) }
            boundaryObserver = boundary.map { position in
                let time = NSValue(time: CMTime(seconds: position, preferredTimescale: 600))
                return player.addBoundaryTimeObserver(forTimes: [time], queue: .main) { [weak self] in
                    MainActor.assumeIsolated { self?.onEvent?(.boundary) }
                }
            }
        }
    }

    var playsVideoInBackground = true {
        didSet { player.audiovisualBackgroundPlaybackPolicy = playsVideoInBackground ? .continuesIfPossible : .pauses }
    }

    var equalizer = EqualizerSettings() {
        didSet { if equalizer != oldValue { applyEqualizer() } }
    }

    private let player = AVPlayer()
    private var audioTracks: [AVAssetTrack] = []
    private(set) var processors: [EqualizerProcessor] = []
    private var boundaryObserver: Any?
    private var timeObserver: Any?
    private var playingObservation: NSKeyValueObservation?
    private var itemObservation: NSKeyValueObservation?
    private var itemNotifications: [NSObjectProtocol] = []
    private var loadTask: Task<Void, Never>?
    /// Sarma sürerken gelen eski konumlar zaman çubuğunu geri sıçratmasın diye sayılır.
    private var pendingSeeks = 0

    init() {
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 2),
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reportTime() }
        }
        playingObservation = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.onEvent?(.playing(self.player.timeControlStatus != .paused))
            }
        }
    }

    func load(_ url: URL, startAt position: Double) {
        unload()
        loadTask = Task { [weak self] in
            // Değişken bit hızlı ses dosyalarında konumlar ancak bu seçenekle kesin olur.
            let isAudio = MediaItem.Kind(fileExtension: url.pathExtension) == .audio
            let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: isAudio])
            do {
                let content = try await asset.playableContent()
                var details = MediaDetails(duration: content.duration)
                details.hasVideo = content.hasVideo
                (details.artist, details.artwork) = await Self.tags(of: asset)
                guard !Task.isCancelled else { return }
                self?.start(asset, content.audioTracks, at: position, details: details)
            } catch {
                guard !Task.isCancelled else { return }
                self?.onEvent?(.failed)
            }
        }
    }

    func play() { player.play() }
    func pause() { player.pause() }

    func seek(to position: Double) {
        let time = CMTime(seconds: position, preferredTimescale: 600)
        guard player.currentItem?.status == .readyToPlay else {
            // Dosya hazır olmadan tamamlanma bildirimi istemek uygulamayı çökertir.
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
            return
        }
        pendingSeeks += 1
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.pendingSeeks = max(0, self.pendingSeeks - 1)
                self.reportTime()
            }
        }
    }

    func unload() {
        loadTask?.cancel()
        loadTask = nil
        itemObservation = nil
        itemNotifications.forEach(NotificationCenter.default.removeObserver)
        itemNotifications = []
        pendingSeeks = 0
        audioTracks = []
        processors = []
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    private func start(_ asset: AVURLAsset, _ audioTracks: [AVAssetTrack], at position: Double, details: MediaDetails) {
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .spectral
        observe(item)
        self.audioTracks = audioTracks
        connectEqualizer(to: item)
        player.replaceCurrentItem(with: item)
        if position > 0 { seek(to: position) }
        onEvent?(.ready(details))
    }

    // MARK: Ekolayzer

    /// Kapalıyken sese hiç dokunulmaz.
    private func applyEqualizer() {
        guard let item = player.currentItem else { return }
        if equalizer.isActive, !processors.isEmpty {
            for processor in processors { processor.update(equalizer) }
        } else {
            connectEqualizer(to: item)
        }
    }

    private func connectEqualizer(to item: AVPlayerItem) {
        let tap = equalizer.isActive ? AudioTap.mix(for: audioTracks, settings: equalizer) : nil
        processors = tap?.processors ?? []
        if item.audioMix != nil || tap != nil { item.audioMix = tap?.mix }
    }

    private func observe(_ item: AVPlayerItem) {
        itemObservation = item.observe(\.status) { [weak self] _, _ in
            Task { @MainActor in
                if let self, self.player.currentItem?.status == .failed { self.onEvent?(.failed) }
            }
        }
        func listen(_ name: Notification.Name, _ event: PlaybackEvent) {
            itemNotifications.append(
                NotificationCenter.default.addObserver(forName: name, object: item, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onEvent?(event) }
                }
            )
        }
        listen(AVPlayerItem.didPlayToEndTimeNotification, .finished)
        listen(AVPlayerItem.failedToPlayToEndTimeNotification, .failed)
    }

    private func reportTime() {
        guard pendingSeeks == 0, player.currentItem?.status == .readyToPlay else { return }
        let seconds = player.currentTime().seconds
        if seconds.isFinite { onEvent?(.time(max(0, seconds))) }
    }

    private static func tags(of asset: AVURLAsset) async -> (artist: String?, artwork: UIImage?) {
        guard let metadata = try? await asset.load(.commonMetadata) else { return (nil, nil) }
        let artistItem = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtist).first
        let artworkItem = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtwork).first
        let artist = try? await artistItem?.load(.stringValue)
        let artworkData = try? await artworkItem?.load(.dataValue)
        guard let image = artworkData.flatMap({ UIImage(data: $0) }) else { return (artist, nil) }
        return (artist, await reduced(image))
    }

    /// Dev kapaklar çizimi yavaşlatır; ekran için fazlası gerekmez.
    private static func reduced(_ image: UIImage, to limit: CGFloat = 1000) async -> UIImage {
        let ratio = min(1, limit / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        return await image.byPreparingThumbnail(ofSize: size) ?? image
    }
}
