import Foundation

/// Dosyalarda kalınan yeri hatırlar.
struct PositionStore {
    /// Şarkı gibi kısa dosyalar "yalnızca uzun dosyalarda" seçiliyken baştan başlar.
    private static let longDuration = 300.0

    private struct Entry: Codable {
        var position: Double
        var savedAt: Date
        /// Eski kayıtlarda yok; onların hepsi uzun dosyalardır.
        var duration: Double?
    }

    private static let key = "konumlar"
    private static let limit = 500
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func position(for item: MediaItem, mode: ResumeMode = .longOnly) -> Double {
        guard mode != .never, let entry = entries()[item.fingerprint] else { return 0 }
        return mode == .always || (entry.duration ?? .infinity) >= Self.longDuration ? entry.position : 0
    }

    /// Başına veya sonuna çok yakınsa hatırlanacak bir yer yoktur.
    func save(_ position: Double, duration: Double, for item: MediaItem) {
        var entries = entries()
        if position > 5, duration - position > 10 {
            entries[item.fingerprint] = Entry(position: position, savedAt: .now, duration: duration)
        } else if entries.removeValue(forKey: item.fingerprint) == nil {
            return
        }
        if entries.count > Self.limit, let oldest = entries.min(by: { $0.value.savedAt < $1.value.savedAt }) {
            entries.removeValue(forKey: oldest.key)
        }
        defaults.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }

    private func entries() -> [String: Entry] {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }
}
