import Foundation
import Observation
import UIKit

/// Çalma sırasını ve oynatıcının durumunu yönetir. Ekranlar ve kilit ekranı yalnızca bunu kullanır.
@MainActor
@Observable
final class PlayerController {
    enum Status: Equatable {
        case idle, loading, ready, failed
    }

    enum Direction { case back, forward }

    /// İki nokta arasını tekrarlama.
    enum Loop: Equatable {
        case off
        case started(Double)
        case on(ClosedRange<Double>)
    }

    /// Dosyanın bu kadarı geçildiyse Önceki düğmesi önce başa döner.
    private static let restartThreshold = 3.0
    private static let rateKey = "hiz"
    /// 0.12.0 kitapların ortak hızını burada tutuyordu; artık bir ayar (`bookRate`).
    private static let oldBookRateKey = "kitap-hizi"
    private static let rateLimits: ClosedRange<Float> = 0.25...3

    private(set) var queue: [MediaItem] = []
    private(set) var index = 0
    private(set) var status = Status.idle
    private(set) var isPlaying = false
    private(set) var time = 0.0
    private(set) var details = MediaDetails(duration: 0)
    /// Taranmış belgenin kaç sayfasının okunduğu; okunmuyorsa `nil`.
    private(set) var scan: (done: Int, count: Int)?
    /// Dosya açılamadıysa ve biliniyorsa nedeni.
    private(set) var failure: String?
    /// Oynatmayı durduran, kullanıcının düzeltebileceği sorun.
    var problem: String?
    private(set) var loop = Loop.off {
        didSet { if case let .on(range) = loop { engine.boundary = range.upperBound } else { engine.boundary = nil } }
    }
    /// Tam ekran oynatıcı açık mı?
    var isPresented = false {
        // Dönülen listedeki satır güncel konumu göstersin.
        didSet { if oldValue, !isPresented { savePosition() } }
    }

    /// Kullanıcının seçtiği hız. Kitapta ve kendi hızı olan dosyada yalnızca o dosyanınki değişir.
    var rate: Float {
        get { activeRate }
        set {
            if let current, isBook || hasOwnRate {
                fileSettings.update(current.fingerprint) { $0.set(\.fixedRate, to: newValue) }
            } else {
                mediaRate = newValue
                settingsChanged()
            }
        }
    }
    private var activeRate: Float
    /// Kendi hızı olmayan ses ve videoların hızı. Kitaplarınki ayarlardadır; konuşma için iyi olan hız müziğe uymaz.
    @ObservationIgnored private var mediaRate: Float { didSet { defaults.set(mediaRate, forKey: Self.rateKey) } }
    var hasOwnRate: Bool { ownSettings.contains(\.fixedRate) }

    let generalSettings: AppSettings
    let fileSettings: FileSettingsStore
    /// Çalan dosyada geçerli olan ayarlar: genel ayarların üzerinde dosyanın kendi ayarları.
    var settings: SettingsValues { ownSettings.applied(to: generalSettings.values) }
    var ownSettings: FileSettings { current.map { fileSettings.settings(for: $0.fingerprint) } ?? FileSettings() }
    let bookmarks: BookmarkStore
    let sleepTimer = SleepTimer()
    let video: VideoScreen
    @ObservationIgnored let engine: PlaybackEngine
    /// Kilit ekranını güncellemek için; saniye başı değil, yalnızca durum değişince çağrılır.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onOpen: ((MediaItem) -> Void)?
    /// Açılan dosyanın uzunluğu öğrenildi.
    @ObservationIgnored var onDuration: ((MediaItem, Double) -> Void)?
    @ObservationIgnored var onBook: ((MediaItem, Book) -> Void)?

    @ObservationIgnored private let session: AudioSessionControlling
    let positions: PositionStore
    let pace: ReadingPace
    @ObservationIgnored private let defaults: UserDefaults
    /// Kullanıcının isteği. Telefon araması araya girince değişmez; böylece sonra devam edilebilir.
    @ObservationIgnored private var wantsPlayback = false
    /// Duraklatıldı; ayarlarda istenmişse devam ederken biraz geri sarılacak.
    @ObservationIgnored private var shouldRewind = false
    @ObservationIgnored private var lastSavedTime = 0.0
    /// Yazısı baştan okunan kitapta dönülecek sayfa; harf sayısı değiştiği için süre tutmaz.
    @ObservationIgnored private var returnPage: Int?
    /// Yeni dosyanın ayarları uygulanıyor.
    @ObservationIgnored private var isOpening = false
    @ObservationIgnored private var scopedURL: URL?

