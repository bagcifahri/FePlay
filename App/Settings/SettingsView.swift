import SwiftUI

struct SettingsView: View {
    let model: AppModel

    private static let skips = [5, 10, 15, 30, 45, 60]
    private static let longSkips = [60, 120, 300, 600]

    @Bindable private var settings: AppSettings
    @State private var isConfirmingReset = false

    init(model: AppModel) {
        self.model = model
        _settings = Bindable(model.settings)
    }

    var body: some View {
        NavigationStack {
            List {
                skipSection
                buttonSection
                remoteSection
                playbackSection
                accessibilitySection
                Section {
                    ChoiceRow(title: "Tema", selection: $settings.values.theme, options: Theme.allCases, label: \.title)
                    ChoiceRow(
                        title: "Vurgu rengi", selection: $settings.values.accent,
                        options: Accent.allCases, label: \.title, swatch: { $0.color }
                    )
                } header: { header("Görünüm") }
                StorageSection(model: model)
                BackupSection(manager: model.backup)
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
                Text("Dosyaların ve yer işaretlerin etkilenmez.")
            }
        }
    }

    // MARK: Bölümler

    private var aboutSection: some View {
        Section {
            StatusRow(title: "Paylaşım alanı", value: model.inbox.inbox == nil ? "Ulaşılamıyor" : "Çalışıyor")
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

    private var skipSection: some View {
        Section {
            duration("İleri sarma süresi", $settings.values.skipForward, options: Self.skips)
            duration("Geri sarma süresi", $settings.values.skipBackward, options: Self.skips)
        } header: { header("Sarma") }
    }

    private var buttonSection: some View {
        Section {
            ChoiceRow(
                title: "Önceki ve Sonraki ne yapsın?", selection: $settings.values.buttonRole,
                options: [.file, .bookmark, .longSkip], label: \.title
            )
            if settings.buttonRole == .longSkip {
                duration("Uzun atlama süresi", $settings.values.longSkip, options: Self.longSkips)
            }
            if settings.buttonRole == .file || settings.remoteRole == .file {
                Toggle("Önceki, dosyanın ortasındayken önce başa dönsün", isOn: $settings.values.previousRestarts)
            }
        } header: { header("Oynatıcı düğmeleri") }
    }

    private var remoteSection: some View {
        Section {
            Toggle("Kilit ekranında sarma düğmeleri", isOn: $settings.values.showsSkipOnLockScreen)
            ChoiceRow(
                title: "Kulaklıkta Önceki ve Sonraki ne yapsın?", selection: $settings.values.remoteRole,
                options: [.file, .bookmark, .skip], label: \.title
            )
        } header: { header("Kilit ekranı ve kulaklık") } footer: {
            footer("Çoğu kulaklıkta iki kez basmak Sonraki, üç kez basmak Önceki sayılır. Sarma düğmeleri kapalıyken kilit ekranında da Önceki ve Sonraki görünür.")
        }
    }

    private var playbackSection: some View {
        Section {
            ChoiceRow(title: "Yeni dosyanın hızı", selection: $settings.values.fixedRate, options: rateOptions) {
                $0.map(RateText.spoken) ?? "Son seçtiğim hız"
            }
            ChoiceRow(title: "Hız adımı", selection: $settings.values.rateStep, options: [25, 10, 5]) {
                RateText.spoken(Float($0) / 100)
            }
            ChoiceRow(title: "Dosya bitince", selection: $settings.values.endAction, options: EndAction.allCases, label: \.title)
            ChoiceRow(title: "Kaldığı yerden devam et", selection: $settings.values.resume, options: ResumeMode.allCases, label: \.title)
            ChoiceRow(title: "Duraklatmadan sonra geri sar", selection: $settings.values.resumeRewind, options: [0, 2, 5, 10]) {
                $0 == 0 ? "Kapalı" : TimeText.spoken(Double($0))
            }
            NavigationLink {
                EqualizerView(settings: settings)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ekolayzer").font(.headline)
                    Text(settings.equalizer.summary).font(.subheadline)
                }
                .foregroundStyle(Color.primary)
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
            Toggle("Arka planda videonun sesi sürsün", isOn: $settings.values.playsVideoInBackground)
            if VideoScreen.isSupported {
                Toggle("Uygulamadan çıkınca video küçük pencerede sürsün", isOn: $settings.values.startsPictureInPicture)
            }
        } header: { header("Oynatma") }
    }

    private var accessibilitySection: some View {
        Section {
            ChoiceRow(
                title: "VoiceOver duyuruları", selection: $settings.values.announcements,
                options: AnnouncementLevel.allCases, label: \.title
            )
            ChoiceRow(title: "Zaman çubuğunun adımı", selection: $settings.values.scrubberStep, options: [0, 5, 10, 30, 60, 300]) {
                $0 == 0 ? "Dosyanın uzunluğuna göre" : TimeText.spoken(Double($0))
            }
            Toggle("Oynatıcı düğmelerinde titreşim", isOn: $settings.values.hasHaptics)
        } header: { header("Erişilebilirlik") }
    }

    /// Sabit hız, hız adımı sonradan değişse de listede kalır.
    private var rateOptions: [Float?] { [nil] + settings.rates(including: settings.fixedRate ?? 1).map { Optional($0) } }

    // MARK: Yardımcılar

    private func duration(_ title: String, _ value: Binding<Int>, options: [Int]) -> some View {
        ChoiceRow(title: title, selection: value, options: options, label: { TimeText.spoken(Double($0)) }, custom: { $0 })
    }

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
            StatusRow(title: "Gelenler", value: text(usage?.inbox))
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
                    Text("Bunlar Son Açılanlar'dan bir daha açılamaz. Gelenler ve Kaydedilenler etkilenmez. O an çalınan sıra silinmez.")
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
private struct StatusRow: View {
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
