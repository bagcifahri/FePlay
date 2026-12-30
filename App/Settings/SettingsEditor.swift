import SwiftUI

/// Ayar satırlarının değiştirdiği yer: genel ayarlar ya da tek bir dosyanın kendi ayarları.
@MainActor
struct SettingsEditor {
    let general: AppSettings
    /// `nil` ise genel ayarlar değişir.
    var file: (store: FileSettingsStore, fingerprint: String)?

    /// Geçerli olan değerler.
    var values: SettingsValues {
        guard let file else { return general.values }
        return file.store.settings(for: file.fingerprint).applied(to: general.values)
    }

    func isOwn(_ path: PartialKeyPath<SettingsValues>) -> Bool {
        file.map { $0.store.settings(for: $0.fingerprint).contains(path) } ?? false
    }

    func set<Value>(_ path: WritableKeyPath<SettingsValues, Value>, to value: Value) {
        if let file {
            file.store.update(file.fingerprint) { $0.set(path, to: value) }
        } else {
            general.values[keyPath: path] = value
        }
    }

    /// Dosyanın ayarı yeniden genel ayarı izler.
    func useGeneral(_ path: PartialKeyPath<SettingsValues>) {
        guard let file else { return }
        file.store.update(file.fingerprint) { $0.remove(path) }
    }

    func binding<Value>(_ path: WritableKeyPath<SettingsValues, Value>) -> Binding<Value> {
        Binding(get: { values[keyPath: path] }, set: { set(path, to: $0) })
    }

    /// Dosyanın ayarlarında her seçeneğin başında duran "Genel ayar".
    func generalChoice<Value>(_ path: WritableKeyPath<SettingsValues, Value>) -> GeneralChoice<Value>? {
        guard file != nil else { return nil }
        return GeneralChoice(value: general.values[keyPath: path], isUsed: !isOwn(path)) { useGeneral(path) }
    }
}

struct GeneralChoice<Value> {
    let value: Value
    let isUsed: Bool
    let use: () -> Void

    /// Satırda seçili değerin yanında, onun nereden geldiği de söylenir.
    static func summary(_ text: (Value) -> String, of selection: Value, general: GeneralChoice?) -> String {
        guard let general else { return text(selection) }
        return general.isUsed ? "Genel ayar: \(text(general.value))" : "\(text(selection)), bu dosyaya özel"
    }
}

/// Oynatmayla ilgili bütün ayarlar. Ayarlar sekmesi de dosyaya özel ayarlar da bunu gösterir;
/// buraya eklenen yeni bir ayar ikisinde de görünür.
struct PlaybackSettings: View {
    let editor: SettingsEditor
    let pace: ReadingPace
    /// Dosyanın türü; yalnızca onunla ilgili ayarlar gösterilir. `nil`: hepsi.
    var kind: MediaItem.Kind?
    /// Ayarları açılan dosya, o an oynatıcıdaki kitapsa.
    var book: Book?

    private static let skips = [5, 10, 15, 30, 45, 60]
    private static let longSkips = [60, 120, 300, 600]

    private var values: SettingsValues { editor.values }
    private var isForFile: Bool { editor.file != nil }
    /// Genel ayarlarda da doğrudur; bilinen bir dosyaysa türüne bakılır.
    private var isPDF: Bool { editor.file.map { $0.fingerprint.lowercased().contains(".pdf|") } ?? true }
    private var showsVideo: Bool { kind == nil || kind == .video }
    private var showsBook: Bool { kind == nil || kind == .book }

    var body: some View {
        // Kitabın kendi ayarlarında en çok gereken, en üstte.
        if kind == .book { bookSection }
        skipSection
        buttonSection
        remoteSection
        playbackSection
        if kind == nil { bookSection }
        accessibilitySection
    }

    // MARK: Bölümler

    private var skipSection: some View {
        Section {
            duration("İleri sarma süresi", \.skipForward, Self.skips)
            duration("Geri sarma süresi", \.skipBackward, Self.skips)
        } header: { header("Sarma") }
    }

