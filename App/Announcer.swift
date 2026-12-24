import SwiftUI

/// VoiceOver duyuruları.
@MainActor
enum Announcer {
    /// Kapanan bir menü ya da uyarı duyuruyu kesmesin diye biraz bekler.
    static func say(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            var message = AttributedString(text)
            message.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(message).post()
        }
    }
}
