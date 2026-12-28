import AVFoundation
import SwiftUI

/// Okuma sesini seçme. Seçilen ses kısa bir örnek okur.
struct VoicePicker: View {
    static let title = "Okuma sesi"

    let editor: SettingsEditor

    @State private var groups: [Voices.Group] = []
    @State private var preview = VoicePreview()

    var body: some View {
        let general = editor.generalChoice(\.bookVoice)
        let isGeneral = general?.isUsed == true
        let selected = editor.values.bookVoice
        List {
            Section {
                if let general {
                    CheckRow(title: "Genel ayar: \(Self.label(general.value))", isSelected: isGeneral) { general.use() }
                }
                CheckRow(title: Self.label(nil), isSelected: selected == nil && !isGeneral) { editor.set(\.bookVoice, to: nil) }
            } footer: {
                Text("Otomatik, her kitabı kendi dilinin en iyi sesiyle okur. iPhone'a yeni ses indirdiğinde burada görünür. Siri'nin sesleri diğer uygulamalara kapalıdır.")
                    .foregroundStyle(Color.primary)
            }
            if groups.isEmpty { ProgressView("Sesler hazırlanıyor") }
            ForEach(groups) { group in
                Section {
                    ForEach(group.voices) { voice in
                        CheckRow(title: voice.name, isSelected: selected == voice.id && !isGeneral) {
                            editor.set(\.bookVoice, to: voice.id)
                            preview.play(voice)
                        }
                    }
                } header: {
                    Text(group.title).foregroundStyle(Color.primary).textCase(nil)
                }
            }
        }
        .navigationTitle(Self.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { groups = await Task.detached { Voices.groups() }.value }
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)) { _ in
            Task { groups = await Task.detached { Voices.groups() }.value }
        }
        .onDisappear { preview.stop() }
    }

    static func label(_ identifier: String?) -> String {
        guard let identifier else { return "Otomatik" }
        return Voices.name(of: identifier) ?? "Seçilen ses telefonda yok, otomatik kullanılıyor"
    }
}

@MainActor
private final class VoicePreview {
    private let synthesizer = AVSpeechSynthesizer()
    private var task: Task<Void, Never>?

    init() {
        // Örnek, çalan dosyanın ses oturumuna dokunmaz.
        synthesizer.usesApplicationAudioSession = false
    }

    func play(_ voice: Voice) {
        stop()
        // O sırada okunan kitap yeni sese zaten geçer.
        guard !SystemSpeaker.isReading else { return }
        task = Task {
            // VoiceOver önce satırın seçildiğini söylesin.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            let utterance = AVSpeechUtterance(string: Self.sample(voice))
            utterance.voice = AVSpeechSynthesisVoice(identifier: voice.id)
            synthesizer.speak(utterance)
        }
    }

    func stop() {
        task?.cancel()
        synthesizer.stopSpeaking(at: .immediate)
    }

    private static func sample(_ voice: Voice) -> String {
        let name = String(voice.name.prefix { $0 != "(" })
        switch voice.language.prefix(2) {
        case "tr": return "Merhaba, ben \(name). Kitaplarını sana ben okuyabilirim."
        case "en": return "Hello, I'm \(name). I can read your books to you."
        default: return name
        }
    }
}
