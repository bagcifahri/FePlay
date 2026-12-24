import MediaPlayer
import UIKit

/// Kilit ekranı, Denetim Merkezi ve kulaklık düğmeleri.
@MainActor
final class SystemControls {
    private let player: PlayerController
    private let commands = MPRemoteCommandCenter.shared()
    /// Kapak her oynat/duraklatta sisteme yeniden hazırlanmasın diye saklanır.
    private var artwork: (image: UIImage, item: MPMediaItemArtwork)?

    init(player: PlayerController) {
        self.player = player

        on(commands.playCommand) { player, _ in player.play() }
        on(commands.pauseCommand) { player, _ in player.pause() }
        on(commands.togglePlayPauseCommand) { player, _ in player.toggle() }
        on(commands.nextTrackCommand) { player, _ in player.next() }
        on(commands.previousTrackCommand) { player, _ in player.previous() }
        on(commands.skipForwardCommand) { player, _ in player.skip(PlayerController.skipInterval) }
        on(commands.skipBackwardCommand) { player, _ in player.skip(-PlayerController.skipInterval) }
        on(commands.changePlaybackPositionCommand) { player, event in
            if let event = event as? MPChangePlaybackPositionCommandEvent { player.seek(to: event.positionTime) }
        }
        on(commands.changePlaybackRateCommand) { player, event in
            if let event = event as? MPChangePlaybackRateCommandEvent { player.rate = event.playbackRate }
        }
        let interval = [NSNumber(value: PlayerController.skipInterval)]
        commands.skipForwardCommand.preferredIntervals = interval
        commands.skipBackwardCommand.preferredIntervals = interval
        commands.changePlaybackRateCommand.supportedPlaybackRates = PlayerController.rates.map { NSNumber(value: $0) }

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
        commands.nextTrackCommand.isEnabled = player.hasNext

        guard let item = player.current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        let mediaType: MPNowPlayingInfoMediaType = player.details.hasVideo ? .video : .audio
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyPlaybackDuration: player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: player.time,
            MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? Double(player.rate) : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(player.rate),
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
