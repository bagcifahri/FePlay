import Foundation
import Observation

@MainActor
@Observable
final class InboxStore {
    let inbox: Inbox?
    private(set) var items: [InboxItem] = []
    var errorMessage: String?

    init(inbox: Inbox?) {
        self.inbox = inbox
        inbox?.removeAbandonedCopies()
    }

    func refresh() {
        guard let inbox else { return }
        do {
            items = try inbox.items()
        } catch {
            errorMessage = "Gelenler okunamadı. \(error.localizedDescription)"
        }
    }

    func delete(_ item: InboxItem) {
        do {
            try inbox?.remove(item)
        } catch {
            errorMessage = "\(item.name) silinemedi. \(error.localizedDescription)"
        }
        refresh()
    }
}
