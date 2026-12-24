import Foundation

/// Paylaşım eklentisinin uygulamaya "Gelenler'deki şu dosyaları çal" deme yolu.
enum PlayLink {
    static let scheme = "feplay"
    private static let host = "oynat"
    private static let key = "dosya"

    static func url(for fileNames: [String]) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.queryItems = fileNames.map { URLQueryItem(name: key, value: $0) }
        return components.url
    }

    /// Bağlantı FePlay'e ait değilse `nil`.
    static func fileNames(in url: URL) -> [String]? {
        guard
            url.scheme == scheme, url.host() == host,
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        else { return nil }
        return items.filter { $0.name == key }.compactMap(\.value)
    }
}
