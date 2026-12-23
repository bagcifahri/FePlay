#if DEBUG
import SwiftUI

/// Arayüz testleri için Gelenler klasörünü bilinen bir duruma getirir.
enum UITestSupport {
    static var colorScheme: ColorScheme? {
        ProcessInfo.processInfo.arguments.contains("--koyu") ? .dark : nil
    }

    static func prepare(_ inbox: Inbox?) {
        let arguments = ProcessInfo.processInfo.arguments
        let wantsSamples = arguments.contains("--ornek-dosyalar")
        guard let inbox, wantsSamples || arguments.contains("--bos-gelenler") else { return }

        for item in (try? inbox.items()) ?? [] { try? inbox.remove(item) }
        guard wantsSamples else { return }

        let source = FileManager.default.temporaryDirectory.appending(path: "ornek.wav")
        try? silentWAV(seconds: 72).write(to: source)
        _ = try? inbox.add(copying: source, suggestedName: "Sabah kaydı")
        _ = try? inbox.add(copying: source, suggestedName: "Uzun adıyla satıra sığmayan bir röportajın ikinci bölümü")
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
#endif
