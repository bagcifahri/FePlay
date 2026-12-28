import SwiftUI

/// Zaman çubuğunun sürüklenen parçası.
///
/// SwiftUI'ın `Slider`'ı, VoiceOver ile sürüklenince parmağın kalktığını bildirmeyebiliyor; seçilen yere gidilmiyordu.
/// Burada bırakılış UIKit'ten dinlenir, hiç bildirilmezse de çubuk durunca kendimiz anlarız.
struct SeekSlider: UIViewRepresentable {
    let value: Double
    let end: Double
    let onMove: (Double) -> Void
    let onRelease: (Double) -> Void
    /// Çubuğun gösterdiği değerin okunuşu.
    var spoken: (Double) -> String = TimeText.spoken

    func makeUIView(context: Context) -> SeekSliderControl { SeekSliderControl() }

    func updateUIView(_ slider: SeekSliderControl, context: Context) {
        slider.spoken = spoken
        slider.onMove = onMove
        slider.onRelease = onRelease
        slider.isEnabled = context.environment.isEnabled
        slider.show(value, of: end)
    }
}

final class SeekSliderControl: UISlider {
    var spoken: (Double) -> String = TimeText.spoken
    var onMove: ((Double) -> Void)?
    var onRelease: ((Double) -> Void)?

    /// Parmağın götürdüğü ama henüz gidilmeyen konum.
    private var pending: Double?
    private var settling: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        minimumTrackTintColor = .white
        addTarget(self, action: #selector(moved), for: .valueChanged)
        addTarget(self, action: #selector(letGo), for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// VoiceOver sürüklerken sistemin hesapladığı yüzde yerine seçilen yeri okusun.
    override var accessibilityValue: String? {
        get { spoken(Double(value)) }
        set {}
    }

    /// Kullanıcı çubuğu tutarken oynatmanın ilerlemesi çubuğu yerinden oynatmaz.
    func show(_ position: Double, of end: Double) {
        guard !isTracking, pending == nil else { return }
        maximumValue = Float(end)
        value = Float(position)
    }

    @objc private func moved() {
        let position = Double(value)
        pending = position
        onMove?(position)
        settling?.cancel()
        settling = Task { [weak self] in
            repeat {
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
            } while self?.isTracking == true
            self?.letGo()
        }
    }

    @objc private func letGo() {
        settling?.cancel()
        settling = nil
        guard let position = pending else { return }
        pending = nil
        onRelease?(position)
    }
}
