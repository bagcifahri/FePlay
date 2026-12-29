import Foundation
import Observation

/// Seslerin gerçekte ne kadar hızlı okuduğu. Okudukça ölçülür; kalan süre ve dakikadaki sözcük sayısı buna göre hesaplanır.
@MainActor
@Observable
final class ReadingPace {
    nonisolated static let key = "okuma-temposu"
    /// Kitap bilinmediğinde bir sözcüğün, ardındaki boşlukla birlikte ortalama uzunluğu.
    private static let wordLength = 7.0
    /// Ölçüm, son okunan bu kadar harfe göre yavaşça değişir.
    private static let memory = 3000.0

    private struct Entry: Codable {
        /// 1 kat hızda saniyede okunan harf.
        var speed: Double
        /// Ölçüme giren harf sayısı.
        var characters: Double
    }

    /// Ekrandaki süreler buna göre hesaplanır. Küçük oynamalarda değişmez; yoksa kalan süre durmadan zıplardı.
    private var shown: [String: Double] = [:]
    @ObservationIgnored private var measured: [String: Entry]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        measured = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
        shown = measured.mapValues(\.speed)
    }

    /// 1 kat hızda saniyede okunan harf.
    func speed(voice: String?, language: String?) -> Double {
        shown[Self.name(voice, language)] ?? Self.standard(language)
    }

    /// `seconds`: bu harflerin 1 kat hızda süreceği zaman.
    func learn(characters: Int, seconds: Double, voice: String?, language: String?) {
        let characters = Double(characters)
        // Uygulama uyutulduysa ya da ses takıldıysa ölçüm yanlıştır.
        guard seconds > 0, (3...60).contains(characters / seconds) else { return }
        let name = Self.name(voice, language)
        let old = measured[name] ?? Entry(speed: Self.standard(language), characters: 0)
        let weight = min(Self.memory, 300 + old.characters)
        let new = Entry(
            speed: (weight + characters) / (weight / old.speed + seconds),
            characters: min(Self.memory, old.characters + characters)
        )
        measured[name] = new
        if abs(new.speed / speed(voice: voice, language: language) - 1) > 0.03 { shown[name] = new.speed }
        defaults.set(try? JSONEncoder().encode(measured), forKey: Self.key)
    }

    /// Kitabın sabit hızla hesaplanan bir saniyesi (`Book.charactersPerSecond`) gerçekte kaç saniye sürer?
    /// `pause`: cümleler arasındaki ek sessizlik.
    func timeScale(rate: Float, pause: Double, voice: String?, book: Book?) -> Double {
        let sentencesPerCharacter = book.map { Double($0.sentences.count) / Double($0.length) } ?? 1 / 80
        let secondsPerCharacter = 1 / (speed(voice: voice, language: book?.language) * Double(rate)) + pause * sentencesPerCharacter
        return secondsPerCharacter * Book.charactersPerSecond
    }

    /// Beşe yuvarlanır; daha kesinmiş gibi görünmesin.
    func wordsPerMinute(at rate: Float, voice: String?, book: Book?) -> Int {
        let wordLength = book.map { Double($0.length) / Double($0.wordCount) } ?? Self.wordLength
        return Int((speed(voice: voice, language: book?.language) * Double(rate) * 60 / wordLength / 5).rounded()) * 5
    }

    private static func standard(_ language: String?) -> Double { code(language) == "en" ? 18.8 : 13.5 }

    /// Ses seçilmediyse kitabın dilinin sesi okur.
    private static func name(_ voice: String?, _ language: String?) -> String { voice ?? "dil-\(code(language))" }

    private static func code(_ language: String?) -> String {
        language ?? Locale.current.language.languageCode?.identifier ?? "tr"
    }
}
