import Foundation

/// Paylaşım eklentisinin bıraktığı dosyalar. Burada kalmazlar; `ShareDelivery` onları Kaydedilenler'e taşır.
@MainActor
final class InboxStore {
    let inbox: Inbox?
    private(set) var items: [InboxItem] = []

    init(inbox: Inbox?) {
        self.inbox = inbox
        inbox?.removeAbandonedCopies()
    }

    func refresh() {
        guard let inbox else { return }
        do {
            items = try inbox.items()
        } catch {
            NSLog("FePlay: paylaşılan dosyalar okunamadı: %@", String(describing: error))
        }
    }

    func delete(_ item: InboxItem) {
        do {
            try inbox?.remove(item)
        } catch {
            NSLog("FePlay: taşınan dosya paylaşım alanından silinemedi: %@", String(describing: error))
        }
        refresh()
    }
}