    private var buttonSection: some View {
        Section {
            choice("Önceki ve Sonraki ne yapsın?", \.buttonRole, [.file, .bookmark, .longSkip], label: \.title)
            if values.buttonRole == .longSkip {
                duration("Uzun atlama süresi", \.longSkip, Self.longSkips)
            }
            if values.buttonRole == .file || values.remoteRole == .file {
                toggle("Önceki, dosyanın ortasındayken önce başa dönsün", \.previousRestarts)
            }
        } header: { header("Oynatıcı düğmeleri") }
    }

    private var remoteSection: some View {
        Section {
            toggle("Kilit ekranında sarma düğmeleri", \.showsSkipOnLockScreen)
            choice("Kulaklıkta Önceki ve Sonraki ne yapsın?", \.remoteRole, [.file, .bookmark, .skip], label: \.title)
        } header: { header("Kilit ekranı ve kulaklık") } footer: {
            footer("Çoğu kulaklıkta iki kez basmak Sonraki, üç kez basmak Önceki sayılır. Sarma düğmeleri kapalıyken kilit ekranında da Önceki ve Sonraki görünür."
                + (showsBook ? " Kitapta Sar seçeneği, seçili dolaşma şekli kadar gider." : ""))
        }
    }

    private var playbackSection: some View {
        Section {
            // Kitabın hızı, kitap okuma bölümündedir.
            if kind != .book {
                choice(isForFile ? "Hız" : "Yeni ses veya videonun hızı", \.fixedRate, rateOptions) {
                    $0.map { RateText.spoken($0) } ?? "Son seçtiğim hız"
                }
            }
            choice("Hız adımı", \.rateStep, [25, 10, 5]) { RateText.spoken(Float($0) / 100) }
            choice("Dosya bitince", \.endAction, EndAction.allCases, label: \.title)
            choice("Kaldığı yerden devam et", \.resume, ResumeMode.allCases, label: \.title)
            choice("Duraklatmadan sonra geri sar", \.resumeRewind, [0, 2, 5, 10]) {
                $0 == 0 ? "Kapalı" : TimeText.spoken(Double($0))
            }
            // Kitap okuyan ses ekolayzerden geçirilemiyor.
            if kind != .book {
                NavigationLink {
                    EqualizerView(equalizer: editor.binding(\.equalizer)) {
                        if isForFile { OwnEqualizerToggle(editor: editor, note: "Aşağıda bir şey değiştirirsen kendiliğinden açılır.") }
                    }
                } label: {
                    linkLabel("Ekolayzer", GeneralChoice.summary(\.summary, of: values.equalizer, general: editor.generalChoice(\.equalizer)))
                }
            }
            if showsVideo {
                toggle("Arka planda videonun sesi sürsün", \.playsVideoInBackground)
                if VideoScreen.isSupported {
                    toggle("Uygulamadan çıkınca video küçük pencerede sürsün", \.startsPictureInPicture)
                }
            }
        } header: { header("Oynatma") }
    }

    private var bookSection: some View {
        Section {
            bookRate
            NavigationLink { VoicePicker(editor: editor) } label: {
                linkLabel(
                    VoicePicker.title,
                    GeneralChoice.summary(VoicePicker.label, of: values.bookVoice, general: editor.generalChoice(\.bookVoice))
                )
            }
            choice(
                "Cümleler arasında bekle", \.sentencePause,
                [0, 100, 250, 500, 750, 1000, 1500, 2000, 3000, 4000, 5000], label: Self.pauseText
            )
            toggle("Duraklattıktan sonra cümlenin başından sürsün", \.resumesAtSentenceStart)
            choice("Dolaşma şekli", \.bookStep, BookStep.allCases, label: \.title)
            if isPDF { toggle("PDF'lerde yazı sayfa resminden okunsun (OCR)", \.readsPageImages) }
        } header: { header("Kitap okuma") } footer: {
            footer("PDF, EPUB, Word ve metin belgeleri telefondaki seslerle okunur. "
                + (isForFile ? "" : "Standart hız, kendi hızını seçmediğin kitaplarda geçerlidir; kitap okurken seçtiğin hız yalnızca o kitapta kalır. ")
                + "Süreler okuma hızına göre hesaplanır; seçtiğin ses okudukça daha doğru olur."
                + (isPDF ? " Taranmış belgelerin yazısı her zaman sayfa resminden okunur. OCR'yi yalnızca bir PDF bozuk harflerle okunuyorsa aç; sayfalar baştan taranır ve yer işaretleri biraz kayabilir." : ""))
        }
    }

