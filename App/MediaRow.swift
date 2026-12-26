import SwiftUI

/// Listelerdeki dosya satırı. VoiceOver tek öğe olarak okur.
struct MediaRow: View {
    static let ownSettingsNote = "özel ayarlı"

    let title: String
    let kind: MediaItem.Kind
    /// Uzunluğu bilinmeyen dosyada `nil`.
    let progress: FileProgress?
    let notes: [String]

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: kind.symbol)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(minWidth: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                if progress != nil || !notes.isEmpty {
                    Text(detail(progress?.text))
                        .font(.subheadline)
                        .accessibilityLabel(detail(progress?.spoken))
                }
            }
            .foregroundStyle(Color.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func detail(_ progress: String?) -> String {
        ([progress].compactMap { $0 } + notes).joined(separator: ", ")
    }
}
