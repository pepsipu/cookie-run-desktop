import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBar: StatusBarController!

    func start() {
        AppMenu.install()

        let library = AssetLibrary()
        let manager = ShimejiManager()
        let state = AppState(library: library, manager: manager)
        statusBar = StatusBarController(state: state)
        statusBar.install()

        NSApp.unhide(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.finishLaunching()
delegate.start()
app.run()
