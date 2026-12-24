import AVFoundation
import MobileVLCKit
import UIKit

/// iOS'un oynatamadığı dosyaları VLC ile çalar.
///
/// VLC, dosya bitince ya da arama gelince kaldığı yerden sürdürülemiyor. Bu yüzden konum burada tutulur;
/// gerektiğinde dosya, `play()` ile o konumdan yeniden başlatılır.
@MainActor
final class VLCEngine: NSObject, PlaybackEngine {
    var onEvent: ((PlaybackEvent) -> Void)?
    var videoPlayer: AVPlayer? { nil }
    var videoView: UIView? { details?.hasVideo == true ? view : nil }

    var rate: Float = 1 { didSet { if isStarted { player?.rate = rate } } }
    var volume: Float = 1 { didSet { if isStarted, volume != oldValue { applyVolume() } } }
    var boundary: Double?
    var playsVideoInBackground = true
    var equalizer = EqualizerSettings() { didSet { if equalizer != oldValue { applyEqualizer() } } }

    /// VLC'nin ekolayzerinde sesi değiştirmeyen ön kazanç.
    private static let neutralGain = 12.0

    private let view = UIView()
    private var player: VLCMediaPlayer?
    private var url: URL?
    private var details: MediaDetails?
    private var loadTask: Task<Void, Never>?

    private var position = 0.0
    private var reportedPosition = 0.0
    /// Kullanıcının isteği; VLC'nin durumu buna sonradan yetişir.
    private var isPlaying = false
    /// VLC'de açık bir dosya var mı? Yoksa `play()` onu `position`dan başlatır.
    private var isStarted = false
    /// VLC bu dosyayı açmaya başladı; önceki dosyadan geç gelen bildirimler böylece ayırt edilir.
    private var hasOpened = false
    private var hasPlayed = false
    /// Sarma sürerken gelen eski konumlar zaman çubuğunu geri sıçratmasın.
    private var seek: (target: Double, date: Date)?

    /// Arka plandayken kapatılan görüntü parçası.
    private var hiddenVideoTrack: Int32?
    /// VLC arka planda görüntü açamaz; dosya orada başladıysa yalnızca sesi vardır.
    private var isMissingVideo = false

