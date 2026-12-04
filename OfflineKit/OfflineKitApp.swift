import SwiftUI

@main
struct OfflineKitApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("OfflineKit", id: "main") {
            RootView()
                .environment(model)
                .task {
                    model.load()
                    await model.loadCatalog()
                }
        }
        .defaultSize(width: 860, height: 620)
    }
}
