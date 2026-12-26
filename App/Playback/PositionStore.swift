import Foundation
import Observation

/// Dosyalarda kalınan yeri hatırlar. Listelerdeki satırlar da buradan izler.
@MainActor
@Observable
final class PositionStore {
    /// Şarkı gibi kısa dosyalar "yalnızca uzun dosyalarda" seçiliyken baştan başlar.
    private static let longDuration = 300.0

    struct Entry: Codable, Sendable {
        var position: Double
        var savedAt: Date
        /// Eski kayıtlarda yok; onların hepsi uzun dosyalardır.
        var duration: Double?
    }

    nonisolated static let key = "konumlar"
    private static let limit = 500
    /// Anahtarı `MediaItem.fingerprint`.
    private(set) var entries: [String: Entry]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        entries = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    func position(for item: MediaItem, mode: ResumeMode = .longOnly) -> Double {
        guard mode != .never, let entry = entries[item.fingerprint] else { return 0 }
        return mode == .always || (entry.duration ?? .infinity) >= Self.longDuration ? entry.position : 0
    }

    /// Yedekteki konumları ekler; telefondaki daha yeni konum korunur.
    func merge(_ others: [String: Entry]) {
        let merged = entries.merging(others) { $0.savedAt >= $1.savedAt ? $0 : $1 }
        let newest = merged.sorted { $0.value.savedAt > $1.value.savedAt }.prefix(Self.limit)
        entries = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        persist()
    }

    /// Başına veya sonuna çok yakınsa hatırlanacak bir yer yoktur.
    func save(_ position: Double, duration: Double, for item: MediaItem) {
        var entries = entries
        if position > 5, duration - position > 10 {
            entries[item.fingerprint] = Entry(position: position, savedAt: .now, duration: duration)
        } else if entries.removeValue(forKey: item.fingerprint) == nil {
            return
        }
        if entries.count > Self.limit, let oldest = entries.min(by: { $0.value.savedAt < $1.value.savedAt }) {
            entries.removeValue(forKey: oldest.key)
        }
        self.entries = entries
        persist()
    }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }
}
