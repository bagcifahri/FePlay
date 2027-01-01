import SwiftUI

struct PlayerView: View {
    let player: PlayerController
    let library: LibraryStore
    var onDelete: (SavedItem) -> Void = { _ in }

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @State private var showsControls = true
    @State private var showsBookmarks = false
    @State private var showsEqualizer = false
    @State private var showsSearch = false
    @State private var showsPages = false
    @State private var showsChapters = false
    @State private var search = BookSearch()
    @State private var settingsTarget: FileSettingsTarget?
    /// Silinmesi onay bekleyen kayıt. Soru açıkken sıradaki dosyaya geçilse de sorulan dosya silinir.
    @State private var deleting: SavedItem?

    var body: some View { withAlerts(screen) }

    private func withAlerts(_ content: some View) -> some View {
        content
            .errorAlert(errorMessage)
            .alert(
                "Dosya silinsin mi?",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                presenting: deleting
            ) { item in
                Button("Sil", role: .destructive) { onDelete(item) }
                Button("Vazgeç", role: .cancel) {}
            } message: { item in
                Text(deletionMessage(item))
            }
    }

    private var screen: some View {
        EscapeHost(onEscape: { player.isPresented = false }) {
            ZStack {
                if isVideoFullScreen {
                    fullScreenVideo
                } else {
                    PlayerBackground(image: player.details.artwork)
                    standard
                }
            }
            .foregroundStyle(.white)
            .tint(.white)
            .accessibilityAction(.magicTap) { player.toggle() }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showsBookmarks) { BookmarksView(player: player) }
        .sheet(isPresented: $showsEqualizer) {
            EqualizerSheet(player: player)
                .accessibilityAction(.magicTap) { player.toggle() }
        }
        .sheet(isPresented: $showsSearch) { BookSearchView(player: player, search: search) }
        .sheet(isPresented: $showsPages) { BookPageView(player: player) }
        .sheet(isPresented: $showsChapters) { BookChaptersView(player: player) }
        .fileSettingsSheet($settingsTarget, player: player)
        .statusBarHidden(isVideoFullScreen && !areControlsVisible)
        .persistentSystemOverlays(isVideoFullScreen && !areControlsVisible ? .hidden : .automatic)
    }

    private var errorMessage: Binding<String?> {
        Binding(
            get: { player.problem ?? library.errorMessage ?? player.bookmarks.errorMessage ?? player.fileSettings.errorMessage },
            set: {
                guard $0 == nil else { return }
                player.problem = nil
                library.errorMessage = nil
                player.bookmarks.errorMessage = nil
                player.fileSettings.errorMessage = nil
            }
        )
    }

    private func deletionMessage(_ item: SavedItem) -> String {
        // Başka yerden açılmış dosya çalıyorsa yalnızca Kaydedilenler'deki kopyası silinir.
        let isCopy = player.current.map { $0.url != library.url(for: item) && $0.fingerprint == item.fingerprint } ?? false
        return isCopy
            ? "\(item.title) Kaydedilenler'den silinecek. Şu an çalan özgün dosya silinmez."
            : "\(item.title) FePlay'den silinecek. Başka yerde kopyası yoksa geri getirilemez."
    }

    private var showsPictureInPicture: Bool { player.details.hasVideo && VideoScreen.isSupported && !player.video.isExternal }

    private var tools: some View {
        PlayerTools(player: player) {
            showsBookmarks = true
        } onShowEqualizer: {
            showsEqualizer = true
        } onShowSearch: {
            showsSearch = true
        } onShowFileSettings: {
            settingsTarget = player.current.map(FileSettingsTarget.init)
        }
    }

    // MARK: Dikey düzen

