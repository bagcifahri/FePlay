import Foundation
import MobileVLCKit

/// VLC'nin ilk açılışı. Uzun sürebildiği için ana iş parçacığını (ve VoiceOver'ı) bekletmeden yapılır.
enum VLCRuntime {
    /// VLCKit ortak kitaplığını kurarken bu anahtardaki seçenekleri kullanır.
    private static let optionsKey = "VLCParams"

    private static let options = [
        // VLCKit'in kendi varsayılanları.
        "--no-color", "--no-osd", "--no-video-title-show", "--no-snapshot-preview", "--http-reconnect",
        "--text-renderer=freetype", "--avi-index=3", "--audio-resampler=soxr",
        // Dokunmaları uygulama karşılar.
        "--no-mouse-events",
        // Altyazı ayrı bir aşamada ele alınacak; kapatma düğmesi yokken kendiliğinden görünmesin.
        "--no-spu", "--no-sub-autodetect-file",
        // Ekolayzerin bantları, `EqualizerSettings` gibi birer oktav arayla olsun.
        "--no-equalizer-vlcfreqs",
    ]

    private static let preparation = Task.detached(priority: .userInitiated) {
        UserDefaults.standard.register(defaults: [optionsKey: options])
        _ = VLCLibrary.shared()
        keepAudioSessionOpen()
    }

    static func prepare() async { await preparation.value }

    /// VLC her duraklatmada ses oturumunu kapatıyor. Bu, VoiceOver'ın sesini de kesebilir; oturumu
    /// `AudioSessionCoordinator` yönetmeli. VLC, kendi listesinde başka bir ses çıkışı varsa oturumu
    /// kapatmadığı için listeye hiç çıkmayan bir üye eklenir.
    private static func keepAudioSessionOpen() {
        typealias Getter = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
        let shared = NSSelectorFromString("sharedInstance")
        let add = NSSelectorFromString("addAoutInstance:")
        guard
            let manager = NSClassFromString("SessionManager"), Bundle(for: manager) == Bundle(for: VLCLibrary.self),
            let getter = class_getClassMethod(manager, shared).map(method_getImplementation),
            let instance = unsafeBitCast(getter, to: Getter.self)(manager, shared)?.takeUnretainedValue() as? NSObject,
            instance.responds(to: add)
        else {
            NSLog("FePlay: VLC'nin ses oturumu yöneticisi bulunamadı")
            return
        }
        instance.perform(add, with: NSObject())
        isAudioSessionKept = true
    }

    /// VLCKit güncellenince bu yolun hâlâ çalıştığını testler denetler.
    private(set) static var isAudioSessionKept = false
}
