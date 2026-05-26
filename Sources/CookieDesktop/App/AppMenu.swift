import AppKit

enum AppMenu {
    @MainActor
    static func install() {
        let main = NSMenu()
        let app = NSMenuItem()
        main.addItem(app)

        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "Quit CookieDesktop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        app.submenu = appMenu

        NSApp.mainMenu = main
    }
}
