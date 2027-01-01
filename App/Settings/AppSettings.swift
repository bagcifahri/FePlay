import Foundation
import Observation
import SwiftUI

/// Önceki ve Sonraki düğmelerinin yapabileceği işler.
enum NavigationRole: String, Codable {
    case file, bookmark, skip, longSkip

    var title: String {
        switch self {
        case .file: "Dosya değiştir"
        case .bookmark: "Yer işaretine git"
        case .skip: "Sar"
        case .longSkip: "Uzun atla"
        }
    }
}

enum EndAction: String, Codable, CaseIterable {
    case next, repeatAll, stop, repeatFile

    var title: String {
        switch self {
        case .next: "Sonraki dosyaya geç"
        case .repeatAll: "Sonrakine geç, liste bitince başa dön"
        case .stop: "Dur"
        case .repeatFile: "Aynı dosyayı tekrarla"
        }
    }
}

enum ResumeMode: String, Codable, CaseIterable {
    case always, longOnly, never

    var title: String {
        switch self {
        case .always: "Her zaman"
        case .longOnly: "Yalnızca 5 dakikadan uzun dosyalarda"
        case .never: "Hiçbir zaman"
        }
    }
}

enum AnnouncementLevel: String, Codable, CaseIterable {
    case all, important, none

    var title: String {
        switch self {
        case .all: "Hepsi"
        case .important: "Yalnızca önemli olanlar"
        case .none: "Kapalı"
        }
    }
}

enum Theme: String, Codable, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: "Telefonla aynı"
        case .light: "Açık"
        case .dark: "Koyu"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct SettingsValues: Codable, Equatable {
    // Tersi yazmıyorsa süreler saniyedir.
    var skipForward = 15
    var skipBackward = 15
    var longSkip = 60
    var buttonRole = NavigationRole.file
    /// Önceki düğmesi dosyanın ortasındayken önce başa döner.
    var previousRestarts = true
    var showsSkipOnLockScreen = true
    var remoteRole = NavigationRole.file
    /// Yeni açılan ses ve videoların hızı. `nil`: son seçilen hız sürer. Dosyaya özel ayarlarda kitabın hızı da budur.
    var fixedRate: Float?
    /// Hızın yüzde kaç kat arttığı.
    var rateStep = 25
    var endAction = EndAction.next
    var resume = ResumeMode.longOnly
    var resumeRewind = 0
    var playsVideoInBackground = true
    /// Uygulamadan çıkınca video küçük pencerede sürer.
    var startsPictureInPicture = false
    var announcements = AnnouncementLevel.all
    /// 0: dosyanın uzunluğuna göre.
    var scrubberStep = 0
    var hasHaptics = false
    var theme = Theme.system
    var accent = Accent.purple
    var equalizer = EqualizerSettings()
    /// Kendi hızı seçilmemiş kitapların hızı.
    var bookRate: Float = 1
    /// Kitapları okuyan sesin kimliği. `nil`: kitabın diline göre en iyisi.
    var bookVoice: String?
    /// Kitapta cümleler arasındaki ek sessizlik, milisaniye.
    var sentencePause = 0
    /// Duraklatılan kitap, kalınan cümlenin başından sürer.
    var resumesAtSentenceStart = true
    var bookStep = BookStep.sentence
    /// PDF'in kendi yazısı yerine sayfalarının resmi okunur; kötü taranmış belgelerin gizli yazısı bozuk olabilir.
    var readsPageImages = false
    var temporaryDays = 7
}

/// Kullanıcının ayarları. Her değişiklik hemen kaydedilir ve `onChange` ile bildirilir.
@MainActor
@Observable
@dynamicMemberLookup
final class AppSettings {
    nonisolated static let key = "ayarlar"

    var values: SettingsValues {
        didSet {
            guard values != oldValue else { return }
            defaults.set(data, forKey: Self.key)
            onChange?()
        }
    }

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        values = Self.values(from: defaults.data(forKey: Self.key))
    }

    /// Kaydedilen ve yedeklenen biçim.
    var data: Data { (try? JSONEncoder().encode(values)) ?? Data() }

    subscript<Value>(dynamicMember path: KeyPath<SettingsValues, Value>) -> Value { values[keyPath: path] }

    /// Eski sürümün kaydında yeni ayarlar bulunmaz; onlar varsayılan değerini alır.
    nonisolated static func values(from data: Data?) -> SettingsValues {
        let standard = SettingsValues()
        guard
            let data,
            let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let encoded = try? JSONEncoder().encode(standard),
            let base = (try? JSONSerialization.jsonObject(with: encoded)) as? [String: Any],
            let merged = try? JSONSerialization.data(withJSONObject: base.merging(saved) { $1 })
        else { return standard }
        return (try? JSONDecoder().decode(SettingsValues.self, from: merged)) ?? standard
    }
}

extension SettingsValues {
    /// Hız menüsündeki seçenekler. O anki hız listede yoksa eklenir.
    func rates(including current: Float, isBook: Bool = false) -> [Float] {
        let slow = [25, 50, 75, 100, 125, 150, 175, 200]
        let percents = rateStep == 25
            ? slow + (isBook ? [225, 250, 275, 300, 325, 350, 375, 400, 450, 500, 550, 600] : [250, 300])
            : [25] + stride(from: 30, through: isBook ? 600 : 300, by: max(1, rateStep))
        let rates = percents.map { Float($0) / 100 }
        return rates.contains(current) ? rates : (rates + [current]).sorted()
    }
}
