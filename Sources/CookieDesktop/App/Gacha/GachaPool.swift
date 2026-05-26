struct GachaPool {
    private let weightedEntries: [(cookie: CookieAsset, weight: Double)]
    private let totalWeight: Double

    init(cookies: [CookieAsset]) {
        let baseCookies = cookies.filter { $0.isNamed && $0.key == $0.inventoryKey }
        let groups = CookieRarity.pullRarities.map { rarity in
            (rarity: rarity, cookies: baseCookies.filter { $0.rarity == rarity })
        }
        .filter {
            !$0.cookies.isEmpty
        }

        weightedEntries = groups.flatMap { group in
            group.cookies.map { ($0, group.rarity.collectionWeight / Double(group.cookies.count)) }
        }
        totalWeight = weightedEntries.reduce(0) { $0 + $1.weight }
    }

    func pull() -> CookieAsset {
        let roll = Double.random(in: 0..<totalWeight)
        var cursor = 0.0

        let entry = weightedEntries.first { entry in
            cursor += entry.weight
            return roll < cursor
        }!
        return entry.cookie
    }
}

private extension CookieRarity {
    static let pullRarities: [CookieRarity] = [
        .witch,
        .beast,
        .ancient,
        .ancientAwakening,
        .legendary,
        .dragon,
        .superEpic,
        .epic,
        .rare,
        .common,
        .special,
        .guest,
        .collaboration,
    ]

    var collectionWeight: Double {
        switch self {
        case .witch:
            return 1.0
        case .beast:
            return 0.1113
        case .ancient:
            return 0.236
        case .ancientAwakening:
            return 0.1855
        case .legendary:
            return 0.3304
        case .dragon:
            return 0.0472
        case .superEpic:
            return 0.432
        case .epic:
            return 3.0606
        case .rare:
            return 5.2108
        case .common:
            return 8.9775
        case .special, .guest, .collaboration:
            return 1.0
        case .unlisted:
            return 0
        }
    }
}
