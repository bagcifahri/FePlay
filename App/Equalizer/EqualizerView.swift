import SwiftUI

/// Hazır ayarlar, ses yükseltme ve bantlar. Değişiklik çalan sese hemen yansır.
struct EqualizerView: View {
    @Bindable var settings: AppSettings

    var body: some View {
        let equalizer = settings.equalizer
        List {
            Section {
                ForEach(EqualizerSettings.Preset.allCases, id: \.self) { preset in
                    CheckRow(title: preset.title, isSelected: equalizer.preset == preset) {
                        settings.values.equalizer.preset = preset
                    }
                }
            } header: { header("Hazır ayarlar") }
            Section {
                ForEach(EqualizerSettings.Boost.allCases, id: \.self) { boost in
                    CheckRow(title: boost.title, isSelected: equalizer.boost == boost) {
                        settings.values.equalizer.boost = boost
                    }
                }
            } header: { header("Ses yükseltme") } footer: {
                footer("Kısık kayıtlar içindir; ses telefonun en yüksek düzeyinin üstüne çıkar.")
            }
            Section {
                ForEach(Array(zip(EqualizerSettings.frequencies.indices, EqualizerSettings.frequencies)), id: \.0) { index, frequency in
                    BandRow(frequency: frequency, gain: equalizer.gains[index]) {
                        settings.values.equalizer.set($0, forBand: index)
                    }
                }
            } header: { header("Bantlar") } footer: {
                footer("Bir bandı değiştirince seçili ayar “Kendi ayarım” olur.")
            }
        }
        .navigationTitle("Ekolayzer")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func header(_ title: String) -> some View { Text(title).foregroundStyle(Color.primary) }
    private func footer(_ text: String) -> some View { Text(text).foregroundStyle(Color.primary) }
}

/// Oynatıcıdan açılan hâli.
struct EqualizerSheet: View {
    let settings: AppSettings

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            EqualizerView(settings: settings)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } }
                }
        }
    }
}

private struct BandRow: View {
    let frequency: Double
    let gain: Double
    let onChange: (Double) -> Void

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(EqualizerSettings.shortName(of: frequency)).font(.headline)
                Spacer()
                Text(EqualizerSettings.shortText(gain)).font(.subheadline.monospacedDigit())
            }
            Slider(value: Binding(get: { gain }, set: { if $0 != gain { onChange($0) } }), in: EqualizerSettings.limits, step: 1)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(EqualizerSettings.spokenName(of: frequency))
        .accessibilityValue(EqualizerSettings.spokenText(gain))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(gain + 1)
            case .decrement: onChange(gain - 1)
            @unknown default: break
            }
        }
    }
}
