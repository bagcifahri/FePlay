import Foundation
import Observation
import UniformTypeIdentifiers

/// Paylaşılan dosyaları ortak alana kopyalar; uygulama oradan Kaydedilenler'e taşır. Ekranı `ShareView` çizer.
@MainActor
@Observable
final class ShareModel {
    enum Phase: Equatable {
        case working(current: Int, total: Int)
        case finished(Summary)
        case storageUnavailable
    }

    struct Summary: Equatable {
        var added = 0
        /// Uygulamanın henüz almadığı, bu yüzden yeniden eklenmeyen dosyaların sayısı.
        var existing = 0
        var failures: [Failure] = []
    }

    struct Failure: Equatable {
        enum Reason: Equatable {
            case notSupported, noSpace, notDownloaded, unreadable
        }

        let name: String
        let reason: Reason
    }

    private enum Outcome {
        case added(URL)
        case existing(URL)
    }

    private(set) var phase = Phase.working(current: 1, total: 1)
    /// O an kopyalanan dosyanın ilerlemesi.
    private(set) var progress: Progress?

    /// Paylaşılan dosyaların ortak alandaki adları, paylaşıldıkları sırayla.
    private(set) var fileNames: [String] = []

    /// Uygulamadaki klasör ve listeler. Uygulama hiç açılmadıysa boştur.
    private(set) var targets = ShareTargets()
    private(set) var destination = ShareDestination()
    var couldNotSaveChoice = false

    @ObservationIgnored private let desk: ShareDesk?
    @ObservationIgnored private let id = UUID()
    @ObservationIgnored private var addedFiles: [URL] = []
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isCancelled = false

    init(desk: ShareDesk? = nil) {
        self.desk = desk
        targets = desk?.targets() ?? ShareTargets()
    }

    // MARK: Yer seçimi

    var chosenFolder: ShareTarget? { targets.folders.first { $0.id == destination.folderID } }
    var chosenPlaylists: [ShareTarget] { targets.playlists.filter { destination.playlistIDs.contains($0.id) } }

    @discardableResult
    func choose(folder id: UUID?) -> Bool {
        var new = destination
        new.folderID = id
        return save(new)
    }

    @discardableResult
    func toggle(playlist id: UUID) -> Bool {
        var new = destination
        if new.playlistIDs.contains(id) { new.playlistIDs.removeAll { $0 == id } } else { new.playlistIDs.append(id) }
        return save(new)
    }

    /// Pencere kapatılsa da seçim kaybolmasın diye hemen yazılır.
    private func save(_ new: ShareDestination) -> Bool {
        var new = new
        new.fileNames = fileNames
        do {
            try desk?.save(new, for: self.id)
            destination = new
            return true
        } catch {
            NSLog("FePlay: seçilen yer yazılamadı: %@", String(describing: error))
            couldNotSaveChoice = true
            return false
        }
    }

    // MARK: Ekleme

    func importFiles(from providers: [NSItemProvider], to inbox: Inbox?) async {
        guard let inbox else {
            phase = .storageUnavailable
            return
        }
        isRunning = true
        defer { isRunning = false }

        // Mesajlaşma uygulamaları dosyanın yanına yazı da koyabiliyor. Adı olmayan bu ekler dosya sayılmaz.
        // Yalnızca yazı paylaşıldıysa (seçilmiş metin gibi) o, okunacak bir belgedir.
        var files = providers.filter { !Self.isLooseText($0) && (Self.fileType(of: $0) != nil || $0.suggestedName != nil) }
        // Adı olmayan resim, asıl dosyanın yanında gelen kapak ya da önizlemedir; yalnızca resim paylaşıldıysa okunacak sayfadır.
        let isExtra = { (provider: NSItemProvider) in provider.suggestedName == nil && Self.isImage(provider) }
        if !files.allSatisfy(isExtra) { files.removeAll(where: isExtra) }
        let providers = files.isEmpty ? providers.filter(Self.isLooseText) : files
        var summary = Summary()
        for (index, provider) in providers.enumerated() {
            phase = .working(current: index + 1, total: providers.count)
            do {
                guard let type = Self.fileType(of: provider) else { throw CocoaError(.fileReadUnsupportedScheme) }
                switch try await copy(provider, type: type, to: inbox) {
                case let .added(url):
                    addedFiles.append(url)
                    fileNames.append(url.lastPathComponent)
                    summary.added += 1
                case let .existing(url):
                    fileNames.append(url.lastPathComponent)
                    summary.existing += 1
                }
            } catch {
                NSLog("FePlay: dosya eklenemedi: %@", String(describing: error))
                let name = provider.suggestedName ?? "\(index + 1). dosya"
                let reason = Self.fileType(of: provider) == nil ? .notSupported : Self.reason(for: error)
                summary.failures.append(Failure(name: name, reason: reason))
            }
            if isCancelled { return }
        }
        progress = nil
        phase = .finished(summary)
    }

    /// Bu paylaşımda eklenen dosyaları da geri alır.
    func cancel() async {
        isCancelled = true
        progress?.cancel()
        // Süren kopya bitmeden silinirse dosya geride kalabilir. Yanıt vermeyen bir kaynak için de beklenmez.
        for _ in 0..<20 where isRunning { try? await Task.sleep(for: .milliseconds(100)) }
        for file in addedFiles { try? FileManager.default.removeItem(at: file) }
        addedFiles = []
    }

    /// Eklentinin alabildiği tür: önce ses ve video, sonra belgeler.
    private static func fileType(of provider: NSItemProvider) -> String? {
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        // Belgenin yanında önizleme resmi de verilebilir; önce belgenin kendisi alınır.
        return (types.first { $0.conforms(to: .audiovisualContent) } ?? types.first { BookTypes.contains($0) && !$0.conforms(to: .image) }
            ?? types.first { $0.conforms(to: .image) })?.identifier
    }

    private static func isImage(_ provider: NSItemProvider) -> Bool {
        fileType(of: provider).flatMap { UTType($0) }?.conforms(to: .image) == true
    }

    /// Dosya değil, adı olmayan düz yazı.
    private static func isLooseText(_ provider: NSItemProvider) -> Bool {
        guard provider.suggestedName == nil, let type = fileType(of: provider) else { return false }
        return UTType(type)?.conforms(to: .plainText) == true
    }

    private func copy(_ provider: NSItemProvider, type: String, to inbox: Inbox) async throws -> Outcome {
        let suggestedName = Self.isLooseText(provider) ? "Paylaşılan metin" : provider.suggestedName
        return try await withCheckedThrowingContinuation { continuation in
            progress = provider.loadFileRepresentation(forTypeIdentifier: type) { @Sendable url, error in
                // Geçici dosya bu blok bitince silinir; kopya burada alınmalı.
                guard let url else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                    return
                }
                if let existing = inbox.existing(url, suggestedName: suggestedName) {
                    continuation.resume(returning: .existing(existing))
                    return
                }
                do {
                    continuation.resume(returning: .added(try inbox.add(copying: url, suggestedName: suggestedName)))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Asıl neden çoğu zaman başka bir hatanın içindedir.
    static func reason(for error: Error) -> Failure.Reason {
        var current: NSError? = error as NSError
        while let error = current {
            if error.domain == NSCocoaErrorDomain, error.code == CocoaError.fileWriteOutOfSpace.rawValue { return .noSpace }
            if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return .noSpace }
            if error.domain == NSURLErrorDomain || error.domain == "NSFileProviderErrorDomain" { return .notDownloaded }
            current = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return .unreadable
    }
}
