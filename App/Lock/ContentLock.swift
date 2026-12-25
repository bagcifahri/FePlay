import Foundation
import LocalAuthentication
import Observation

/// Kilitli klasör ve listelerin kilidi. Bir kez açılınca hepsi açılır; uygulamadan çıkılınca yeniden kapanır.
/// Dosyaları şifrelemez: açık telefonu eline alan birinden gizler.
@MainActor
@Observable
final class ContentLock {
    typealias Authenticator = @MainActor (_ reason: String) async throws -> Void

    private(set) var isOpen = false
    var errorMessage: String?
    @ObservationIgnored private let authenticate: Authenticator
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var refusedAt: ContinuousClock.Instant?

    init(authenticate: Authenticator? = nil) {
        #if DEBUG
        self.authenticate = authenticate ?? UITestSupport.authenticator ?? Self.askSystem
        #else
        self.authenticate = authenticate ?? Self.askSystem
        #endif
    }

    /// Zaten açıksa sormaz.
    @discardableResult
    func open() async -> Bool {
        if isOpen { return true }
        guard await confirm("Kilitli klasörlerini ve listelerini açmak için.") else { return false }
        isOpen = true
        Announcer.say("Kilit açıldı", isDetail: true)
        return true
    }

    /// Kilitli ekran açılınca kendiliğinden sorar. iOS yeni ekranı iki kez hazırlayabildiği için,
    /// az önce vazgeçildiyse yeniden sormaz.
    func openAutomatically() async {
        if let refusedAt, refusedAt.duration(to: .now) < .seconds(1) { return }
        await open()
    }

    func close() { isOpen = false }

    /// Kilit açık olsa da sorar.
    func confirm(_ reason: String) async -> Bool {
        guard !isAsking else { return false }
        isAsking = true
        defer { isAsking = false }
        do {
            try await authenticate(reason)
            return true
        } catch {
            refusedAt = .now
            errorMessage = Self.message(for: error)
            return false
        }
    }

    /// Kullanıcının kendi vazgeçmesi hata sayılmaz.
    static func message(for error: Error) -> String? {
        switch (error as? LAError)?.code {
        case .userCancel, .appCancel, .systemCancel, .userFallback, .authenticationFailed: nil
        case .passcodeNotSet:
            "Kilit için iPhone'unda parola olmalı. iPhone'un Ayarlar uygulamasından bir parola belirle, sonra yeniden dene."
        default: "Kimliğin doğrulanamadı. \(error.localizedDescription)"
        }
    }

    // MARK: Sistem

    /// Face ID ya da Touch ID; olmazsa iPhone'un parolası.
    private static func askSystem(_ reason: String) async throws {
        _ = try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
    }

    /// Bu telefonda kilidin neyle açıldığı.
    static var method: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return switch context.biometryType {
        case .faceID: "Face ID ya da iPhone parolan"
        case .touchID: "Touch ID ya da iPhone parolan"
        default: "iPhone parolan"
        }
    }
}
