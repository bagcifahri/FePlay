import SwiftUI

/// Sekmeler ile her sekmede ortak olanlar: tam ekran oynatıcı, hata uyarısı, iki parmakla çift dokunma.
struct RootView: View {
    nonisolated static let screenKey = "sekme"

    enum Screen: String { case saved, recents, playlists, settings }

    @Bindable var model: AppModel

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(RootView.screenKey) private var screen = Screen.saved

    var body: some View {
        TabView(selection: $screen) {
            Tab("Kaydedilenler", systemImage: "books.vertical", value: Screen.saved) { SavedView(model: model) }
            Tab("Son Açılanlar", systemImage: "clock", value: Screen.recents) { RecentsView(model: model) }
            Tab("Listeler", systemImage: "music.note.list", value: Screen.playlists) { PlaylistsView(model: model) }
            Tab("Ayarlar", systemImage: "gearshape", value: Screen.settings) { SettingsView(model: model) }
        }
        // Aktarım uzun sürebilir; bittiğinde kullanıcı başka bir sekmede olabilir.
        .alert(model.voiceDream.message?.title ?? "", isPresented: isShowingImport) {
            Button("Tamam") {}
        } message: {
            Text(model.voiceDream.message?.detail ?? "")
        }
        .accessibilityAction(.magicTap) { model.player.toggle() }
        .fullScreenCover(isPresented: Bindable(model.player).isPresented) {
            PlayerView(player: model.player, library: model.library, onDelete: { model.deleteFromPlayer($0) })
        }
        // Oynatıcı açıkken hatayı oynatıcının kendisi gösterir.
        .errorAlert($model.errorMessage, isEnabled: !model.player.isPresented)
        .onChange(of: scenePhase, initial: true) {
            switch scenePhase {
            case .active: model.receiveShared()
            case .background:
                model.player.savePosition()
                model.lock.close()
            default: break
            }
        }
        .onChange(of: model.shareTargets, initial: true) { model.publishShareTargets() }
        .onOpenURL { model.openIncoming($0) }
        .task { await model.library.loadMissingDurations() }
        // En dışta: oynatıcıdan açılan pencereler de aynı rengi alır.
        .tint(model.settings.accent.color)
        .environment(\.accent, model.settings.accent.color)
    }

    private var isShowingImport: Binding<Bool> {
        Binding(
            get: { model.voiceDream.message != nil && !model.player.isPresented },
            set: { if !$0 { model.voiceDream.message = nil } }
        )
    }
}

extension View {
    func errorAlert(_ message: Binding<String?>, isEnabled: Bool = true) -> some View {
        let isPresented = Binding(
            get: { isEnabled && message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )
        return alert("Bir sorun oluştu", isPresented: isPresented) {
            Button("Tamam") {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