    init(
        engine: PlaybackEngine,
        session: AudioSessionControlling,
        settings: AppSettings,
        fileSettings: FileSettingsStore,
        bookmarks: BookmarkStore,
        positions: PositionStore? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.engine = engine
        video = VideoScreen(player: engine.videoPlayer)
        generalSettings = settings
        self.fileSettings = fileSettings
        self.bookmarks = bookmarks
        self.session = session
        self.defaults = defaults
        self.positions = positions ?? PositionStore(defaults: defaults)
        pace = ReadingPace(defaults: defaults)
        func savedRate(_ key: String) -> Float? {
            let rate = defaults.float(forKey: key)
            return Self.rateLimits.contains(rate) ? rate : nil
        }
        if let old = savedRate(Self.oldBookRateKey) {
            settings.values.bookRate = old
            defaults.removeObject(forKey: Self.oldBookRateKey)
        }
        let rate = savedRate(Self.rateKey) ?? 1
        mediaRate = rate
        activeRate = rate
        engine.rate = rate
        applySettings()
        video.onRestore = { [weak self] in
            guard let self, self.current != nil else { return }
            self.isPresented = true
        }
        engine.onEvent = { [weak self] in self?.handle($0) }
        session.onInterruptionEnded = { [weak self] shouldResume in
            guard let self, shouldResume, self.wantsPlayback else { return }
            self.shouldRewind = true
            self.play()
        }
        session.onOutputLost = { [weak self] in self?.pause() }
        bookmarks.onChange = { [weak self] in self?.onChange?() }
        fileSettings.onChange = { [weak self] in self?.settingsChanged() }
        sleepTimer.onVolume = { [weak self] in self?.engine.volume = $0 }
        sleepTimer.onExpire = { [weak self] in self?.fallAsleep() }
    }

    /// Ayarlar değişti: motor ve kilit ekranı hemen uyar.
    func settingsChanged() {
        applySettings()
        onChange?()
    }

    private func applySettings() {
        let settings = settings
        engine.playsVideoInBackground = settings.playsVideoInBackground
        engine.equalizer = settings.equalizer
        let rereads = engine.readsPageImages != settings.readsPageImages
        engine.readsPageImages = settings.readsPageImages
        engine.speech = SpeechSettings(voice: settings.bookVoice, pause: Double(settings.sentencePause) / 1000)
        video.startsAutomatically = settings.startsPictureInPicture
        Haptics.isOn = settings.hasHaptics
        let general = isBook ? settings.bookRate : mediaRate
        let rate = hasOwnRate ? settings.fixedRate ?? general : general
        if rate != activeRate {
            activeRate = rate
            engine.rate = rate
        }
        if rereads { rereadPages() }
    }

    /// Sayfaların nereden okunacağı değişince açık PDF'i aynı sayfadan yeniden açar.
    private func rereadPages() {
        guard let current, current.url.pathExtension.lowercased() == "pdf", status != .idle, !isOpening else { return }
        let page = book.map { $0.page(at: $0.offset(at: time)) } ?? returnPage
        savePosition()
        begin(at: index, playing: wantsPlayback)
        returnPage = page
    }

    var current: MediaItem? { queue.indices.contains(index) ? queue[index] : nil }
    /// Liste baştan tekrarlanıyorsa son dosyadan sonra ilk dosya gelir.
    var hasNext: Bool { index + 1 < queue.count || (settings.endAction == .repeatAll && queue.count > 1) }
    var duration: Double { details.duration }

    // MARK: Sıra

    func open(_ items: [MediaItem], at start: Int = 0) {
        guard items.indices.contains(start) else { return }
        isPresented = true
        // Çalan dosyaya yeniden dokunmak onu baştan başlatmaz, oynatıcıyı açar.
        // Aynı yere başka bir dosya konmuş olabilir; o zaman boyut değişir.
        if let current, items[start].url == current.url, items[start].size == current.size, status == .ready || status == .loading {
            queue = items
            index = start
            onChange?()
            return
        }
        savePosition()
        queue = items
        if let fixedRate = generalSettings.fixedRate { mediaRate = fixedRate }
        begin(at: start, playing: true)
    }

