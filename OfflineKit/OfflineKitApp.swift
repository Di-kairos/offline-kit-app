import SwiftUI

@main
struct OfflineKitApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("OfflineKit", id: "main") {
            RootView()
                .environment(model)
                .task {
                    model.load()
                    // Очередь не ждёт каталог: недокачанное продолжается и при зависшей сети.
                    async let queue: Void = model.downloads.start()
                    await model.loadCatalog()
                    await queue
                }
        }
        .defaultSize(width: 860, height: 620)
    }
}

/// Закрыл окно — загрузка идёт дальше (SPEC §3): приложение не выходит с последним окном.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
