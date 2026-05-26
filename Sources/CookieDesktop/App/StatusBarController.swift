import AppKit

@MainActor
final class StatusBarController: NSObject {
    private let state: AppState
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(state: AppState) {
        self.state = state
        super.init()
        state.spawnPointProvider = { [weak self] in
            self?.spawnPoint
        }
    }

    func install() {
        let button = statusItem.button!
        button.image = statusIcon()
        button.imagePosition = .imageOnly
        button.toolTip = "Cookie Oven"
        statusItem.menu = menu()
    }

    @objc private func pull() {
        state.pull()
    }

    @objc private func summonCookie(_ item: NSMenuItem) {
        let key = item.representedObject as! String
        let cookie = state.library.cookies.first { $0.key == key }!
        state.summon(cookie)
    }

    @objc private func dismissCookies() {
        state.manager.dismissAll()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private var spawnPoint: CGPoint {
        let frame = statusFrame
        return CGPoint(x: frame.midX, y: frame.minY)
    }

    private var statusFrame: CGRect {
        let button = statusItem.button!
        return button.window!.convertToScreen(button.frame)
    }

    private func menu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(item("Pull", #selector(pull)))
        menu.addItem(summonItem())
        menu.addItem(.separator())
        menu.addItem(item("Dismiss Cookies", #selector(dismissCookies), key: "d"))
        menu.addItem(.separator())
        menu.addItem(item("Quit CookieDesktop", #selector(quit), key: "q"))
        return menu
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func summonItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Summon", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        CookieRarity.allCases.forEach { rarity in
            let cookies = state.library.cookies
                .filter { $0.isNamed && $0.key == $0.inventoryKey && $0.rarity == rarity }
                .sorted {
                    $0.displayName == $1.displayName
                        ? $0.key < $1.key : $0.displayName < $1.displayName
                }

            if !cookies.isEmpty {
                let categoryItem = NSMenuItem(
                    title: rarity.rawValue, action: nil, keyEquivalent: "")
                let categoryMenu = NSMenu()
                cookies.forEach { categoryMenu.addItem(cookieItem($0)) }
                categoryItem.submenu = categoryMenu
                menu.addItem(categoryItem)
            }
        }
        item.submenu = menu
        return item
    }

    private func cookieItem(_ cookie: CookieAsset) -> NSMenuItem {
        let item = item(cookie.displayName, #selector(summonCookie(_:)))
        item.representedObject = cookie.key
        item.image = cookieHead(cookie)
        return item
    }

    private func cookieHead(_ cookie: CookieAsset) -> NSImage {
        let image = NSImage(contentsOf: cookie.head)!
        image.size = NSSize(width: 18, height: 18)
        return image
    }

    private func statusIcon() -> NSImage {
        let url = AppResources.url("MenuBarIconTemplate.png")
        let image = NSImage(contentsOf: url)!
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }
}