    func next() {
        guard hasNext else { return }
        savePosition()
        begin(at: (index + 1) % queue.count, playing: wantsPlayback || status == .failed)
    }

    func previous() {
        guard current != nil else { return }
        if index == 0 || (settings.previousRestarts && status == .ready && time > Self.restartThreshold) {
            seek(to: 0)
        } else {
            savePosition()
            begin(at: index - 1, playing: wantsPlayback || status == .failed)
        }
    }

    // MARK: Önceki ve Sonraki düğmeleri

    func go(_ direction: Direction, by role: NavigationRole) {
        let isForward = direction == .forward
        switch role {
        case .file: isForward ? next() : previous()
        case .bookmark: goToBookmark(direction)
        case .skip where isBook: step(direction)
        case .skip: isForward ? skipForward() : skipBackward()
        case .longSkip: skip(Double(isForward ? settings.longSkip : -settings.longSkip))
        }
    }

    func canGo(_ direction: Direction, by role: NavigationRole) -> Bool {
        switch role {
        case .file: direction == .back ? current != nil : hasNext
        case .bookmark: status == .ready && !bookmarks.bookmarks(for: current).isEmpty
        case .skip, .longSkip: status == .ready
        }
    }

    /// Geride işaret kalmadıysa dosyanın başına gidilir.
    private func goToBookmark(_ direction: Direction) {
        guard status == .ready else { return }
        let all = bookmarks.bookmarks(for: current)
        // Oynarken arka arkaya basılabilsin diye yeni geçilen işaret atlanır.
        let target = direction == .forward
            ? all.first { $0.time > time + 0.5 }
            : all.last { $0.time < time - 2 }
        if let target {
            seek(to: target.time)
            Announcer.say(target.name, isDetail: true)
        } else if direction == .back {
            seek(to: 0)
            Announcer.say(isBook ? "Kitabın başı" : "Dosyanın başı", isDetail: true)
        } else {
            Announcer.say("Sonraki yer işareti yok")
        }
    }

    /// O anki konuma işaret koyar. Aynı yerde işaret varsa `nil`.
    @discardableResult
    func addBookmark() -> Bookmark? {
        guard status == .ready, let current else { return nil }
        // Kitapta işaret cümlenin ortasına değil, başına konur.
        let bookmark = bookmarks.add(at: book?.sentenceStart(atTime: time) ?? time, for: current)
        Announcer.say(bookmark.map { "\($0.name) eklendi, \(TimeText.spoken(shown($0.time)))" } ?? "Burada zaten yer işareti var")
        return bookmark
    }

    // MARK: Kitapta süre

    /// Kitapta konumlar sabit bir hıza göre saniyeyle tutulur (`Book.charactersPerSecond`). Ekrandaki süre için bununla
    /// çarpılır; böylece seçilen hıza, sese ve cümle aralarındaki beklemeye uyar. Ses ve videoda 1'dir.
    var timeScale: Double { current.map { timeScale(of: $0.kind, $0.fingerprint, book: book) } ?? 1 }

    /// Listelerdeki, açık olmayan kitaplar için de kullanılır.
    func timeScale(of kind: MediaItem.Kind, _ fingerprint: String, book: Book? = nil) -> Double {
        guard kind == .book else { return 1 }
        let own = fileSettings.settings(for: fingerprint)
        let values = own.applied(to: generalSettings.values)
        let rate = own.contains(\.fixedRate) ? values.fixedRate ?? values.bookRate : values.bookRate
        return pace.timeScale(rate: rate, pause: Double(values.sentencePause) / 1000, voice: values.bookVoice, book: book)
    }

    /// Konumun ekranda gösterilen süresi.
    func shown(_ position: Double) -> Double { position * timeScale }

    // MARK: Kitapta dolaşma

    var isBook: Bool { current?.kind == .book }
    /// Okunmaya hazır kitap.
    var book: Book? { details.book }

    /// Bölümleri olmayan kitapta bölüm seçeneği yoktur.
    var bookSteps: [BookStep] { BookStep.allCases.filter { $0 != .chapter || book?.chapters.isEmpty == false } }

    /// Kitapta ileri ve geri gidince ne kadar gidileceği.
    var bookStep: BookStep {
        get { bookSteps.contains(settings.bookStep) ? settings.bookStep : .sentence }
        set {
            if let current, ownSettings.contains(\.bookStep) {
                fileSettings.update(current.fingerprint) { $0.set(\.bookStep, to: newValue) }
            } else {
                generalSettings.values.bookStep = newValue
            }
        }
    }