    private var standard: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 18) {
                    closeButton.frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 0)
                    media(maxHeight: proxy.size.height * 0.34)
                    Spacer(minLength: 0)
                    titles
                    if player.status == .failed {
                        failureMessage
                    } else if player.isBook {
                        BookPosition(player: player)
                    } else {
                        Scrubber(player: player)
                    }
                    TransportControls(player: player)
                    if player.isBook {
                        BookNavigation(player: player) { showsPages = true } onShowChapters: { showsChapters = true }
                    }
                    tools
                    options
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
                .frame(minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    @ViewBuilder
    private func media(maxHeight: CGFloat) -> some View {
        if player.isBook {
            // Kitapta bir sıra düğme fazladır; ekrana sığsın diye yazı alanı daha alçaktır.
            BookReadingView(player: player).frame(height: maxHeight * 0.7)
        } else if player.details.hasVideo {
            VideoSurface(screen: player.video)
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxHeight: maxHeight)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityHidden(true)
        } else {
            Artwork(image: player.details.artwork, kind: player.current?.kind ?? .audio, cornerRadius: 24)
                .frame(maxHeight: maxHeight)
                .shadow(color: .black.opacity(0.4), radius: 24, y: 12)
        }
    }

    private var titles: some View {
        VStack(spacing: 6) {
            Text(player.current?.title ?? "")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            if let artist = player.details.artist {
                Text(artist).font(.headline)
            }
            if player.queue.count > 1 {
                Text("\(player.index + 1) / \(player.queue.count)")
                    .font(.subheadline)
                    .accessibilityLabel("Sıradaki yeri: \(player.queue.count) dosyadan \(player.index + 1).")
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var failureMessage: some View {
        Label(player.failure ?? "Bu dosya oynatılamıyor. Dosya bozuk veya türü desteklenmiyor olabilir.", systemImage: "exclamationmark.triangle.fill")
            .font(.headline)
            .padding()
            .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 16))
    }

    private var options: some View {
        HStack {
            SpeedMenu(player: player)
            Spacer()
            SaveButton(player: player, library: library) { deleting = $0 }
            Spacer()
            if showsPictureInPicture {
                PictureInPictureButton(screen: player.video)
                Spacer()
            }
            RoutePicker().frame(width: 48, height: 48)
        }
    }

    private var closeButton: some View {
        Button { player.isPresented = false } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 20, weight: .bold))
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.16), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Oynatıcıyı küçült")
    }

    // MARK: Yatay, tam ekran video

    private var isVideoFullScreen: Bool {
        verticalSizeClass == .compact && player.details.hasVideo
    }

    /// VoiceOver açıkken kontroller hiç kaybolmaz.
    private var areControlsVisible: Bool { showsControls || isVoiceOverOn }

    private var fullScreenVideo: some View {
        ZStack {
            VideoSurface(screen: player.video)
                .ignoresSafeArea()
                .onTapGesture { showsControls.toggle() }
                .accessibilityElement()
                .accessibilityLabel("Kontrolleri göster")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { showsControls = true }
                .accessibilityHidden(areControlsVisible)

            if areControlsVisible {
                VStack(spacing: 8) {
                    HStack(alignment: .top) {
                        closeButton
                        titles
                        SaveButton(player: player, library: library, isCompact: true) { deleting = $0 }
                        SpeedMenu(player: player)
                        if showsPictureInPicture { PictureInPictureButton(screen: player.video) }
                        RoutePicker().frame(width: 48, height: 48)
                    }
                    Spacer()
                    TransportControls(player: player).frame(maxWidth: 520)
                    Spacer()
                    tools.frame(maxWidth: 520)
                    Scrubber(player: player)
                }
                .padding()
                .background {
                    Color.black.opacity(0.7).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
                }
                .transition(.opacity)
            }
        }
        .background(.black)
        .animation(.easeInOut(duration: 0.2), value: areControlsVisible)
        .task(id: HideTrigger(isPlaying: player.isPlaying, isVisible: showsControls)) {
            guard player.isPlaying, showsControls else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { showsControls = false }
        }
    }

    private struct HideTrigger: Equatable {
        let isPlaying: Bool
        let isVisible: Bool
    }
}

private struct PictureInPictureButton: View {
    let screen: VideoScreen

    var body: some View {
        Button {
            Haptics.tap()
            screen.toggle()
        } label: {
            Image(systemName: screen.isActive ? "pip.exit" : "pip.enter")
                .font(.headline)
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.16), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!screen.isPossible && !screen.isActive)
        .accessibilityLabel(screen.isActive ? "Küçük pencereyi kapat" : "Küçük pencerede izle")
    }
}
