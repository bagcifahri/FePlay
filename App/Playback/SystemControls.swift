import MediaPlayer
import UIKit

/// Kilit ekranı, Denetim Merkezi ve kulaklık düğmeleri.
@MainActor
final class SystemControls {
    private let player: PlayerController
    private let commands = MPRemoteCommandCenter.shared()
    /// Ayarlar yalnızca değişince sisteme bildirilir.
    private var applied: (values: SettingsValues, rate: Float, isBook: Bool)?
    /// Kapak her oynat/duraklatta sisteme yeniden hazırlanmasın diye saklanır.
    private var artwork: (image: UIImage, item: MPMediaItemArtwork)?

    init(player: PlayerController) {
        self.player = player

        on(commands.playCommand) { player, _ in player.play() }
        on(commands.pauseCommand) { player, _ in player.pause() }
        on(commands.togglePlayPauseCommand) { player, _ in player.toggle() }
        on(commands.nextTrackCommand) { player, _ in player.go(.forward, by: player.settings.remoteRole) }
        on(commands.previousTrackCommand) { player, _ in player.go(.back, by: player.settings.remoteRole) }
        on(commands.skipForwardCommand) { player, _ in player.skipForward() }
        on(commands.skipBackwardCommand) { player, _ in player.skipBackward() }
        on(commands.changePlaybackPositionCommand) { player, event in
            if let event = event as? MPChangePlaybackPositionCommandEvent { player.seek(to: event.positionTime / player.timeScale) }
        }
        on(commands.changePlaybackRateCommand) { player, event in
            if let event = event as? MPChangePlaybackRateCommandEvent { player.rate = event.playbackRate }
        }

        player.onChange = { [weak self] in self?.update() }
        update()
    }

    private func on(
        _ command: MPRemoteCommand,
        perform action: @escaping @MainActor (PlayerController, MPRemoteCommandEvent) -> Void
    ) {
        command.addTarget { [weak player = self.player] event in
            guard let player, player.current != nil else { return .noActionableNowPlayingItem }
            action(player, event)
            return .success
        }
    }

    private func update() {
        let settings = player.settings
        commands.nextTrackCommand.isEnabled = player.canGo(.forward, by: settings.remoteRole)
        commands.previousTrackCommand.isEnabled = player.canGo(.back, by: settings.remoteRole)
        if applied == nil || applied! != (settings, player.rate, player.isBook) {
            applied = (settings, player.rate, player.isBook)
            // Sarma kapalıyken kilit ekranı onların yerine Önceki ve Sonraki düğmelerini gösterir.
            commands.skipForwardCommand.isEnabled = settings.showsSkipOnLockScreen
            commands.skipBackwardCommand.isEnabled = settings.showsSkipOnLockScreen
            commands.skipForwardCommand.preferredIntervals = [NSNumber(value: settings.skipForward)]
            commands.skipBackwardCommand.preferredIntervals = [NSNumber(value: settings.skipBackward)]
            commands.changePlaybackRateCommand.supportedPlaybackRates = settings.rates(including: player.rate, isBook: player.isBook).map { NSNumber(value: $0) }
        }

        guard let item = player.current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        let mediaType: MPNowPlayingInfoMediaType = player.details.hasVideo ? .video : .audio
        // Kitapta gösterilen süreler gerçek süredir; ayrıca hızlanmaz.
        let rate = player.isBook ? 1 : Double(player.rate)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyPlaybackDuration: player.shown(player.duration),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.shown(player.time),
            MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? rate : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: rate,
            MPNowPlayingInfoPropertyMediaType: mediaType.rawValue,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: player.index,
            MPNowPlayingInfoPropertyPlaybackQueueCount: player.queue.count,
        ]
        info[MPMediaItemPropertyArtist] = player.details.artist
        if let image = player.details.artwork {
            if artwork?.image !== image {
                artwork = (image, MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image })
            }
            info[MPMediaItemPropertyArtwork] = artwork?.item
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
