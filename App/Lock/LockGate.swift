import SwiftUI

/// Kilitli klasör ya da listenin içeriğini, kilit açılana kadar göstermez.
struct LockGate<Content: View>: View {
    let model: AppModel
    let title: String
    let isLocked: Bool
    @ViewBuilder let content: () -> Content

    @Environment(\.scenePhase) private var scenePhase
    @State private var wasOpen = false

    var body: some View {
        if isLocked, !model.lock.isOpen {
            // Sonradan kapanan kilit kendiliğinden sorulmaz; ekran o sırada başka bir sekmede kalmış olabilir.
            LockedScreen(model: model, title: title, asksAtOnce: !wasOpen)
        } else {
            content()
                .onAppear { wasOpen = true }
                // Uygulama değiştiricideki küçük resimde de görünmesin.
                .overlay { if isLocked, scenePhase != .active { cover } }
        }
    }

    private var cover: some View {
        Image(systemName: "lock.fill")
            .font(.system(size: 56))
            .foregroundStyle(.tint)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemBackground))
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

private struct LockedScreen: View {
    let model: AppModel
    let title: String
    let asksAtOnce: Bool

    @State private var didAsk = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 12) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text("Kilitli").font(.title2.bold())
                    Text("İçindekileri görmek için kilidi aç.")
                }
                .multilineTextAlignment(.center)
                .accessibilityElement(children: .combine)
                Button { Task { await model.lock.open() } } label: {
                    Label("Kilidi Aç", systemImage: "lock.open.fill")
                        .font(.headline)
                        .padding(.horizontal, 8)
                        // Koyu görünümde düğmenin rengi açıktır; yazı da ona göre koyulaşır.
                        .foregroundStyle(Color(.systemBackground))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .frame(maxWidth: .infinity)
            .padding()
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle(title)
        .safeAreaInset(edge: .bottom) { MiniPlayer(player: model.player) }
        .onAppear {
            guard asksAtOnce, !didAsk else { return }
            didAsk = true
            Task { await model.lock.openAutomatically() }
        }
    }
}

/// Kilitlenebilen şeyler.
enum LockTarget {
    case folder(SavedFolder), playlist(Playlist)

    var isLocked: Bool {
        switch self {
        case let .folder(folder): folder.isLocked
        case let .playlist(playlist): playlist.isLocked
        }
    }

    var name: String {
        switch self {
        case let .folder(folder): folder.name
        case let .playlist(playlist): playlist.name
        }
    }

    var question: String {
        switch self {
        case .folder: "Klasör kilitlensin mi?"
        case .playlist: "Liste kilitlensin mi?"
        }
    }

    @MainActor var explanation: String {
        let start = "\(name) açılırken \(ContentLock.method) istenecek. FePlay'den çıkınca ya da Şimdi Kilitle eylemini seçince yeniden kilitlenir."
        return switch self {
        case .folder: "\(start) İçindeki dosyalar aramada ve çalma listelerinde de gizlenir."
        case .playlist: "\(start) Listedeki dosyalar Kaydedilenler'de görünmeye devam eder; onları da gizlemek için kilitli bir klasöre taşı."
        }
    }
}

/// Klasör ve liste satırlarının kilit eylemleri: "Kilitle" ya da "Şimdi Kilitle" (kilit açıkken) ve "Kilidi Kaldır".
/// İlk kez kilitlemeden önce `onLock` ile sorulur.
struct LockButton: View {
    let model: AppModel
    let target: LockTarget
    let onLock: () -> Void

    var body: some View {
        if target.isLocked {
            if model.lock.isOpen {
                Button("Şimdi Kilitle", systemImage: "lock") { model.lockNow(target) }
            }
            Button("Kilidi Kaldır", systemImage: "lock.open") { model.setLocked(false, target) }
        } else {
            Button("Kilitle", systemImage: "lock", action: onLock)
        }
    }
}

extension View {
    func lockAlert(_ target: Binding<LockTarget?>, model: AppModel) -> some View {
        let isPresented = Binding(get: { target.wrappedValue != nil }, set: { if !$0 { target.wrappedValue = nil } })
        return alert(target.wrappedValue?.question ?? "", isPresented: isPresented, presenting: target.wrappedValue) { target in
            Button("Kilitle") { model.setLocked(true, target) }
            Button("Vazgeç", role: .cancel) {}
        } message: { target in
            Text(target.explanation)
        }
    }
}
