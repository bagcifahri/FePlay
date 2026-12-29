import Foundation

/// Ses motorundan istenen: bir cümle ya da kalan parçası.
struct Speech: Equatable, Sendable {
    /// Hiç yinelenmez; durdurulan okumadan geç gelen bildirimler böylece ayırt edilir.
    let id: Int
    let text: String
    /// Seçilen sesin kimliği; `nil` ise dile göre bulunur.
    let voice: String?
    let language: String?
    /// 1: sesin olağan hızı.
    let rate: Float
    let volume: Float
    /// Başlamadan önceki sessizlik, saniye.
    let delay: Double
}

enum SpeechEvent: Equatable {
    /// Bu harften başlayan sözcük okunuyor.
    case word(id: Int, location: Int)
    case finished(id: Int)
    /// Arama gibi bir nedenle sistem susturdu.
    case interrupted
    /// Ses düzeneği durdu; okuma kaldığı yerden yeniden başlatılmalı.
    case stalled
    /// Ses 4 kattan hızlı okuyamadı; bundan sonra 4 katla okur.
    case limited(reason: String)
}

/// Telefonun ses motoru. Testler yerine sahtesini koyar.
@MainActor
protocol Speaking: AnyObject {
    var onEvent: ((SpeechEvent) -> Void)? { get set }
    /// Okuma sürüyor mu? Sürerken cümle aralarındaki sessizlikte de uygulama uyutulmaz.
    var isActive: Bool { get set }
    /// Ses, istenen hıza çıkamadığı için `SpeechRate.fastest` ile mi okuyor?
    var isLimited: Bool { get }
    /// Hazırlanan sesin şimdiye dek gelen parça sayısı; değişiyorsa ses motoru takılmamıştır.
    var preparedParts: Int { get }

    /// Sıraya ekler; öncekiler bitince okunur.
    func speak(_ speech: Speech)
    /// Hemen susar ve sırayı boşaltır.
    func stop()
    /// Yanıt vermeyen ses motorunun yerine yenisini kurar.
    func reset()
}

/// Okumanın kitaba değil, kullanıcıya bağlı yanı.
struct SpeechSettings: Equatable, Sendable {
    var voice: String?
    /// Cümleler arasındaki ek sessizlik, saniye.
    var pause = 0.0
}
