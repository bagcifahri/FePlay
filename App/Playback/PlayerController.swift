import Foundation
import Observation
import UIKit

/// Çalma sırasını ve oynatıcının durumunu yönetir. Ekranlar ve kilit ekranı yalnızca bunu kullanır.
@MainActor
@Observable
final class PlayerController {
    enum Status: Equatable {
        case idle, loading, ready, failed
    }

    static let rates: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]
    static let skipInterval = 15.0
    /// Dosyanın bu kadarı geçildiyse Önceki düğmesi önce başa döner.
    private static let restartThreshold = 3.0
    private static let rateKey = "hiz"

    private(set) var queue: [MediaItem] = []
    private(set) var index = 0
    private(set) var status = Status.idle
    private(set) var isPlaying = false
    private(set) var time = 0.0
    private(set) var details = MediaDetails(duration: 0)
    /// Tam ekran oynatıcı açık mı?
    var isPresented = false

    var rate: Float {
        didSet {
            engine.rate = rate
            defaults.set(rate, forKey: Self.rateKey)
            onChange?()
        }
    }

    @ObservationIgnored let engine: PlaybackEngine
    /// Kilit ekranını güncellemek için; saniye başı değil, yalnızca durum değişince çağrılır.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onOpen: ((MediaItem) -> Void)?

    @ObservationIgnored private let session: AudioSessionControlling
    @ObservationIgnored private let positions: PositionStore
    @ObservationIgnored private let defaults: UserDefaults
    /// Kullanıcının isteği. Telefon araması araya girince değişmez; böylece sonra devam edilebilir.
    @ObservationIgnored private var wantsPlayback = false
    @ObservationIgnored private var lastSavedTime = 0.0
    @ObservationIgnored private var scopedURL: URL?

    init(engine: PlaybackEngine, session: AudioSessionControlling, defaults: UserDefaults = .standard) {
        self.engine = engine
        self.session = session
        self.defaults = defaults
        positions = PositionStore(defaults: defaults)
        let savedRate = defaults.float(forKey: Self.rateKey)
        rate = Self.rates.contains(savedRate) ? savedRate : 1
        engine.rate = rate
        engine.onEvent = { [weak self] in self?.handle($0) }
        session.onInterruptionEnded = { [weak self] shouldResume in
            guard let self, shouldResume, self.wantsPlayback else { return }
            self.play()
        }
        session.onOutputLost = { [weak self] in self?.pause() }
    }

    var current: MediaItem? { queue.indices.contains(index) ? queue[index] : nil }
    var hasNext: Bool { index + 1 < queue.count }
    var duration: Double { details.duration }

    // MARK: Sıra

    func open(_ items: [MediaItem], at start: Int = 0) {
        guard items.indices.contains(start) else { return }
        isPresented = true
        // Çalan dosyaya yeniden dokunmak onu baştan başlatmaz, oynatıcıyı açar.
        // Aynı yere başka bir dosya konmuş olabilir; o zaman boyut değişir.
        if let current, items[start].url == current.url, items[start].size == current.size, status == .ready || status == .loading {
            queue = items
            index = start
            onChange?()
            return
        }
        savePosition()
        queue = items
        begin(at: start, playing: true)
    }

    func next() {
        guard hasNext else { return }
        savePosition()
        begin(at: index + 1, playing: wantsPlayback || status == .failed)
    }

    func previous() {
        guard current != nil else { return }
        if index == 0 || (status == .ready && time > Self.restartThreshold) {
            seek(to: 0)
        } else {
            savePosition()
            begin(at: index - 1, playing: wantsPlayback || status == .failed)
        }
    }

    /// Dosyanın görünen adı değişti; çalma kesilmez.
    func rename(_ url: URL, to title: String) {
        for index in queue.indices where queue[index].url == url { queue[index].title = title }
        onChange?()
    }

    /// Silinecek dosyaları sıradan çıkarır. Çalan dosya da siliniyorsa oynatma biter.
    func remove(_ urls: Set<URL>) {
        guard let current else { return }
        if urls.contains(current.url) {
            close()
            return
        }
        let removedBefore = queue[..<index].count(where: { urls.contains($0.url) })
        queue.removeAll { urls.contains($0.url) }
        index -= removedBefore
        onChange?()
    }

    /// Oynatmayı bitirir ve sırayı boşaltır.
    func close() {
        savePosition()
        engine.unload()
        releaseFile()
        wantsPlayback = false
        queue = []
        index = 0
        status = .idle
        isPlaying = false
        isPresented = false
        time = 0
        details = MediaDetails(duration: 0)
        session.deactivate()
        onChange?()
    }

    // MARK: Kontroller

    func toggle() {
        isPlaying ? pause() : play()
    }

    func play() {
        wantsPlayback = true
        guard status == .ready else { return }
        session.activate { [weak self] in
            // Oturum açılırken kullanıcı duraklatmış ya da dosya değişmiş olabilir.
            guard let self, self.wantsPlayback, self.status == .ready else { return }
            self.engine.play()
        }
    }

    func pause() {
        wantsPlayback = false
        engine.pause()
    }

    func skip(_ seconds: Double) {
        seek(to: time + seconds)
    }

    func seek(to position: Double) {
        guard status == .ready else { return }
        // Yeni konum hemen gösterilir; VoiceOver da doğru değeri okur.
        time = min(max(0, position), duration)
        engine.seek(to: time)
        onChange?()
    }

    func savePosition() {
        guard status == .ready, let current else { return }
        lastSavedTime = time
        positions.save(time, duration: duration, for: current)
    }

    // MARK: Motor

    private func begin(at newIndex: Int, playing: Bool) {
        index = newIndex
        guard let item = current else { return }
        engine.unload()
        releaseFile()
        if item.url.startAccessingSecurityScopedResource() { scopedURL = item.url }

        wantsPlayback = playing
        status = .loading
        isPlaying = false
        details = MediaDetails(duration: 0)
        time = positions.position(for: item)
        lastSavedTime = time
        engine.load(item.url, startAt: time)
        onOpen?(item)
        onChange?()
    }

    private func releaseFile() {
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
    }

    private func handle(_ event: PlaybackEvent) {
        switch event {
        case let .ready(details):
            self.details = details
            status = .ready
            if wantsPlayback { play() }
            onChange?()
        case let .time(newTime):
            guard status == .ready else { return }
            time = newTime
            if abs(newTime - lastSavedTime) >= 5 { savePosition() }
        case let .playing(isPlaying):
            guard status == .ready, self.isPlaying != isPlaying else { return }
            self.isPlaying = isPlaying
            if !isPlaying { savePosition() }
            onChange?()
        case .finished:
            time = duration
            if hasNext {
                next()
            } else {
                wantsPlayback = false
                isPlaying = false
                seek(to: 0)
                savePosition()
            }
        case .failed:
            status = .failed
            isPlaying = false
            onChange?()
        }
    }
}
