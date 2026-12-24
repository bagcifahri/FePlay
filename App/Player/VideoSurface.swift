import AVKit
import SwiftUI

/// Videonun görüntüsünü ekrana yerleştirir. Görüntünün kendisi `VideoScreen` içinde kalıcıdır;
/// dikey ve yatay düzen arasında buradan oraya taşınır.
struct VideoSurface: UIViewRepresentable {
    let screen: VideoScreen

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        place(in: container)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        if screen.view.superview == nil { place(in: container) }
    }

    private func place(in container: UIView) {
        screen.view.frame = container.bounds
        screen.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(screen.view)
    }
}

/// AirPlay ve Bluetooth çıkışını seçme düğmesi.
struct RoutePicker: UIViewRepresentable {
    @Environment(\.accent) private var accent

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.prioritizesVideoDevices = true
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) { view.activeTintColor = UIColor(accent) }
}
