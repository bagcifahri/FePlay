import AVFoundation

/// Telefondaki bir okuma sesi.
struct Voice: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let language: String

    init(_ voice: AVSpeechSynthesisVoice) {
        id = voice.identifier
        language = voice.language
        // iOS, indirilen iyi seslerin adına niteliğini çoğu zaman kendisi ekler.
        let quality = switch voice.quality {
        case .premium: " (üstün nitelikli)"
        case .enhanced: " (gelişmiş)"
        default: ""
        }
        name = voice.name.contains("(") ? voice.name : voice.name + quality
    }
}

enum Voices {
    struct Group: Identifiable, Sendable {
        let language: String
        let title: String
        let voices: [Voice]

        var id: String { language }
    }

    /// Dile göre gruplanmış sesler. Türkçe ve telefonun dili başta, gerisi ada göre.
    static func groups() -> [Group] {
        let locale = Locale.current
        let own = locale.language.languageCode?.identifier ?? "tr"
        func rank(_ language: String) -> Int { language.hasPrefix("tr") ? 0 : language.hasPrefix(own) ? 1 : 2 }
        return Dictionary(grouping: AVSpeechSynthesisVoice.speechVoices(), by: \.language)
            .map { language, voices in
                Group(
                    language: language, title: locale.localizedString(forIdentifier: language) ?? language,
                    voices: voices.sorted {
                        $0.quality == $1.quality
                            ? $0.name.localizedStandardCompare($1.name) == .orderedAscending
                            : $0.quality.rawValue > $1.quality.rawValue
                    }.map(Voice.init)
                )
            }
            .sorted {
                rank($0.language) == rank($1.language)
                    ? $0.title.localizedStandardCompare($1.title) == .orderedAscending
                    : rank($0.language) < rank($1.language)
            }
    }

    /// Dilin en iyi sesi. Eğlence sesleri ve eski robot sesleri kendiliğinden seçilmez.
    static func best(for language: String?) -> AVSpeechSynthesisVoice? {
        let language = language ?? Locale.current.language.languageCode?.identifier ?? "tr"
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
            ($0.language == language || $0.language.hasPrefix("\(language)-"))
                && !$0.voiceTraits.contains(.isNoveltyVoice) && !$0.identifier.contains("eloquence")
        }
        guard let best = voices.max(by: { $0.quality.rawValue < $1.quality.rawValue }) else {
            return AVSpeechSynthesisVoice(language: language)
        }
        // Aynı nitelikteki sesler arasında iOS'un o dil için seçtiği önceliklidir.
        let region = Locale.current.region.map { "\(language)-\($0.identifier)" }
        let standard = AVSpeechSynthesisVoice(language: voices.contains { $0.language == region } ? region : best.language)
        return standard.map { $0.quality.rawValue >= best.quality.rawValue } == true ? standard : best
    }

    /// Kayıtlı kimliğin adı; ses telefonda yoksa `nil`.
    static func name(of identifier: String) -> String? { AVSpeechSynthesisVoice(identifier: identifier).map { Voice($0).name } }
}
