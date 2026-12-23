import SwiftUI

struct ShareView: View {
    let model: ShareModel
    let onCancel: () -> Void
    let onDone: () -> Void

    @AccessibilityFocusState private var resultFocused: Bool

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
                .navigationTitle("FePlay")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if isWorking {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Vazgeç", action: onCancel)
                        }
                    } else {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Bitti", action: onDone)
                        }
                    }
                }
        }
        .accessibilityAction(.escape) { isWorking ? onCancel() : onDone() }
        .onChange(of: isWorking) {
            // Sonuç, VoiceOver odağı oraya taşınarak okunur; ayrıca duyuru yapılmaz.
            resultFocused = true
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case let .working(current, total):
            let title = total > 1 ? "FePlay'e ekleniyor: \(current) / \(total)" : "FePlay'e ekleniyor"
            if let progress = model.progress {
                VStack(spacing: 16) {
                    Text(title).font(.headline).accessibilityHidden(true)
                    ProgressView(progress).labelsHidden().accessibilityLabel(title)
                }
            } else {
                ProgressView(title)
            }
        case let .finished(added, failed):
            result(
                title: Self.title(added: added),
                detail: Self.detail(added: added, failed: failed),
                symbol: added > 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
            )
        case .storageUnavailable:
            result(
                title: "Dosya eklenemedi",
                detail: "FePlay'in paylaşım alanına ulaşılamadı. Uygulamayı SideStore ile yeniden kurup eklentileri koru seçeneğini kullan.",
                symbol: "exclamationmark.triangle.fill"
            )
        }
    }

    private func result(title: String, detail: String, symbol: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 56))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(title).font(.title2.bold())
            Text(detail)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityFocused($resultFocused)
    }

    private var isWorking: Bool {
        if case .working = model.phase { true } else { false }
    }

    private static func title(added: Int) -> String {
        switch added {
        case 0: "Dosya eklenemedi"
        case 1: "Dosya eklendi"
        default: "\(added) dosya eklendi"
        }
    }

    private static func detail(added: Int, failed: Int) -> String {
        if added == 0 { return "Bu dosya okunamadı veya ses ya da video değil." }
        let location = "FePlay'i açtığında Gelenler bölümünde bulabilirsin."
        return failed == 0 ? location : "\(failed) dosya eklenemedi. \(location)"
    }
}
