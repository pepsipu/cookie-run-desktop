import Foundation

struct AssetLibrary {
    let root: URL
    let cookies: [CookieAsset]

    init() {
        self.init(root: AppResources.url("RuntimeAssets"))
    }

    init(root: URL) {
        self.root = root
        cookies = AssetLibrary.cookieIndex(root: root)
            .map { entry in
                let key = entry.key
                return CookieAsset(
                    key: key,
                    displayName: CookieNameIndex.displayName(for: key),
                    inventoryKey: CookieNameIndex.inventoryKey(for: key),
                    isNamed: CookieNameIndex.hasName(for: key),
                    rarity: entry.rarity,
                    stand: root.appending(path: "cookie_stand/sprites/\(key)_stand.png"),
                    head: root.appending(path: "cookie_head/sprites/\(key)_head.png"),
                    movement: MovementAssets(spine: AssetLibrary.movementSpine(root: root, key: key))
                )
            }
    }

    private static func cookieIndex(root: URL) -> [CookieIndexEntry] {
        let data = try! Data(contentsOf: root.appending(path: "cookie_index.json"))
        return try! JSONDecoder().decode([CookieIndexEntry].self, from: data)
    }

    private static func baseCookieKey(_ key: String) -> String {
        key.replacingOccurrences(of: #"s[0-9]+$"#, with: "", options: .regularExpression)
    }

    private static func movementBundleKey(_ key: String) -> String {
        baseCookieKey(key).replacingOccurrences(of: #"ak[0-9]+$"#, with: "", options: .regularExpression)
    }

    private static func movementSpine(root: URL, key: String) -> SpineAssets {
        let bundleName = "battle_character_\(movementBundleKey(key))"
        let directory = root.appending(path: "\(bundleName)/spine/\(key)")
        return SpineAssets(
            directory: directory,
            skeleton: directory.appending(path: "\(key).skel.bytes"),
            atlas: directory.appending(path: "\(key).atlas.bytes"),
            textureDirectory: root.appending(path: "\(bundleName)/textures"),
            metadata: spineMetadata(directory: directory)
        )
    }

    private static func spineMetadata(directory: URL) -> SpineSkeletonMetadata {
        let data = try! Data(contentsOf: directory.appending(path: "spine_metadata.json"))
        return try! JSONDecoder().decode(SpineSkeletonMetadata.self, from: data)
    }
}

private struct CookieIndexEntry: Decodable {
    let key: String
    let rarity: CookieRarity
}
