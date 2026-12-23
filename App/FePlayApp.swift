import SwiftUI

@main
struct FePlayApp: App {
    @State private var model: AppModel

    init() {
        #if DEBUG
        UITestSupport.prepare(SharedStorage.inbox())
        #endif
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        WindowGroup {
            HomeView(model: model)
                #if DEBUG
                .preferredColorScheme(UITestSupport.colorScheme)
                #endif
        }
    }
}
