#if DEBUG
import AVFoundation
import LocalAuthentication
import SwiftUI

/// Arayüz testleri için uygulamayı bilinen bir duruma getirir. Örnek dosyalar paylaşılmış gibi ortak alana konur;
/// uygulama onları açılınca Kaydedilenler'e taşır.
enum UITestSupport {
    static var colorScheme: ColorScheme? {
        ProcessInfo.processInfo.arguments.contains("--koyu") ? .dark : nil
    }

    /// Face ID'nin yerine geçer. "--kimlik=101": ilk soru doğrulanır, ikincisinden vazgeçilir, sonrakiler doğrulanır.
    @MainActor
    static var authenticator: ContentLock.Authenticator? {
        let prefix = "--kimlik="
        guard let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }) else { return nil }
        var answers = Array(argument.dropFirst(prefix.count))
        return { _ in
            // Gerçek doğrulama da hemen bitmez.
            try await Task.sleep(for: .milliseconds(400))
            let answer = answers.count > 1 ? answers.removeFirst() : answers.first
            if answer != "1" { throw LAError(.userCancel) }
        }
    }

    // MARK: Paylaşım ve dışarıdan açma

    static var showsShareScreen: Bool { ProcessInfo.processInfo.arguments.contains("--paylasim-ekrani") }

    @MainActor private static var onIncoming: (() -> Void)?

    /// Test bu bildirimi gönderince, başka bir uygulama dosya yollamış gibi davranılır.
    @MainActor
    static func listenForIncoming(_ model: AppModel) {
        guard ProcessInfo.processInfo.arguments.contains("--disaridan-ac"), onIncoming == nil else { return }
        onIncoming = {
            let inbox = TemporaryCopies.systemInbox
            try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
            for name in ["Gelen kayıt", "İkinci kayıt"] {
                let file = inbox.appending(path: "\(name).wav")
                try? silentWAV(seconds: 65).write(to: file)
                model.openIncoming(file)
            }
        }
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), nil,
            { _, _, _, _, _ in Task { @MainActor in UITestSupport.onIncoming?() } },
            "app.feplay.test.disaridan-ac" as CFString, nil, .deliverImmediately
        )
    }

    static func prepare(_ inbox: Inbox?) {
        let arguments = ProcessInfo.processInfo.arguments
        let wantsSamples = arguments.contains("--ornek-dosyalar")
        let wantsVideo = arguments.contains("--ornek-video")
        let wantsSaved = arguments.contains("--ornek-kayitlar")
        // Testin kendi paketindeki dosyalar; test telefonu Mac'in diskini okuyabilir.
        let extra = ProcessInfo.processInfo.environment["ORNEK_DOSYALAR"]?.components(separatedBy: "\n") ?? []
        guard let inbox, wantsSamples || wantsVideo || wantsSaved || !extra.isEmpty || arguments.contains("--bos") else { return }

        resetLibrary(addingSamples: wantsSaved)
        if let desk = SharedStorage.desk() {
            for request in desk.requests() { desk.remove(request) }
            try? desk.write(showsShareScreen ? sampleTargets : ShareTargets())
        }
        for item in (try? inbox.items()) ?? [] { try? inbox.remove(item) }
        for path in extra {
            do { try inbox.add(copying: URL(filePath: path)) } catch { NSLog("FePlay: örnek dosya eklenemedi: %@", String(describing: error)) }
        }
        if arguments.contains("--bos-kitap") {
            let book = FileManager.default.temporaryDirectory.appending(path: "Boş belge.txt")
            try? Data("...".utf8).write(to: book)
            _ = try? inbox.add(copying: book)
        }
        if wantsVideo {
            let video = FileManager.default.temporaryDirectory.appending(path: "Deniz kıyısı.mp4")
            try? FileManager.default.removeItem(at: video)
            if (try? writeVideo(to: video, seconds: 20)) != nil { _ = try? inbox.add(copying: video) }
        }
        guard wantsSamples else { return }

        let source = FileManager.default.temporaryDirectory.appending(path: "ornek.wav")
        try? silentWAV(seconds: 72).write(to: source)
        _ = try? inbox.add(copying: source, suggestedName: "Uzun adıyla satıra sığmayan bir röportajın ikinci bölümü")
        _ = try? inbox.add(copying: source, suggestedName: "Sabah kaydı")
    }

    private static let sampleTargets = ShareTargets(
        folders: [
            ShareTarget(id: UUID(), name: "Dersler", isLocked: false), ShareTarget(id: UUID(), name: "Günlük", isLocked: true),
        ],
        playlists: [
            ShareTarget(id: UUID(), name: "Spor", isLocked: false), ShareTarget(id: UUID(), name: "Yolculuk", isLocked: false),
        ]
    )

    /// Kaydedilenler'i boşaltır, isteniyorsa örnekleri koyar. Uygulama onları listede olmayan dosyalar olarak bulur.
    private static func resetLibrary(addingSamples: Bool) {
        let files = LibraryFiles(directory: LibraryStore.defaultDirectory)
        try? FileManager.default.removeItem(at: files.directory)
        for name in ["son-acilanlar.json", "yer-isaretleri.json", "calma-listeleri.json", "dosya-ayarlari.json"] {
            try? FileManager.default.removeItem(at: .applicationSupportDirectory.appending(path: name))
        }
        try? FileManager.default.removeItem(at: ScanStore.shared.directory)
        for key in [RootView.screenKey, LibraryStore.sortKey, AppSettings.key, PositionStore.key, ReadingPace.key] { UserDefaults.standard.removeObject(forKey: key) }
        guard addingSamples else { return }
        for (index, name) in ["Birinci bölüm", "İkinci bölüm", "Üçüncü bölüm"].enumerated() {
            let source = FileManager.default.temporaryDirectory.appending(path: "\(name).wav")
            try? silentWAV(seconds: 60 + index).write(to: source)
            _ = try? files.add(copying: source, id: UUID())
        }
    }

    /// Rengi değişen, sessiz bir video.
    static func writeVideo(to url: URL, seconds: Int) throws {
        let (width, height) = (640, 360)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        let framesPerSecond = 5
        for frame in 0..<(seconds * framesPerSecond) {
            while !input.isReadyForMoreMediaData, writer.status == .writing { usleep(2000) }
            guard let pool = adaptor.pixelBufferPool else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
            let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
            for y in 0..<height {
                for x in 0..<width {
                    let pixel = base + y * rowBytes + x * 4
                    pixel[0] = 200
                    pixel[1] = UInt8(80 + y * 120 / height)
                    pixel[2] = UInt8((x * 200 / width + frame) % 256)
                    pixel[3] = 255
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(framesPerSecond)))
        }
        input.markAsFinished()
        let finished = DispatchSemaphore(value: 0)
        writer.finishWriting { finished.signal() }
        finished.wait()
        if writer.status != .completed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    static func silentWAV(seconds: Int, sampleRate: Int = 8000) -> Data {
        let byteCount = seconds * sampleRate * 2
        var data = Data()
        func append(_ text: String) { data.append(Data(text.utf8)) }
        func append32(_ value: Int) { withUnsafeBytes(of: UInt32(value).littleEndian) { data.append(contentsOf: $0) } }
        func append16(_ value: Int) { withUnsafeBytes(of: UInt16(value).littleEndian) { data.append(contentsOf: $0) } }

        append("RIFF"); append32(36 + byteCount); append("WAVE")
        append("fmt "); append32(16); append16(1); append16(1)
        append32(sampleRate); append32(sampleRate * 2); append16(2); append16(16)
        append("data"); append32(byteCount)
        data.append(Data(count: byteCount))
        return data
    }
}

/// Paylaşım eklentisinin ekranı, biri ses, diğeri desteklenmeyen türde olan iki dosyayla.
struct ShareScreenSample: View {
    @State private var model = ShareModel(desk: SharedStorage.desk())

    var body: some View {
        ShareView(model: model, onCancel: {}, onDone: {}, onPlay: { false })
            .task {
                let folder = FileManager.default.temporaryDirectory
                let audio = folder.appending(path: "Ders kaydı.wav")
                let text = folder.appending(path: "Arşiv.zip")
                try? UITestSupport.silentWAV(seconds: 5).write(to: audio)
                try? Data("not".utf8).write(to: text)
                let providers = [audio, text].compactMap { url in
                    let provider = NSItemProvider(contentsOf: url)
                    provider?.suggestedName = url.lastPathComponent
                    return provider
                }
                await model.importFiles(from: providers, to: SharedStorage.inbox())
            }
    }
}
#endif
