import XCTest
@testable import CookieDesktop

final class AssetLibraryTests: XCTestCase {
    func testPackagedRuntimeAssetsLoad() {
        let library = AssetLibrary()
        let candyApple = library.cookies.first { $0.key == "cookie0621" }!

        XCTAssertEqual(library.cookies.count, 223)
        XCTAssertEqual(candyApple.displayName, "Candy Apple Cookie")
        XCTAssertEqual(candyApple.rarity, .epic)
        XCTAssertEqual(library.cookies.first { $0.key == "cookie0138" }!.rarity, .dragon)
        XCTAssertEqual(library.cookies.first { $0.key == "cookie0506" }!.rarity, .ancient)
        XCTAssertEqual(library.cookies.first { $0.key == "cookie0506ak01" }!.rarity, .ancientAwakening)
        XCTAssertEqual(library.cookies.first { $0.key == "cookie0109" }!.rarity, .witch)
        XCTAssertTrue(library.cookies.allSatisfy(\.isNamed))
        XCTAssertTrue(library.cookies.allSatisfy { FileManager.default.fileExists(atPath: $0.stand.path) })
        XCTAssertTrue(library.cookies.allSatisfy { FileManager.default.fileExists(atPath: $0.head.path) })
        XCTAssertTrue(FileManager.default.fileExists(atPath: candyApple.movement.spine.skeleton.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: candyApple.movement.spine.atlas.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: candyApple.movement.spine.textureDirectory.appending(path: "cookie0621.png").path))
    }

    func testCookieNamesUseVerifiedInternalIds() {
        let library = AssetLibrary()

        XCTAssertEqual(library.cookies.first { $0.key == "cookie0001" }!.displayName, "GingerBrave")
        XCTAssertEqual(library.cookies.first { $0.key == "cookie0166" }!.displayName, "Croissant Cookie")
        XCTAssertEqual(library.cookies.first { $0.key == "cookie0506ak01" }!.displayName, "Pure Vanilla Cookie (Compassionate)")
        XCTAssertEqual(library.cookies.first { $0.key == "cookie3001" }!.displayName, "Kelp Cookie")
    }

    func testGachaPoolCanPullPackagedCookies() {
        let library = AssetLibrary()
        let pool = GachaPool(cookies: library.cookies)

        let pulled = (0..<50).map { _ in pool.pull() }

        XCTAssertEqual(pulled.count, 50)
        XCTAssertTrue(pulled.allSatisfy { FileManager.default.fileExists(atPath: $0.stand.path) })
        XCTAssertTrue(pulled.allSatisfy(\.isNamed))
        XCTAssertTrue(pulled.allSatisfy { $0.key == $0.inventoryKey })
    }

    func testProblemCookiesHaveAllAtlasTexturePagesPackaged() throws {
        let library = AssetLibrary()

        try ["cookie0109", "cookie0647", "cookie0534", "cookie0015"].forEach { key in
            let spine = library.cookies.first { $0.key == key }!.movement.spine
            let pages = try atlasPages(spine.atlas)
            XCTAssertFalse(pages.isEmpty, key)
            XCTAssertTrue(pages.allSatisfy { page in
                FileManager.default.fileExists(atPath: spine.textureDirectory.appending(path: page).path)
            }, key)
        }
    }

    func testMovementSpineLoadsCookieSpecificMixMetadata() {
        let library = AssetLibrary()
        let pancake = library.cookies.first { $0.key == "cookie0069" }!.movement.spine.metadata
        let wizard = library.cookies.first { $0.key == "cookie0025" }!.movement.spine.metadata
        let burningSpice = library.cookies.first { $0.key == "cookie0602" }!.movement.spine.metadata
        let darkEnchantress = library.cookies.first { $0.key == "cookie0109" }!.movement.spine.metadata

        XCTAssertEqual(pancake.defaultMix, 0)
        XCTAssertTrue(pancake.mixes.isEmpty)
        XCTAssertTrue(pancake.mixInfos.isEmpty)
        XCTAssertEqual(wizard.defaultMix, 0)
        XCTAssertTrue(wizard.mixes.isEmpty)
        XCTAssertTrue(wizard.mixInfos.isEmpty)
        XCTAssertEqual(burningSpice.defaultMix, 0)
        XCTAssertEqual(burningSpice.mixes.count, 14)
        XCTAssertEqual(burningSpice.mixes.first { $0.fromAnimation == "battle_idle" && $0.toAnimation == "skill2" }!.duration, 0.05, accuracy: 0.000001)
        XCTAssertEqual(burningSpice.mixInfos.map(\.trackIndex), [20, 21, 22])
        XCTAssertTrue(burningSpice.mixInfos.first { $0.mixAnimationKey == "fx_f_mix" }!.baseAnimationKeys.contains("touch"))
        XCTAssertEqual(darkEnchantress.defaultMix, 0)
        XCTAssertTrue(darkEnchantress.mixes.isEmpty)
        XCTAssertEqual(darkEnchantress.mixInfos.map(\.trackIndex), [20, 21, 22])
        XCTAssertTrue(darkEnchantress.mixInfos.first { $0.mixAnimationKey == "fx_mix" }!.baseAnimationKeys.contains("touch"))
        XCTAssertTrue(darkEnchantress.mixInfos.first { $0.mixAnimationKey == "q_fx_mix" }!.baseAnimationKeys.contains("pickup"))
        XCTAssertTrue(darkEnchantress.mixInfos.first { $0.mixAnimationKey == "q_fx_mix" }!.baseAnimationKeys.contains("drop"))
    }

    @MainActor
    func testSpineRuntimeUsesCookieSpecificMixDurations() {
        let library = AssetLibrary()

        XCTAssertEqual(SpineAnimationDiagnostics.mixDuration(assets: library.cookies.first { $0.key == "cookie0069" }!.movement.spine, from: "walk", to: "touch"), 0, accuracy: 0.000001)
        XCTAssertEqual(SpineAnimationDiagnostics.mixDuration(assets: library.cookies.first { $0.key == "cookie0025" }!.movement.spine, from: "idle", to: "touch"), 0, accuracy: 0.000001)
        XCTAssertEqual(SpineAnimationDiagnostics.mixDuration(assets: library.cookies.first { $0.key == "cookie0602" }!.movement.spine, from: "idle", to: "touch"), 0, accuracy: 0.000001)
        XCTAssertEqual(SpineAnimationDiagnostics.mixDuration(assets: library.cookies.first { $0.key == "cookie0109" }!.movement.spine, from: "idle", to: "touch"), 0, accuracy: 0.000001)
        XCTAssertEqual(SpineAnimationDiagnostics.mixDuration(assets: library.cookies.first { $0.key == "cookie0602" }!.movement.spine, from: "battle_idle", to: "skill2"), 0.05, accuracy: 0.000001)
    }

    private func atlasPages(_ atlas: URL) throws -> [String] {
        try String(contentsOf: atlas)
            .split(separator: "\n")
            .map(String.init)
            .filter { !$0.hasPrefix(" ") && $0.hasSuffix(".png") }
    }
}
