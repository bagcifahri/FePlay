import AVKit
import SwiftUI

/// Videonun görüntüsü. Kontrolleri `PlayerView` çizer.
struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer?

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.player = player
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        view.player = player
    }

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }

        var player: AVPlayer? {
            didSet { if player !== oldValue { attach() } }
        }

        private var isInBackground = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .black
            isAccessibilityElement = false
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(enterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
            center.addObserver(self, selector: #selector(enterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        /// Görüntü ekrana bağlı kalırsa sistem, arka planda videonun sesini de durdurur.
        @objc private func enterBackground() {
            isInBackground = true
            attach()
        }

        @objc private func enterForeground() {
            isInBackground = false
            attach()
        }

        private func attach() {
            (layer as? AVPlayerLayer)?.player = isInBackground ? nil : player
        }
    }
}

/// AirPlay ve Bluetooth çıkışını seçme düğmesi.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = UIColor(named: "AccentColor") ?? .white
        view.prioritizesVideoDevices = true
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
