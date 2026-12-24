import Foundation
import Observation

/// Süre dolunca ya da dosya bitince oynatmayı durdurur; son saniyelerde sesi yavaşça kısar.
@MainActor
@Observable
final class SleepTimer {
    enum Mode: Equatable {
        case until(Date)
        case endOfFile
    }

    static let choices = [5, 10, 15, 30, 45, 60, 90]
    private static let fade = 20.0

    private(set) var mode: Mode?
    /// Yukarı yuvarlanmış kalan dakika; yalnızca süreli kipte.
    private(set) var minutesLeft: Int?

    @ObservationIgnored var onVolume: ((Float) -> Void)?
    @ObservationIgnored var onExpire: (() -> Void)?
    @ObservationIgnored private var task: Task<Void, Never>?

    func start(minutes: Int, now: Date = .now) {
        begin(.until(now.addingTimeInterval(Double(minutes) * 60)), now: now)
    }

    func extend(minutes: Int, now: Date = .now) {
        guard case let .until(end) = mode else { return }
        begin(.until(end.addingTimeInterval(Double(minutes) * 60)), now: now)
    }

    func startUntilEndOfFile() { begin(.endOfFile, now: .now) }

    func cancel() {
        guard mode != nil else { return }
        clear()
        onVolume?(1)
    }

    /// Duraklatılmışken uygulama uykuya geçer ve süre o sırada dolabilir.
    /// Kullanıcı yeniden oynatınca eski zamanlayıcı onu durdurmamalı.
    func discardIfExpired(now: Date = .now) {
        if case let .until(end) = mode, end <= now { cancel() }
    }

    func tick(now: Date = .now) {
        guard case let .until(end) = mode else { return }
        let left = end.timeIntervalSince(now)
        guard left > 0 else {
            clear()
            onExpire?()
            return
        }
        let minutes = Int((left / 60).rounded(.up))
        if minutes != minutesLeft { minutesLeft = minutes }
        onVolume?(Self.volume(left: left))
    }

    /// Dosyanın sonunu bekliyorsa sesi ona göre kısar.
    func fileProgressed(left: Double) {
        if mode == .endOfFile { onVolume?(Self.volume(left: left)) }
    }

    private static func volume(left: Double) -> Float { Float(min(1, max(0, left / fade))) }

    private func begin(_ mode: Mode, now: Date) {
        clear()
        self.mode = mode
        onVolume?(1)
        guard mode != .endOfFile else { return }
        tick(now: now)
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }
    }

    private func clear() {
        task?.cancel()
        task = nil
        mode = nil
        minutesLeft = nil
    }
}
