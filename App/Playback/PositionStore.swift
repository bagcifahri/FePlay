import Foundation

/// Uzun dosyalarda kalınan yeri hatırlar.
struct PositionStore {
    /// Şarkı gibi kısa dosyalar her zaman baştan başlar.
    static let minimumDuration = 300.0

    private struct Entry: Codable {
        var position: Double
        var savedAt: Date
    }

    private static let key = "konumlar"
    private static let limit = 500
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func position(for item: MediaItem) -> Double {
        entries()[item.fingerprint]?.position ?? 0
    }

    /// Başına veya sonuna çok yakınsa hatırlanacak bir yer yoktur.
    func save(_ position: Double, duration: Double, for item: MediaItem) {
        var entries = entries()
        if duration >= Self.minimumDuration, position > 5, duration - position > 10 {
            entries[item.fingerprint] = Entry(position: position, savedAt: .now)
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
