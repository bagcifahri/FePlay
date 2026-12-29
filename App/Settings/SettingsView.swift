import SwiftUI

struct SettingsView: View {
    let model: AppModel

    @Bindable private var settings: AppSettings
    @State private var isConfirmingReset = false

    init(model: AppModel) {
        self.model = model
        _settings = Bindable(model.settings)
    }

    var body: some View {
        NavigationStack {
            List {
                PlaybackSettings(editor: SettingsEditor(general: settings), pace: model.player.pace)
                Section {
                    ChoiceRow(title: "Tema", selection: $settings.values.theme, options: Theme.allCases, label: \.title)
                    ChoiceRow(
                        title: "Vurgu rengi", selection: $settings.values.accent,
                        options: Accent.allCases, label: \.title, swatch: { $0.color }
                    )
                } header: { header("Görünüm") }
                StorageSection(model: model)
                BackupSection(manager: model.backup) { await model.authorizeBackup() }
                VoiceDreamSection(importer: model.voiceDream)
                Section {
                    Button("Varsayılan Ayarlara Dön") { isConfirmingReset = true }
                        .disabled(settings.values == SettingsValues())
                }
                aboutSection
            }
            .navigationTitle("Ayarlar")
            .safeAreaInset(edge: .bottom) { MiniPlayer(player: model.player) }
            .alert("Bütün ayarlar varsayılana dönsün mü?", isPresented: $isConfirmingReset) {
                Button("Varsayılana Dön", role: .destructive) { settings.values = SettingsValues() }
                Button("Vazgeç", role: .cancel) {}
            } message: {
                Text("Dosyaların, yer işaretlerin ve dosyalara özel ayarların etkilenmez.")
            }
        }
    }

    // MARK: Bölümler

    private var aboutSection: some View {
        Section {
            StatusRow(
                title: "Paylaşım alanı",
                value: model.inbox.inbox == nil ? "Ulaşılamıyor. FePlay'i AltStore ile yeniden kur ve eklentileri koru." : "Çalışıyor"
            )
            StatusRow(title: "Sürüm", value: Self.version)
            Link("VLCKit'in kaynak kodu", destination: URL(string: "https://code.videolan.org/videolan/VLCKit")!)
        } header: { header("Hakkında") } footer: {
            footer("MKV, AVI, WebM, OGG ve WMA gibi türler VideoLAN'ın VLCKit kitaplığıyla oynatılır. VLCKit, GNU LGPL 2.1 lisanslı özgür yazılımdır.")
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    // MARK: Yardımcılar

    private func header(_ title: String) -> some View { Text(title).foregroundStyle(Color.primary) }
    private func footer(_ text: String) -> some View { Text(text).foregroundStyle(Color.primary) }
}

/// Kullanılan alan ve geçici dosyalar.
private struct StorageSection: View {
    let model: AppModel

    @Bindable private var settings: AppSettings
    @State private var usage: StorageUsage?
    @State private var isConfirming = false

    init(model: AppModel) {
        self.model = model
        _settings = Bindable(model.settings)
    }

    var body: some View {
        Section {
            // Bölümün kendisine eklenen iş ve uyarılar her satır için ayrı ayrı çalışırdı.
            StatusRow(title: "Kaydedilenler", value: text(usage?.saved))
                .task { usage = await model.storageUsage() }
            StatusRow(title: "Geçici dosyalar", value: text(usage?.temporary))
            ChoiceRow(title: "Geçici dosyaları sil", selection: $settings.values.temporaryDays, options: [1, 7, 30]) {
                "\($0) gün sonra"
            }
            Button("Geçici Dosyaları Şimdi Sil") { isConfirming = true }
                .disabled((usage?.temporary ?? 0) == 0)
                .alert("Geçici dosyalar silinsin mi?", isPresented: $isConfirming) {
                    Button("Sil", role: .destructive) {
                        Task {
                            model.clearTemporaryCopies()
                            usage = await model.storageUsage()
                            Announcer.say("Geçici dosyalar silindi")
                        }
                    }
                    Button("Vazgeç", role: .cancel) {}
                } message: {
                    Text("Bunlar Son Açılanlar'dan bir daha açılamaz. Kaydedilenler etkilenmez. O an çalınan sıra silinmez.")
                }
        } header: {
            Text("Depolama").foregroundStyle(Color.primary)
        } footer: {
            Text("Geçici dosyalar, Fotoğraflar'dan açtığın videolar ile bazı uygulamaların gönderdiği kopyalardır.")
                .foregroundStyle(Color.primary)
        }
    }

    private func text(_ bytes: Int64?) -> String {
        bytes.map { $0 == 0 ? "Boş" : $0.formatted(.byteCount(style: .file)) } ?? "Hesaplanıyor"
    }
}

/// Ad ve değeri her yazı boyutunda alt alta gösterir; VoiceOver tek öğe olarak okur.
struct StatusRow: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(value).font(.subheadline)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
