import CoreGraphics

@MainActor
final class AppState {
    let library: AssetLibrary
    let manager: ShimejiManager
    var spawnPointProvider: (() -> CGPoint?)?
    private let pool: GachaPool

    init(library: AssetLibrary, manager: ShimejiManager) {
        self.library = library
        self.manager = manager
        pool = GachaPool(cookies: library.cookies)
    }

    func pull() {
        summon(pool.pull())
    }

    func summon(_ cookie: CookieAsset) {
        manager.spawn(cookie, at: spawnPointProvider?())
    }
}
