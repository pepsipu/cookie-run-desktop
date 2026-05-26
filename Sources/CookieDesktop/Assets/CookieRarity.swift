import Foundation

enum CookieRarity: String, CaseIterable, Decodable, Identifiable {
    case witch = "Witch"
    case beast = "Beast"
    case ancient = "Ancient"
    case ancientAwakening = "Ancient Awakening"
    case legendary = "Legendary"
    case dragon = "Dragon"
    case superEpic = "Super Epic"
    case epic = "Epic"
    case rare = "Rare"
    case common = "Common"
    case special = "Special"
    case guest = "Guest"
    case collaboration = "Collaboration"
    case unlisted = "Unlisted"

    var id: String { rawValue }
}
