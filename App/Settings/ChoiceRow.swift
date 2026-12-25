import SwiftUI

/// Ayarlardaki seçenekli satır: adı ve seçili değeri alt alta gösterir, dokununca seçenekleri açar.
struct ChoiceRow<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String
    /// Verilirse listeye "Özel süre" eklenir; saniyeyi değere çevirir.
    var custom: ((Int) -> Value)?
    /// Verilirse seçeneğin yanında rengi gösterilir.
    var swatch: ((Value) -> Color)?
    /// Verilirse seçeneklerin başına "Genel ayar" eklenir.
    var general: GeneralChoice<Value>?

    var body: some View {
        NavigationLink {
            ChoiceList(
                title: title, selection: $selection, options: options, label: label,
                custom: custom, swatch: swatch, general: general
            )
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(GeneralChoice.summary(label, of: selection, general: general)).font(.subheadline)
            }
            .foregroundStyle(Color.primary)
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }
}

private struct ChoiceList<Value: Hashable>: View {
    static var customLimits: ClosedRange<Int> { 1...600 }

    let title: String
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String
    let custom: ((Int) -> Value)?
    let swatch: ((Value) -> Color)?
    let general: GeneralChoice<Value>?

    @Environment(\.dismiss) private var dismiss
    @State private var isAskingCustom = false
    @State private var isInvalid = false
    @State private var text = ""

    var body: some View {
        // Genel ayar izlenirken aynı değerdeki seçenek seçili sayılmaz.
        let isGeneral = general?.isUsed == true
        List {
            if let general {
                row("Genel ayar: \(label(general.value))", isSelected: isGeneral) {
                    general.use()
                    dismiss()
                }
            }
            ForEach(options, id: \.self) { option in
                row(label(option), color: swatch?(option), isSelected: option == selection && !isGeneral) { choose(option) }
            }
            if custom != nil {
                let isSelected = !options.contains(selection) && !isGeneral
                row(isSelected ? "Özel süre: \(label(selection))" : "Özel süre", isSelected: isSelected) {
                    text = ""
                    isAskingCustom = true
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .alert("Özel süre", isPresented: $isAskingCustom) {
            TextField("Saniye", text: $text).keyboardType(.numberPad)
            Button("Kaydet") {
                if let custom, let seconds = Int(text), Self.customLimits.contains(seconds) {
                    choose(custom(seconds))
                } else {
                    isInvalid = true
                }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Kaç saniye olsun?")
        }
        .alert("Bu süre kullanılamaz", isPresented: $isInvalid) {
            Button("Tamam") {}
        } message: {
            Text("1 ile 600 arasında bir sayı yaz.")
        }
    }

    private func choose(_ value: Value) {
        selection = value
        dismiss()
    }

    private func row(_ title: String, color: Color? = nil, isSelected: Bool, action: @escaping () -> Void) -> some View {
        CheckRow(title: title, color: color, isSelected: isSelected, action: action)
    }
}

/// Seçiliyken yanında onay işareti duran satır.
struct CheckRow: View {
    let title: String
    var color: Color?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let color { Image(systemName: "circle.fill").foregroundStyle(color).accessibilityHidden(true) }
                Text(title).foregroundStyle(Color.primary).frame(maxWidth: .infinity, alignment: .leading)
                if isSelected { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