    /// Dosyanın ayarlarında kitabın kendi hızı, genel ayarlarda diğer kitapların hızı.
    private var bookRate: some View {
        let rate = editor.isOwn(\.fixedRate) ? values.fixedRate ?? values.bookRate : values.bookRate
        return ChoiceRow(
            title: isForFile ? "Okuma hızı" : "Standart okuma hızı",
            selection: isForFile
                ? Binding(get: { rate }, set: { editor.set(\.fixedRate, to: $0) })
                : editor.binding(\.bookRate),
            options: values.rates(including: rate, isBook: true),
            label: { RateText.spoken($0, wordsPerMinute: pace.wordsPerMinute(at: $0, voice: values.bookVoice, book: book)) },
            general: isForFile
                ? GeneralChoice(value: editor.general.bookRate, isUsed: !editor.isOwn(\.fixedRate)) { editor.useGeneral(\.fixedRate) }
                : nil
        )
    }

    private static func pauseText(_ milliseconds: Int) -> String {
        milliseconds == 0 ? "Kapalı" : "\((Double(milliseconds) / 1000).formatted(.number.precision(.fractionLength(0...2)))) saniye"
    }

    private var accessibilitySection: some View {
        Section {
            // Duyurular bütün uygulamayla ilgilidir.
            if !isForFile {
                choice("VoiceOver duyuruları", \.announcements, AnnouncementLevel.allCases, label: \.title)
            }
            if kind != .book {
                choice("Zaman çubuğunun adımı", \.scrubberStep, [0, 5, 10, 30, 60, 300]) {
                    $0 == 0 ? "Dosyanın uzunluğuna göre" : TimeText.spoken(Double($0))
                }
            }
            toggle("Oynatıcı düğmelerinde titreşim", \.hasHaptics)
        } header: { header("Erişilebilirlik") }
    }

    /// Sabit hız, hız adımı sonradan değişse de listede kalır.
    private var rateOptions: [Float?] {
        let rates = values.rates(including: values.fixedRate ?? 1).map { Optional($0) }
        return isForFile ? rates : [nil] + rates
    }

    // MARK: Satırlar

    private func linkLabel(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(value).font(.subheadline)
        }
        .foregroundStyle(Color.primary)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func choice<Value: Hashable>(
        _ title: String, _ path: WritableKeyPath<SettingsValues, Value>, _ options: [Value],
        label: @escaping (Value) -> String, custom: ((Int) -> Value)? = nil
    ) -> some View {
        ChoiceRow(
            title: title, selection: editor.binding(path), options: options, label: label,
            custom: custom, general: editor.generalChoice(path)
        )
    }

    private func duration(_ title: String, _ path: WritableKeyPath<SettingsValues, Int>, _ options: [Int]) -> some View {
        choice(title, path, options, label: { TimeText.spoken(Double($0)) }, custom: { $0 })
    }

    /// Dosyanın ayarlarında üç seçenek vardır: genel ayar, açık, kapalı.
    @ViewBuilder
    private func toggle(_ title: String, _ path: WritableKeyPath<SettingsValues, Bool>) -> some View {
        if isForFile {
            choice(title, path, [true, false]) { $0 ? "Açık" : "Kapalı" }
        } else {
            Toggle(title, isOn: editor.binding(path))
        }
    }

    private func header(_ title: String) -> some View { Text(title).foregroundStyle(Color.primary) }
    private func footer(_ text: String) -> some View { Text(text).foregroundStyle(Color.primary) }
}

/// Ekolayzerin bütün dosyalara mı, yalnızca bu dosyaya mı uygulanacağı.
struct OwnEqualizerToggle: View {
    let editor: SettingsEditor
    let note: String

    var body: some View {
        Section {
            Toggle("Yalnızca bu dosyada", isOn: Binding(
                get: { editor.isOwn(\.equalizer) },
                // Açılınca o anki ses değişmez, dosyanın ayarı olarak kalır.
                set: { $0 ? editor.set(\.equalizer, to: editor.values.equalizer) : editor.useGeneral(\.equalizer) }
            ))
        } footer: {
            Text(note).foregroundStyle(Color.primary)
        }
    }
}