    /// Listedeki sonraki ya da önceki dolaşma şeklini seçer; uçlarda durur.
    func changeBookStep(_ direction: Direction) {
        let steps = bookSteps
        guard let index = steps.firstIndex(of: bookStep) else { return }
        let next = index + (direction == .forward ? 1 : -1)
        if steps.indices.contains(next) { bookStep = steps[next] }
    }

    /// Seçili dolaşma şekliyle ileri ya da geri gider.
    func step(_ direction: Direction) {
        guard status == .ready, let book else { return }
        let step = bookStep
        let isForward = direction == .forward
        if step == .bookmark {
            // Hiç işaret yokken geri gitmek kitabın başına atıp kalınan yeri kaybettirirdi.
            if bookmarks.bookmarks(for: current).isEmpty { Announcer.say("Yer işareti yok") } else { goToBookmark(direction) }
            return
        }
        if let seconds = step.seconds {
            // Kitabı bitirip sonraki dosyaya geçirmesin diye son cümlede durur.
            let last = book.time(at: book.sentences[book.sentences.count - 1].start)
            if isForward, time + seconds / timeScale > last {
                if time < last { seek(to: last) }
                Announcer.say("Kitabın sonu")
            } else {
                skip(isForward ? seconds : -seconds)
                announcePlace(TimeText.spoken(shown(time)))
            }
            return
        }
        // Okurken arka arkaya geri gidilebilsin diye başlayalı çok olmamış birim atlanır.
        let slack = isPlaying ? Int(2 * Book.charactersPerSecond * Double(rate)) : 0
        guard let target = book.target(step, isForward: isForward, from: book.offset(at: time), slack: slack) else {
            if isForward {
                Announcer.say("\(step.label(isForward: true)) yok")
            } else {
                seek(to: 0)
                Announcer.say("Kitabın başı")
            }
            return
        }
        seek(to: book.time(at: target))
        switch step {
        case .page: announcePlace("Sayfa \(book.page(at: target)). \(book.sentence(at: target).text)")
        default: announcePlace(book.sentence(at: target).text)
        }
    }

    /// Konum sürgüsünün bir dilimi kadar ileri ya da geri gider.
    func slide(_ direction: Direction, percent: Int = 5) {
        guard status == .ready, let book else { return }
        seek(to: book.time(at: book.slice(isForward: direction == .forward, from: book.offset(at: time), percent: percent)))
    }

    func seek(toPercent percent: Int) {
        guard let book else { return }
        seek(to: book.time(at: book.offset(atPercent: Double(percent))))
    }

    /// Böyle bir sayfa yoksa `false` döner.
    func go(toPage page: Int) -> Bool {
        guard status == .ready, let book, let start = book.start(ofPage: page) else { return false }
        seek(to: book.time(at: start))
        let reached = book.page(at: start)
        if reached == page {
            announcePlace("Sayfa \(page). \(book.sentence(at: start).text)")
        } else {
            Announcer.say("\(page). sayfada okunacak yazı yok, \(reached). sayfaya gidildi")
        }
        return true
    }

    func go(to chapter: Book.Chapter) {
        guard status == .ready, let book else { return }
        seek(to: book.time(at: chapter.start))
        announcePlace(chapter.title)
    }

    /// Okurken yeni yer zaten duyulur; duyuru yalnızca duraklatılmışken yapılır.
    private func announcePlace(_ text: String) {
        if !wantsPlayback { Announcer.say(text, isDetail: true) }
    }

    // MARK: İki nokta arasını tekrarlama

    /// İlk basış başlangıcı, ikincisi bitişi koyar; üçüncüsü tekrarı kapatır.
    func advanceLoop() {
        guard status == .ready else { return }
        switch loop {
        case .off:
            loop = .started(time)
            Announcer.say("Tekrar başlangıcı \(TimeText.spoken(shown(time)))")
        case let .started(start):
            // Geri sarılmışsa iki nokta yer değiştirir.
            let range = min(start, time)...max(start, time)
            guard range.upperBound - range.lowerBound >= 1 else {
                Announcer.say("Bitiş, başlangıçtan en az 1 saniye uzakta olmalı")
                return
            }
            loop = .on(range)
            seek(to: range.lowerBound)
            Announcer.say("Tekrarlanıyor: \(TimeText.spoken(shown(range.lowerBound))) ile \(TimeText.spoken(shown(range.upperBound))) arası")
        case .on:
            loop = .off
            Announcer.say("Tekrar kapatıldı")
        }
    }

