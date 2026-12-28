import Observation
import SwiftUI

/// Belgede arama. Pencere kapanınca sonuçlar kaybolmaz; sıradaki sonuca yeniden aramadan gidilir.
@MainActor
@Observable
final class BookSearch {
    nonisolated static let limit = 500

    var query = ""
    private(set) var matches: [Book.Match] = []
    /// Sonuçları gösterilen söz; henüz aranmadıysa `nil`.
    private(set) var searched: String?
    private(set) var isSearching = false
    @ObservationIgnored private weak var book: Book?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Başka bir kitap açıldıysa eski sonuçlar silinir.
    func show(_ book: Book?) {
        guard book !== self.book else { return }
        task?.cancel()
        self.book = book
        query = ""
        matches = []
        searched = nil
        isSearching = false
    }

    func run() {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let book, !query.isEmpty else { return }
        task?.cancel()
        isSearching = true
        task = Task {
            let search = Task.detached { book.search(query, limit: Self.limit) }
            let found = await withTaskCancellationHandler { await search.value } onCancel: { search.cancel() }
            guard !Task.isCancelled else { return }
            matches = found
            searched = query
            isSearching = false
            Announcer.say(summary)
        }
    }

    var summary: String {
        switch matches.count {
        case 0: "Sonuç yok"
        case Self.limit...: "İlk \(Self.limit) sonuç gösteriliyor"
        default: "\(matches.count) sonuç"
        }
    }
}

struct BookSearchView: View {
    let player: PlayerController
    @Bindable var search: BookSearch

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Aranacak söz", text: $search.query)
                        .accessibilityLabel("Aranacak söz")
                        .focused($isTyping)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .onSubmit { search.run() }
                    Button("Ara", systemImage: "magnifyingglass") {
                        isTyping = false
                        search.run()
                    }
                    .disabled(search.query.allSatisfy(\.isWhitespace) || search.isSearching)
                }
                if let book = player.book, let searched = search.searched {
                    Section {
                        ForEach(search.matches) { match in
                            Button {
                                player.seek(to: book.time(at: match.start))
                                dismiss()
                            } label: { row(match, in: book) }
                                .buttonStyle(.plain)
                                .accessibilityHint("Bu yere gider.")
                        }
                    } header: {
                        Text("“\(searched)” için \(search.summary.lowercased(with: Locale(identifier: "tr_TR")))")
                            .foregroundStyle(Color.primary)
                            .textCase(nil)
                    }
                }
            }
            .navigationTitle("Belgede ara")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } }
            }
            .onAppear {
                search.show(player.book)
                if search.searched == nil { isTyping = true }
            }
        }
        .accessibilityAction(.magicTap) { player.toggle() }
    }

    private func row(_ match: Book.Match, in book: Book) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(match.snippet)
            Text("Sayfa \(book.page(at: match.start)), yüzde \(book.percent(at: match.start))").font(.subheadline)
        }
        .foregroundStyle(Color.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
