import SwiftUI

/// VoiceOver duyuruları.
@MainActor
enum Announcer {
    static var level = AnnouncementLevel.all

    /// Kapanan bir menü ya da uyarı duyuruyu kesmesin diye biraz bekler.
    /// `isDetail`: ekrandan da anlaşılabilen, "yalnızca önemli olanlar" seçilince söylenmeyen bilgi.
    static func say(_ text: String, isDetail: Bool = false) {
        guard UIAccessibility.isVoiceOverRunning, allows(isDetail: isDetail) else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            var message = AttributedString(text)
            message.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(message).post()
        }
    }

    static func allows(isDetail: Bool) -> Bool {
        switch level {
        case .all: true
        case .important: !isDetail
        case .none: false
        }
    }
}

/// Düğmelere basınca hissedilen kısa titreşim; ayarlardan açılır.
@MainActor
enum Haptics {
    static var isOn = false

    static func tap() {
        guard isOn else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}
