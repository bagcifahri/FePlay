import Foundation

/// Uygulamaya gömülü izin dosyasından (embedded.mobileprovision) okunan bilgiler.
///
/// SideStore uygulamayı imzalarken App Groups adının sonuna ekip kimliğini ekler.
/// Gerçek ad yalnızca bu dosyadan öğrenilebilir.
///
/// Not: Buradaki bitiş tarihi bilerek okunmuyor. SideStore yenileme yaparken bu dosyayı
/// değiştirmediği için tarih, ilk yenilemeden sonra yanlış olur.
struct SigningProfile: Equatable {
    let appGroups: [String]

    /// Dosya, imzalı bir zarfın içindeki düz bir plist metnidir.
    init?(data: Data) {
        guard
            let start = data.range(of: Data("<?xml".utf8)),
            let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
            let object = try? PropertyListSerialization.propertyList(
                from: data.subdata(in: start.lowerBound..<end.upperBound),
                format: nil
            ),
            let plist = object as? [String: Any]
        else { return nil }

        let entitlements = plist["Entitlements"] as? [String: Any]
        appGroups = entitlements?["com.apple.security.application-groups"] as? [String] ?? []
    }

    static func embedded(in bundle: Bundle = .main) -> SigningProfile? {
        guard
            let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
            let data = try? Data(contentsOf: url)
        else { return nil }
        return SigningProfile(data: data)
    }
}
