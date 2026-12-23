import SwiftUI

@main
struct FePlayApp: App {
    @State private var store: InboxStore

    init() {
        let store = InboxStore(inbox: SharedStorage.inbox())
        #if DEBUG
        UITestSupport.prepare(store.inbox)
        #endif
        _store = State(initialValue: store)
    }

    var body: some Scene {
        WindowGroup {
            HomeView(store: store)
                #if DEBUG
                .preferredColorScheme(UITestSupport.colorScheme)
                #endif
        }
    }
}
