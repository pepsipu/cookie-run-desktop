import Foundation

struct CookieAsset: Identifiable, Equatable {
    let key: String
    let displayName: String
    let inventoryKey: String
    let isNamed: Bool
    let rarity: CookieRarity
    let stand: URL
    let head: URL
    let movement: MovementAssets

    var id: String { key }
    var isEpicDiscovery: Bool { rarity == .epic }
}

struct MovementAssets: Equatable {
    let spine: SpineAssets
}

struct SpineAssets: Equatable {
    let directory: URL
    let skeleton: URL
    let atlas: URL
    let textureDirectory: URL
    let metadata: SpineSkeletonMetadata
}

struct SpineSkeletonMetadata: Decodable, Equatable {
    let defaultMix: Float
    let mixes: [SpineAnimationMix]
    let mixInfos: [SpineMixInfo]
    let animations: [SpineAnimationMetadata]
}

struct SpineAnimationMix: Decodable, Equatable {
    let fromAnimation: String
    let toAnimation: String
    let duration: Float
}

struct SpineMixInfo: Decodable, Equatable {
    let trackIndex: Int
    let mixAnimationKey: String
    let baseAnimationKeys: [String]
    let isLoop: Bool
    let isContinue: Bool
}

struct SpineAnimationMetadata: Decodable, Equatable {
    let name: String
    let offset: Int
    let length: Int
    let duration: Float?
}