    // MARK: Sıradaki değişiklikler

    /// Dosyanın görünen adı değişti; çalma kesilmez.
    func rename(_ url: URL, to title: String) {
        for index in queue.indices where queue[index].url == url { queue[index].title = title }
        onChange?()
    }

    /// Silinecek dosyaları sıradan çıkarır. Çalan dosya da siliniyorsa oynatma biter.
    func remove(_ urls: Set<URL>) {
        guard let current else { return }
        if urls.contains(current.url) {
            close()
            return
        }
        let removedBefore = queue[..<index].count(where: { urls.contains($0.url) })
        queue.removeAll { urls.contains($0.url) }
        index -= removedBefore
        onChange?()
    }

    /// Çalan dosyayı sıradan çıkarıp sonrakine geçer. Sonrası yoksa kalan son dosya açılır ama çalmaz;
    /// sırada başka dosya kalmadıysa oynatma biter.
    func removeCurrent() {
        guard let url = current?.url else { return }
        let removedBefore = queue[..<index].count(where: { $0.url == url })
        let rest = queue.filter { $0.url != url }
        guard !rest.isEmpty else {
            close()
            return
        }
        savePosition()
        let next = index - removedBefore
        let hasFollowing = next < rest.count
        let startsOver = !hasFollowing && settings.endAction == .repeatAll
        queue = rest
        begin(
            at: hasFollowing ? next : startsOver ? 0 : rest.count - 1,
            playing: (hasFollowing || startsOver) && (wantsPlayback || status == .failed)
        )
    }

    /// Oynatmayı bitirir ve sırayı boşaltır.
    func close() {
        savePosition()
        sleepTimer.cancel()
        loop = .off
        video.stop()
        engine.unload()
        video.show(nil)
        releaseFile()
        wantsPlayback = false
        queue = []
        index = 0
        status = .idle
        isPlaying = false
        isPresented = false
        time = 0
        failure = nil
        problem = nil
        scan = nil
        returnPage = nil
        details = MediaDetails(duration: 0)
        applySettings()
        session.deactivate()
        onChange?()
    }

    // MARK: Kontroller

    func toggle() {
        isPlaying ? pause() : play()
    }

    func play() {
        wantsPlayback = true
        sleepTimer.discardIfExpired()
        guard status == .ready else { return }
        if shouldRewind {
            var start = time - Double(settings.resumeRewind) / timeScale
            if let book, settings.resumesAtSentenceStart { start = book.sentenceStart(atTime: max(0, start)) }
            if start != time { seek(to: start) }
        }
        shouldRewind = false
        session.activate { [weak self] in
            // Oturum açılırken kullanıcı duraklatmış ya da dosya değişmiş olabilir.
            guard let self, self.wantsPlayback, self.status == .ready else { return }
            self.engine.play()
        }
    }

    func pause() {
        // Kulaklık çıkınca sistem önce kendisi durdurur; o yüzden `isPlaying` değil, istek önemlidir.
        if wantsPlayback, status == .ready { shouldRewind = true }
        wantsPlayback = false
        engine.pause()
    }

