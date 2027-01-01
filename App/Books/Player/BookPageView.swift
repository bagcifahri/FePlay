import SwiftUI

/// Numarası yazılan sayfaya gider.
struct BookPageView: View {
    let player: PlayerController

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTyping: Bool
    @State private var number = ""
    @State private var error: String?
    /// Ekran açıldığında okunan sayfa.
    @State private var current: Int?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Sayfa numarası", text: $number)
                        .accessibilityLabel("Sayfa numarası")
                        .keyboardType(.numberPad)
                        .focused($isTyping)
                        .onSubmit(go)
                    Button("Sayfaya git", systemImage: "arrow.forward.circle", action: go)
                        .disabled(number.allSatisfy(\.isWhitespace) || player.book == nil)
                    if let error { Label(error, systemImage: "exclamationmark.triangle.fill") }
                } footer: {
                    if let book = player.book {
                        Text(summary(of: book)).foregroundStyle(Color.primary)
                    }
                }
            }
            .navigationTitle("Gidilecek sayfa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
            }
            .onAppear {
                current = player.book.map { $0.page(at: $0.offset(at: player.time)) }
                isTyping = true
            }
            .onChange(of: number) { error = nil }
        }
        .accessibilityAction(.magicTap) { player.toggle() }
    }

    private func summary(of book: Book) -> String {
        "Bu belgede \(book.hasOwnPages ? "" : "yaklaşık ")\(book.pageStarts.count) sayfa var."
            + (current.map { " Şu an \($0). sayfadasın." } ?? "")
    }

    private func go() {
        guard let book = player.book else { return }
        if let page = Int(number.trimmingCharacters(in: .whitespaces)), player.go(toPage: page) {
            dismiss()
        } else {
            let text = "1 ile \(book.pageStarts.count) arasında bir sayı yaz."
            error = text
            Announcer.say(text)
        }
    }
}
