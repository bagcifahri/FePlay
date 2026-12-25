import SwiftUI

/// Liste satırının eylemleri: parmakla kaydırınca çıkan düğmeler ve VoiceOver'ın Eylemler listesi.
extension View {
    /// `others` yalnızca VoiceOver ve benzeri araçlar içindir; ekranda başka bir yoldan da sunulmalıdır.
    func rowActions<Leading: View, Trailing: View, Others: View>(
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder others: () -> Others
    ) -> some View {
        modifier(RowActions(leading: leading(), trailing: trailing(), others: others()))
    }

    func rowActions<Leading: View, Trailing: View>(
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        modifier(RowActions(leading: leading(), trailing: trailing(), others: EmptyView()))
    }

    func rowActions<Trailing: View, Others: View>(
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder others: () -> Others
    ) -> some View {
        modifier(RowActions(leading: EmptyView(), trailing: trailing(), others: others()))
    }
}

/// iOS, kaydırma düğmelerini VoiceOver'a iki kez sunuyor. Bu yüzden VoiceOver açıkken kaydırma düğmeleri
/// kaldırılır ve aynı işler, bir kez geçsin diye, doğrudan eylem olarak eklenir.
private struct RowActions<Leading: View, Trailing: View, Others: View>: ViewModifier {
    let leading: Leading
    let trailing: Trailing
    let others: Others

    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.accent) private var accent

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .leading) {
                if !isVoiceOverOn { leading.tint(accent) }
            }
            .swipeActions(edge: .trailing) {
                if !isVoiceOverOn { trailing.tint(.red) }
            }
            .accessibilityActions {
                others
                if isVoiceOverOn {
                    leading
                    trailing
                }
            }
    }
}
