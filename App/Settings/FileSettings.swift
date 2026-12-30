import Foundation
import Observation

/// Bir dosyanın genel ayarlardan ayrılan ayarları. Yalnızca seçilenler tutulur; diğerleri genel ayarı izler.
struct FileSettings: Equatable, Sendable {
    private struct Setting {
        let path: PartialKeyPath<SettingsValues>
        let copy: (SettingsValues, inout SettingsValues) -> Void

        init<Value>(_ path: WritableKeyPath<SettingsValues, Value>) {
            self.path = path
            copy = { $1[keyPath: path] = $0[keyPath: path] }
        }
    }

    /// Dosyaya özel yapılabilen ayarlar, `SettingsValues`taki adlarıyla. Yeni ayar buraya da eklenir;
    /// uygulamanın bütününe ait olanlar (tema gibi) eklenmez. Unutulursa `FileSettingsTests` uyarır.
    private static let settings: [String: Setting] = [
        "skipForward": Setting(\.skipForward),
        "skipBackward": Setting(\.skipBackward),
        "longSkip": Setting(\.longSkip),
        "buttonRole": Setting(\.buttonRole),
        "previousRestarts": Setting(\.previousRestarts),
        "showsSkipOnLockScreen": Setting(\.showsSkipOnLockScreen),
        "remoteRole": Setting(\.remoteRole),
        "fixedRate": Setting(\.fixedRate),
        "rateStep": Setting(\.rateStep),
        "endAction": Setting(\.endAction),
        "resume": Setting(\.resume),
        "resumeRewind": Setting(\.resumeRewind),
        "playsVideoInBackground": Setting(\.playsVideoInBackground),
        "startsPictureInPicture": Setting(\.startsPictureInPicture),
        "scrubberStep": Setting(\.scrubberStep),
        "hasHaptics": Setting(\.hasHaptics),
        "equalizer": Setting(\.equalizer),
        "bookVoice": Setting(\.bookVoice),
        "sentencePause": Setting(\.sentencePause),
        "resumesAtSentenceStart": Setting(\.resumesAtSentenceStart),
        "bookStep": Setting(\.bookStep),
        "readsPageImages": Setting(\.readsPageImages),
    ]
    private static let names = Dictionary(uniqueKeysWithValues: settings.map { ($0.value.path, $0.key) })
    static var allNames: Set<String> { Set(settings.keys) }

    /// Yalnızca `own` içindekilerin değeri anlamlıdır, diğerleri varsayılandır.
    private var values = SettingsValues()
    private var own: Set<String> = []

    init() {}

    var isEmpty: Bool { own.isEmpty }

    func contains(_ path: PartialKeyPath<SettingsValues>) -> Bool {
        Self.names[path].map { own.contains($0) } ?? false
    }

    mutating func set<Value>(_ path: WritableKeyPath<SettingsValues, Value>, to value: Value) {
        guard let name = Self.names[path] else { return assertionFailure("Dosyaya özel yapılamayan ayar") }
        values[keyPath: path] = value
        own.insert(name)
    }

    /// Ayar yeniden genel ayarı izler.
    mutating func remove(_ path: PartialKeyPath<SettingsValues>) {
        guard let name = Self.names[path], own.remove(name) != nil else { return }
        Self.settings[name]?.copy(SettingsValues(), &values)
    }

    /// Genel ayarların üzerine dosyanın kendi ayarlarını koyar.
    func applied(to general: SettingsValues) -> SettingsValues {
        var result = general
        for name in own { Self.settings[name]?.copy(values, &result) }
        return result
    }
}

extension FileSettings: Codable {
    private enum CodingKeys: String, CodingKey { case own, values }

    /// Daha yeni bir sürümden gelen, burada bilinmeyen ayarlar atlanır.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        own = Set(try container.decode([String].self, forKey: .own)).intersection(Self.allNames)
        let saved = AppSettings.values(from: try container.decode(Data.self, forKey: .values))
        for name in own { Self.settings[name]?.copy(saved, &values) }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(own.sorted(), forKey: .own)
        try container.encode(JSONEncoder().encode(values), forKey: .values)
    }
}

/// Dosyalara özel ayarlar. Yer işaretleri gibi dosya adı ve boyutuyla tutulur; aynı dosya Son Açılanlar'dan da
/// Kaydedilenler'den de açılsa ayarları yerindedir.
@MainActor
@Observable
final class FileSettingsStore {
    var errorMessage: String?
    @ObservationIgnored var onChange: (() -> Void)?
    private(set) var all: [String: FileSettings] = [:]
    @ObservationIgnored private let file: URL

    init(directory: URL = .applicationSupportDirectory) {
        file = directory.appending(path: "dosya-ayarlari.json")
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
        do {
            all = try JSONDecoder().decode([String: FileSettings].self, from: Data(contentsOf: file))
        } catch {
            // Okunamayan dosyanın üzerine yazılmaz, kenara konur.
            let backup = directory.appending(path: "dosya-ayarlari-bozuk.json")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: file, to: backup)
            errorMessage = "Dosyalara özel ayarlar okunamadı. Dosyalar şimdilik genel ayarları kullanacak."
            NSLog("FePlay: dosyalara özel ayarlar okunamadı: %@", String(describing: error))
        }
    }

    func settings(for fingerprint: String) -> FileSettings { all[fingerprint] ?? FileSettings() }
    func hasOwn(_ fingerprint: String) -> Bool { all[fingerprint] != nil }

    func update(_ fingerprint: String, _ change: (inout FileSettings) -> Void) {
        var settings = settings(for: fingerprint)
        change(&settings)
        let new = settings.isEmpty ? nil : settings
        guard new != all[fingerprint] else { return }
        all[fingerprint] = new
        persist()
    }

    /// Dosya bütün ayarlarda genel ayarı izler.
    func reset(_ fingerprint: String) { update(fingerprint) { $0 = FileSettings() } }

    /// Genel ayarlarda olduğu gibi yedekteki geçerli olur; yedekte bulunmayan dosyalarınki değişmez.
    func merge(_ others: [String: FileSettings]) {
        let merged = all.merging(others.filter { !$0.value.isEmpty }) { $1 }
        guard merged != all else { return }
        all = merged
        persist()
    }

    private func persist() {
        defer { onChange?() }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(all).write(to: file, options: .atomic)
        } catch {
            errorMessage = "Dosyaya özel ayarlar kaydedilemedi. \(error.localizedDescription)"
        }
    }
}
