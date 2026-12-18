import SwiftUI

@main
struct OfflineKitApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Digital Ark", id: "main") {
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
    /// `-appearance dark|light` в аргументах запуска — снимки обеих тем (стор, проверки), иначе как в macOS.
    func applicationWillFinishLaunching(_ notification: Notification) {
        switch UserDefaults.standard.string(forKey: "appearance") {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