    private func fallAsleep() {
        pause()
        // Ses tam duraklamadan yükselmesin.
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            if sleepTimer.mode == nil { engine.volume = 1 }
        }
    }

    func skipForward() { skip(Double(settings.skipForward)) }
    func skipBackward() { skip(-Double(settings.skipBackward)) }

    /// Ekranda gösterilen süreyle.
    func skip(_ seconds: Double) {
        seek(to: time + seconds / timeScale)
    }

    func seek(to position: Double) {
        guard status == .ready else { return }
        // Kullanıcının seçtiği yerden devam edilir.
        shouldRewind = false
        // Yeni konum hemen gösterilir; VoiceOver da doğru değeri okur.
        // Bazı dosyaların uzunluğu ancak çalarken öğrenilir.
        time = duration > 0 ? min(max(0, position), duration) : max(0, position)
        engine.seek(to: time)
        onChange?()
    }

    func savePosition() {
        guard status == .ready, let current else { return }
        lastSavedTime = time
        positions.save(time, duration: duration, for: current)
    }

    // MARK: Motor

    private func begin(at newIndex: Int, playing: Bool) {
        index = newIndex
        guard let item = current else { return }
        loop = .off
        shouldRewind = false
        engine.unload()
        releaseFile()
        if item.url.startAccessingSecurityScopedResource() { scopedURL = item.url }

        wantsPlayback = playing
        status = .loading
        isPlaying = false
        failure = nil
        problem = nil
        details = MediaDetails(duration: 0)
        scan = nil
        returnPage = nil
        isOpening = true
        applySettings()
        isOpening = false
        time = positions.position(for: item, mode: settings.resume)
        lastSavedTime = time
        engine.load(item.url, startAt: time)
        onOpen?(item)
        onChange?()
    }

    private func releaseFile() {
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
    }

    private func handle(_ event: PlaybackEvent) {
        switch event {
        case let .ready(details):
            self.details = details
            status = .ready
            scan = nil
            video.show(engine.videoView)
            if !details.hasVideo || video.isExternal { video.stop() }
            if let book = details.book, let page = returnPage, book.pageStarts.indices.contains(page - 1) {
                seek(to: book.time(at: book.pageStarts[page - 1]))
            }
            returnPage = nil
            if let book = details.book, settings.resumesAtSentenceStart { seek(to: book.sentenceStart(atTime: time)) }
            if wantsPlayback { play() }
            reportDuration()
            if let current, let book = details.book { onBook?(current, book) }
            onChange?()
        case let .time(newTime):
            guard status == .ready else { return }
            time = newTime
            if duration > 0 { sleepTimer.fileProgressed(left: isBook ? shown(duration - newTime) : (duration - newTime) / Double(rate)) }
            if shown(abs(newTime - lastSavedTime)) >= 5 {
                savePosition()
                // Kitabın gerçek okuma hızı hesaplanandan biraz farklıdır; kilit ekranındaki süre arada düzeltilir.
                if isBook { onChange?() }
            }
        case let .duration(duration):
            guard status == .ready else { return }
            details.duration = duration
            reportDuration()
            onChange?()
        case let .playing(isPlaying):
            guard status == .ready, self.isPlaying != isPlaying else { return }
            self.isPlaying = isPlaying
            // Küçük pencerenin kendi oynat düğmesi doğrudan motoru çalıştırır.
            if isPlaying, video.isActive { wantsPlayback = true }
            if !isPlaying { savePosition() }
            onChange?()
        case .boundary:
            if case let .on(range) = loop, wantsPlayback { seek(to: range.lowerBound) }
        case .finished:
            finish()
        case let .scanning(done, count): showScan(done, count)
        case .failed: fail(nil)
        case let .rejected(reason): fail(reason)
        case let .problem(message):
            wantsPlayback = false
            problem = message
        case let .notice(message): problem = message
        case let .read(characters, seconds):
            pace.learn(characters: characters, seconds: seconds, voice: settings.bookVoice, language: book?.language)
        }
    }

    private func showScan(_ done: Int, _ count: Int) {
        guard status == .loading, count > 0 else { return }
        let old = scan
        scan = (done, count)
        if old == nil {
            Announcer.say("Sayfalardaki yazı okunuyor. \(count) sayfa var, bitince kitap başlayacak.")
        } else if let old, count >= 20, done < count, old.done * 4 / count != done * 4 / count {
            Announcer.say("Yüzde \(done * 4 / count * 25)", isDetail: true)
        }
    }

    private func fail(_ reason: String?) {
        scan = nil
        failure = reason
        status = .failed
        isPlaying = false
        onChange?()
    }

    private func reportDuration() {
        if let current, duration > 0 { onDuration?(current, duration) }
    }

    private func finish() {
        // Tekrarın bitişi dosyanın sonundaysa sınır bildirimi gelmeyebilir.
        if case let .on(range) = loop, range.upperBound > duration - 1 {
            replay(from: range.lowerBound)
            return
        }
        time = duration
        if sleepTimer.mode == .endOfFile {
            stopAtEnd()
            sleepTimer.cancel()
            return
        }
        switch settings.endAction {
        case .next where hasNext, .repeatAll where hasNext: next()
        case .repeatFile, .repeatAll: replay(from: 0)
        case .next, .stop: stopAtEnd()
        }
    }

    private func replay(from position: Double) {
        seek(to: position)
        savePosition()
        if wantsPlayback { engine.play() }
    }

    private func stopAtEnd() {
        wantsPlayback = false
        isPlaying = false
        seek(to: 0)
        savePosition()
    }
}
