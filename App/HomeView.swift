import SwiftUI

struct HomeView: View {
    @Bindable var store: InboxStore

    @Environment(\.scenePhase) private var scenePhase
    @State private var itemToDelete: InboxItem?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if store.inbox == nil {
                        Text("Paylaşım alanına ulaşılamıyor. FePlay'i SideStore ile yeniden kurarken eklentileri koru.")
                    } else if store.items.isEmpty {
                        Text("Henüz dosya yok. Dosyalar veya Fotoğraflar'da bir ses ya da video seç, Paylaş'a dokun ve FePlay'i seç.")
                    } else {
                        ForEach(store.items) { item in
                            InboxRow(item: item)
                                .swipeActions {
                                    // Onay beklediği için .destructive değil; yoksa satır hemen kaybolur.
                                    Button("Sil", systemImage: "trash") { itemToDelete = item }
                                        .tint(.red)
                                }
                        }
                    }
                } header: {
                    header("Gelenler")
                }

                Section {
                    StatusRow(title: "Paylaşım alanı", value: store.inbox == nil ? "Ulaşılamıyor" : "Çalışıyor")
                    StatusRow(title: "Sürüm", value: Self.version)
                } header: {
                    header("Kurulum denetimi")
                }
            }
            .navigationTitle("FePlay")
            .refreshable { store.refresh() }
        }
        .onChange(of: scenePhase, initial: true) {
            // Dosyalar uygulama arka plandayken eklentiden gelir.
            if scenePhase == .active { store.refresh() }
        }
        .alert("Dosya silinsin mi?", isPresented: isConfirmingDelete, presenting: itemToDelete) { item in
            Button("Sil", role: .destructive) { store.delete(item) }
            Button("Vazgeç", role: .cancel) {}
        } message: { item in
            Text("\(item.name) FePlay'den silinecek. Özgün dosyan etkilenmez.")
        }
        .alert("Bir sorun oluştu", isPresented: isShowingError) {
            Button("Tamam") {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    /// Sistemin gri başlık rengi yeterli kontrastı vermiyor.
    private func header(_ title: String) -> some View {
        Text(title).foregroundStyle(Color.primary)
    }

    private var isConfirmingDelete: Binding<Bool> {
        Binding(get: { itemToDelete != nil }, set: { if !$0 { itemToDelete = nil } })
    }

    private var isShowingError: Binding<Bool> {
        Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}

/// Ad ve değeri yan yana, büyük yazıda alt alta gösterir; VoiceOver tek öğe olarak okur.
private struct StatusRow: View {
    let title: String
    let value: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title)
                Spacer(minLength: 16)
                Text(value)
            }
            VStack(alignment: .leading) {
                Text(title)
                Text(value)
            }
        }
        .font(.body)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}