    override init() {
        super.init()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true

        let center = NotificationCenter.default
        func listen(_ name: Notification.Name, _ action: @escaping @MainActor (VLCEngine, Notification) -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                MainActor.assumeIsolated { if let self { action(self, notification) } }
            }
        }
        listen(UIApplication.didEnterBackgroundNotification) { engine, _ in engine.enterBackground() }
        listen(UIApplication.didBecomeActiveNotification) { engine, _ in engine.becomeActive() }
        listen(AVAudioSession.interruptionNotification) { engine, notification in
            let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if type == AVAudioSession.InterruptionType.began.rawValue { engine.suspend() }
        }
        listen(AVAudioSession.mediaServicesWereResetNotification) { engine, _ in engine.suspend() }
    }

    /// VLC'nin oynatıcısı silinirken kapanmayı bekler, görüntüyü açan parçası ise ana iş parçacığını.
    /// Ana iş parçacığında silinirse ikisi birbirini sonsuza dek bekler; bu yüzden arka planda bırakılır.
    /// Bir saniye içinde, ana iş parçacığındaki geçici başvurular da bitmiş olur.
    deinit {
        guard let player else { return }
        player.delegate = nil
        player.stop()
        nonisolated(unsafe) let closing = Unmanaged.passRetained(player)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) { closing.release() }
    }

    func load(_ url: URL, startAt position: Double) {
        unload()
        self.url = url
        self.position = position
        loadTask = Task { [weak self] in
            let details = await VLCReader.details(of: url)
            guard !Task.isCancelled, let self else { return }
            guard let details else {
                self.onEvent?(.failed)
                return
            }
            self.details = details
            self.preparePlayer()
            self.onEvent?(.ready(details))
        }
    }

    func play() {
        guard details != nil else { return }
        isPlaying = true
        if isStarted {
            player?.play()
            // Kilit ekranından sürdürülmüş olabilir.
            if UIApplication.shared.applicationState == .background { hideVideo() }
        } else {
            start()
        }
        onEvent?(.playing(true))
    }

    func pause() {
        guard isPlaying else { return }
        isPlaying = false
        // Dosya henüz açılıyorsa VLC bunu yok sayar; açılınca yeniden denenir.
        if isStarted { player?.pause() }
        onEvent?(.playing(false))
    }

    func seek(to position: Double) {
        self.position = position
        reportedPosition = position
        seek = (position, .now)
        if hasPlayed { applySeek() }
    }

    func unload() {
        loadTask?.cancel()
        loadTask = nil
        stop()
        isPlaying = false
        url = nil
        details = nil
        position = 0
        reportedPosition = 0
    }

    // MARK: Başlatma ve durdurma

    private func preparePlayer() {
        guard player == nil else { return }
        let player = VLCMediaPlayer()
        player.delegate = self
        player.drawable = view
        self.player = player
        applyEqualizer()
    }

    private func start() {
        guard let url, let player else { return }
        let media = VLCMedia(url: url)
        if position > 0 { media.addOption(":start-time=\(String(format: "%.3f", position))") }
        if details?.hasVideo == true, UIApplication.shared.applicationState == .background {
            media.addOption(":no-video")
            isMissingVideo = true
        }
        isStarted = true
        reportedPosition = position
        seek = nil
        player.media = media
        player.play()
        player.rate = rate
    }

    private func stop() {
        guard isStarted else { return }
        isStarted = false
        hasOpened = false
        hasPlayed = false
        isMissingVideo = false
        hiddenVideoTrack = nil
        seek = nil
        player?.stop()
    }

    /// Arama geldi ya da ses sistemi yeniden başladı. VLC'nin ses çıkışı bundan sonra susabildiği için
    /// dosya kapatılır; sonraki `play()` kaldığı yerden açar.
    private func suspend() {
        guard isStarted else { return }
        stop()
        guard isPlaying else { return }
        isPlaying = false
        onEvent?(.playing(false))
    }

    // MARK: VLC'nin bildirimleri

    fileprivate func stateChanged() {
        guard isStarted, let player else { return }
        switch player.state {
        case .opening:
            hasOpened = true
        case .playing:
            hasOpened = true
            becamePlaying()
        case .ended where hasOpened:
            stop()
            isPlaying = false
            onEvent?(.finished)
        case .error where hasOpened:
            stop()
            isPlaying = false
            onEvent?(.failed)
        default:
            break
        }
    }

    private func becamePlaying() {
        let isFirst = !hasPlayed
        hasPlayed = true
        // Açılırken istenenler ancak şimdi geçerli olur.
        if isFirst {
            player?.rate = rate
            applyVolume()
            if seek != nil { applySeek() }
        }
        if !isPlaying { player?.pause() }
    }

    fileprivate func timeChanged() {
        guard isStarted, hasPlayed, isPlaying, let milliseconds = player?.time.value?.doubleValue else { return }
        let time = max(0, milliseconds / 1000)
        if let seek {
            let isStale = abs(time - seek.target) > 1.5 && Date.now.timeIntervalSince(seek.date) < 1.5
            if isStale { return }
            self.seek = nil
        }
        // VLC ses dosyasında da ekranı açık tutuyor; pil boşuna harcanmasın.
        if details?.hasVideo == false, UIApplication.shared.isIdleTimerDisabled { UIApplication.shared.isIdleTimerDisabled = false }
        updateDuration()
        let previous = position
        position = time
        if abs(time - reportedPosition) >= 0.4 {
            reportedPosition = time
            onEvent?(.time(time))
        }
        if let boundary, previous < boundary, time >= boundary { onEvent?(.boundary) }
    }

    private func updateDuration() {
        guard let details, !details.isDurationExact, let duration = player?.media?.seconds, duration > 0, abs(duration - details.duration) > 1 else { return }
        self.details?.duration = duration
        onEvent?(.duration(duration))
    }

    // MARK: Ses

    private func applySeek() {
        player?.time = VLCTime(int: Int32(min(position * 1000, Double(Int32.max))))
    }

    /// VLC, düzeyin küpünü alır; böylece iki motorda da aynı duyulur.
    private func applyVolume() {
        player?.audio?.volume = Int32((cbrt(max(0, volume)) * 100).rounded())
    }

    private func applyEqualizer() {
        guard let player else { return }
        guard equalizer.isActive else {
            if player.equalizer != nil { player.equalizer = nil }
            return
        }
        let values = player.equalizer ?? VLCAudioEqualizer()
        // VLC'de sınırlayıcı yok; yükseltilen bantlar taşmasın diye ses biraz kısılır.
        let headroom = max(0, equalizer.gains.max() ?? 0) / 2
        let gain = Float(Self.neutralGain + Double(equalizer.boost.rawValue) - headroom)
        if values.preAmplification != gain { values.preAmplification = gain }
        for band in values.bands {
            let gain = Float(equalizer.gain(at: Double(band.frequency)))
            if band.amplification != gain { band.amplification = gain }
        }
        if player.equalizer == nil { player.equalizer = values }
    }

    // MARK: Arka plan

    private func enterBackground() {
        guard isStarted, isPlaying, details?.hasVideo == true else { return }
        if playsVideoInBackground { hideVideo() } else { pause() }
    }

    /// Görünmeyen görüntüyü çözmek pili boşuna harcar.
    private func hideVideo() {
        guard hiddenVideoTrack == nil, let player else { return }
        let track = player.currentVideoTrackIndex
        guard track >= 0 else { return }
        hiddenVideoTrack = track
        player.currentVideoTrackIndex = -1
    }

    private func becomeActive() {
        if let hiddenVideoTrack {
            self.hiddenVideoTrack = nil
            player?.currentVideoTrackIndex = hiddenVideoTrack
        }
        guard isMissingVideo else { return }
        // Arka planda başlayan videonun görüntüsü için dosya yeniden açılır.
        stop()
        if isPlaying { start() }
    }
}

extension VLCEngine: VLCMediaPlayerDelegate {
    // VLCKit bildirimleri ana iş parçacığında gönderir.
    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        MainActor.assumeIsolated { stateChanged() }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        MainActor.assumeIsolated { timeChanged() }
    }
}
