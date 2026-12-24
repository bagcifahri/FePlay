import Foundation

/// Uygulamanın dosyalarının kapladığı yer, bayt olarak.
struct StorageUsage: Equatable, Sendable {
    let saved: Int64
    let inbox: Int64
    let temporary: Int64

    static func size(of directory: URL?) -> Int64 {
        guard
            let directory,
            let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
        else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            // Liste gibi küçük uygulama kayıtları dosya sayılmaz.
            if values?.isRegularFile == true, file.pathExtension != "json" { total += Int64(values?.fileSize ?? 0) }
        }
        return total
    }
}
