import SwiftUI

struct ShareView: View {
    let model: ShareModel
    let onCancel: () -> Void
    let onDone: () -> Void
    /// Uygulamayı açıp dosyaları çalar; uygulama açılamazsa `false`.
    let onPlay: () async -> Bool

    @AccessibilityFocusState private var resultFocused: Bool
    @State private var couldNotOpen = false

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .alert("FePlay açılamadı", isPresented: $couldNotOpen) {
            Button("Tamam") {}
        } message: {
            Text(model.destination.isEmpty
                ? "FePlay'i kendin aç. Dosya Kaydedilenler'e eklenecek."
                : "FePlay'i kendin aç. Dosya seçtiğin yere eklenecek.")
        }
        .alert("Seçim kaydedilemedi", isPresented: Bindable(model).couldNotSaveChoice) {
            Button("Tamam") {}
        } message: {
            Text("iPhone'da yeterli boş yer olmayabilir. Dosyayı FePlay'de kendin taşıyabilirsin.")
        }
        .onChange(of: isWorking) {
            // Sonuç, VoiceOver odağı oraya taşınarak okunur; ayrıca duyuru yapılmaz.
            resultFocused = true
        }
        // iOS, uygulamanın rengini eklentiye her zaman vermiyor; o zaman beyaz yazı mavi zeminde kalıyor.
        .tint(Accent.purple.color)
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
                .padding()
            } else {
                ProgressView(title)
            }
        case let .finished(summary):
            ScrollView { finished(summary).padding() }
                .defaultScrollAnchor(.center, for: .alignment)
                .scrollBounceBehavior(.basedOnSize)
        case .storageUnavailable:
            result(
                title: "Dosya eklenemedi",
                detail: "FePlay'in paylaşım alanına ulaşılamadı. FePlay'i AltStore ile yeniden kur ve eklentileri koru.",
                symbol: "exclamationmark.triangle.fill"
            )
            .padding()
        }
    }

    private func finished(_ summary: ShareModel.Summary) -> some View {
        VStack(spacing: 24) {
            result(
                title: ShareText.title(summary),
                detail: ShareText.detail(
                    summary, folder: model.chosenFolder?.name, playlists: model.chosenPlaylists.map(\.name)
                ),
                symbol: summary.added + summary.existing > 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
            )
            if summary.added + summary.existing > 0 {
                Button { Task { couldNotOpen = await !onPlay() } } label: {
                    Label("Şimdi Oynat", systemImage: "play.fill")
                        .font(.headline)
                        .padding(.horizontal, 8)
                        // Koyu görünümde düğmenin rengi açıktır; yazı da ona göre koyulaşır.
                        .foregroundStyle(Color(.systemBackground))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                if !model.targets.isEmpty { ShareTargetRows(model: model) }
            }
            if !summary.failures.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(summary.failures.enumerated()), id: \.offset) { _, failure in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(failure.name).font(.headline)
                            Text(ShareText.reason(failure.reason)).font(.subheadline)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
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
}
