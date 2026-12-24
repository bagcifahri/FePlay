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
            #if DEBUG
            Group {
                if UITestSupport.showsShareScreen { ShareScreenSample() } else { RootView(model: model) }
            }
            .preferredColorScheme(UITestSupport.colorScheme ?? model.settings.theme.colorScheme)
            .onAppear { UITestSupport.listenForIncoming(model) }
            #else
            RootView(model: model)
                .preferredColorScheme(model.settings.theme.colorScheme)
            #endif
        }
    }
}
