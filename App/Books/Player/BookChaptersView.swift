import SwiftUI

/// Kitabın bölümleri: adı, sayfası ve kitabın yüzde kaçında olduğu.
struct BookChaptersView: View {
    let player: PlayerController

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    /// Okunan bölüm. Liste her sözcükte yeniden çizilmesin diye oynatıcıdan saniyede bir alınır.
    @State private var current: Book.Chapter?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                list
                    .task {
                        if let reading { proxy.scrollTo(reading.id, anchor: .center) }
                        while !Task.isCancelled {
                            if current != reading { current = reading }
                            try? await Task.sleep(for: .seconds(1))
                        }
                    }
            }
            .navigationTitle("Bölümler")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Bölüm ara")
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } }
            }
        }
        .accessibilityAction(.magicTap) { player.toggle() }
    }

    private var list: some View {
        let query = search.trimmingCharacters(in: .whitespaces)
        let all = player.book?.chapters ?? []
        let chapters = query.isEmpty ? all : all.filter { $0.title.matches(search: query) }
        return List {
            if chapters.isEmpty {
                Text(all.isEmpty ? "Bu belgede bölüm bilgisi yok." : "Aramaya uyan bölüm yok.")
            }
            if let book = player.book {
                ForEach(chapters) { chapter in
                    Button {
                        player.go(to: chapter)
                        dismiss()
                    } label: { row(chapter, in: book) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Bu bölüme gider.")
                }
            }
        }
    }

    private func row(_ chapter: Book.Chapter, in book: Book) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(chapter.title).font(.headline)
            Text("Sayfa \(book.page(at: chapter.start)), yüzde \(book.percent(at: chapter.start))").font(.subheadline)
            if chapter == current {
                Label("Şu an bu bölümdesin", systemImage: "speaker.wave.2.fill").font(.subheadline.bold())
            }
        }
        .foregroundStyle(Color.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var reading: Book.Chapter? { player.book.flatMap { $0.chapter(at: $0.offset(at: player.time)) } }
}
