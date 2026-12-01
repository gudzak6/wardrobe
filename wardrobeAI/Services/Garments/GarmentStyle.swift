import SwiftUI
import UIKit

enum GarmentKind: String, CaseIterable, Identifiable {
    case tShirt, polo, rugby, buttonDown, sweater, cardigan, hoodie, sweatshirt
    case utilityJacket, bomber, denimJacket, overcoat, blazer
    case jeans, chinos, dressTrousers, shorts
    case sneakers, loafers, boots

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tShirt: "T-shirt"
        case .polo: "Polo shirt"
        case .rugby: "Rugby shirt"
        case .buttonDown: "Button-down shirt"
        case .sweater: "Sweater"
        case .cardigan: "Cardigan"
        case .hoodie: "Hoodie"
        case .sweatshirt: "Sweatshirt"
        case .utilityJacket: "Utility jacket"
        case .bomber: "Bomber jacket"
        case .denimJacket: "Denim jacket"
        case .overcoat: "Overcoat"
        case .blazer: "Blazer"
        case .jeans: "Jeans"
        case .chinos: "Chinos"
        case .dressTrousers: "Dress trousers"
        case .shorts: "Shorts"
        case .sneakers: "Sneakers"
        case .loafers: "Loafers"
        case .boots: "Boots"
        }
    }

    /// Template file in `Resources/Garments`.
    var templateName: String? {
        switch self {
        case .tShirt: "garment-tshirt"
        case .polo: "garment-polo"
        case .rugby: "garment-rugby"
        case .buttonDown: "garment-button-down"
        case .sweater: "garment-sweater"
        case .cardigan: "garment-cardigan"
        case .hoodie: "garment-hoodie"
        case .sweatshirt: "garment-sweatshirt"
        case .utilityJacket: "garment-utility-jacket"
        case .bomber: "garment-bomber"
        case .denimJacket: "garment-denim-jacket"
        case .overcoat: "garment-overcoat"
        case .blazer: "garment-blazer"
        case .jeans: "garment-jeans"
        case .chinos: "garment-chinos"
        case .dressTrousers: "garment-dress-trousers"
        case .shorts: "garment-shorts"
        case .sneakers: "garment-sneakers"
        case .loafers: "garment-loafers"
        case .boots: "garment-boots"
        }
    }

    var isShoe: Bool { self == .sneakers || self == .loafers || self == .boots }

    static func classify(_ item: ClothingItem) -> GarmentKind? {
        let name = item.name.lowercased()
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        switch item.category {
        case .tops:
            if has("rugby") { return .rugby }
            if has("cardigan") { return .cardigan }
            if has("hoodie", "hooded") { return .hoodie }
            let shirtCollar = ["camp", "cuban", "point", "spread", "button-down", "buttondown"]
            if item.subcategory != .polo, !has("polo"), shirtCollar.contains(where: (item.collarType ?? "").lowercased().contains) {
                return .buttonDown
            }
            switch item.subcategory {
            case .polo: return .polo
            case .buttonDown: return .buttonDown
            case .sweater: return .sweater
            case .sweatshirt: return .sweatshirt
            case .tShirt, .henley: return .tShirt
            default:
                let collar = (item.collarType ?? item.neckline ?? "").lowercased()
                if collar.contains("crew") || collar.contains("henley") || has("t-shirt", "tee") { return .tShirt }
                if has("sweatshirt", "pullover") { return .sweatshirt }
                if has("sweater", "knit") { return .sweater }
                return has("shirt") ? .buttonDown : nil
            }
        case .bottoms:
            if has("shorts") { return .shorts }
            switch item.subcategory {
            case .jeans: return .jeans
            case .chinos: return .chinos
            case .trousers: return .dressTrousers
            default: return has("jean", "denim") ? .jeans : has("chino") ? .chinos : has("trouser", "pant") ? .dressTrousers : nil
            }
        case .outerwear:
            if has("bomber") { return .bomber }
            if has("denim", "trucker") { return .denimJacket }
            if item.subcategory == .blazer || has("blazer", "sport coat") { return .blazer }
            if item.subcategory == .coat || has("overcoat", "coat") { return .overcoat }
            return .utilityJacket
        case .shoes:
            switch item.subcategory {
            case .sneakers: return .sneakers
            case .loafers: return .loafers
            case .boots: return .boots
            default: return has("boot") ? .boots : has("loafer", "moccasin") ? .loafers : has("sneaker", "trainer") ? .sneakers : nil
            }
        case .accessories:
            return nil
        }
    }
}

enum GarmentPattern: String {
    case solid, stripe, check, plaid, heathered, textured, graphic

    init(_ value: String?) {
        switch value?.lowercased() {
        case "stripe", "striped", "stripes": self = .stripe
        case "check", "gingham", "windowpane": self = .check
        case "plaid", "tartan": self = .plaid
        case "heathered", "heather": self = .heathered
        case "textured": self = .textured
        case "graphic", "print", "printed": self = .graphic
        default: self = .solid
        }
    }
}

enum GarmentTexture: String {
    case none, cable, rib, waffle, pique, corduroy, twill, linen, knit, fuzzy, herringbone, oxford, woven
}

/// Everything the renderer needs, derived only from the item's existing inventory fields.
struct GarmentStyle {
    var kind: GarmentKind
    var base: RGB
    var accents: [RGB]
    var pattern: GarmentPattern
    var texture: GarmentTexture
    var traits: [String: String]
    var fitScale: CGFloat
    var thread: RGB?

    init?(item: ClothingItem) {
        guard let kind = GarmentKind.classify(item) else { return nil }
        self.kind = kind
        base = item.colorHex.flatMap(RGB.init(hex:))
            ?? item.primaryColor.flatMap(RGB.named)
            ?? RGB(r: 0.72, g: 0.7, b: 0.66)
        base = base.dyed
        accents = item.secondaryColors.compactMap(RGB.named)
        pattern = GarmentPattern(item.pattern)
        texture = Self.texture(item)

        let collar = (item.collarType ?? "").lowercased()
        let sleeve = (item.sleeveLength ?? "").lowercased()
        let name = item.name.lowercased()
        var traits: [String: String] = [:]
        switch kind {
        case .polo:
            traits["sleeve"] = sleeve.contains("long") || name.contains("long sleeve") ? "long" : "short"
        default:
            traits["sleeve"] = sleeve.contains("short") || name.contains("short sleeve") ? "short" : "long"
        }
        if collar.contains("button") { traits["collar"] = "buttondown" }
        else if collar.contains("camp") || collar.contains("cuban") { traits["collar"] = "camp" }
        else if collar.contains("point") { traits["collar"] = "point" }
        else { traits["collar"] = "spread" }
        if collar.contains("henley") || name.contains("henley") { traits["neck"] = "henley" }
        else if collar.contains("shawl") { traits["neck"] = "shawl" }
        else if collar.contains("v-neck") || collar.contains("v neck") || name.contains("v-neck") { traits["neck"] = "v" }
        else if collar.contains("mock") || collar.contains("stand") || collar.contains("turtle") || name.contains("zip") { traits["neck"] = "mock" }
        else { traits["neck"] = "crew" }
        if kind == .cardigan, traits["neck"] != "shawl" { traits["neck"] = "v" }
        switch kind {
        case .utilityJacket:
            traits["closure"] = name.contains("button") || name.contains("overshirt") || name.contains("shacket") ? "button" : "zip"
        default:
            traits["closure"] = name.contains("zip") ? "zip" : "none"
        }
        traits["trim"] = name.contains("ringer") || (kind == .rugby && !item.secondaryColors.isEmpty && item.pattern?.lowercased() != "stripe") ? (kind == .rugby ? "accent" : "ringer") : "plain"
        traits["pocket"] = name.contains("pocket") ? "yes" : "no"
        traits["breasted"] = name.contains("double-breasted") || name.contains("double breasted") ? "double" : "single"
        traits["pleat"] = name.contains("pleat") ? "yes" : "no"
        let fit = (item.fit ?? "").lowercased()
        traits["fit"] = fit.contains("slim") ? "slim" : fit.contains("relaxed") || fit.contains("loose") ? "relaxed" : "classic"
        self.traits = traits
        fitScale = switch traits["fit"] { case "slim": 0.94; case "relaxed": 1.05; default: 1 }
        if kind.isShoe { fitScale = 1 }

        let blueish = base.b > base.r + 0.06 && base.b >= base.g
        thread = (kind == .jeans || kind == .denimJacket) && blueish ? RGB(r: 0.79, g: 0.63, b: 0.39) : nil
    }

    private static func texture(_ item: ClothingItem) -> GarmentTexture {
        let words = [item.texture, item.material, item.name].compactMap { $0?.lowercased() }.joined(separator: " ")
        if words.contains("cable") { return .cable }
        if words.contains("waffle") { return .waffle }
        if words.contains("rib") { return .rib }
        if words.contains("pique") || words.contains("piqué") { return .pique }
        if words.contains("corduroy") { return .corduroy }
        if words.contains("herringbone") { return .herringbone }
        if words.contains("linen") { return .linen }
        if words.contains("oxford") { return .oxford }
        if words.contains("denim") || words.contains("twill") { return .twill }
        if words.contains("fuzzy") || words.contains("mohair") || words.contains("brushed") || words.contains("fleece") { return .fuzzy }
        if words.contains("knit") || words.contains("jersey") { return .knit }
        if words.contains("woven") { return .woven }
        return .none
    }

    var summary: String {
        var parts = [kind.title]
        if pattern != .solid { parts.append(pattern.rawValue) }
        if texture != .none { parts.append(texture.rawValue) }
        return parts.joined(separator: " · ")
    }
}

struct RGB: Hashable {
    var r: Double
    var g: Double
    var b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased()
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        r = Double((value >> 16) & 0xff) / 255
        g = Double((value >> 8) & 0xff) / 255
        b = Double(value & 0xff) / 255
    }

    static func named(_ name: String) -> RGB? {
        let key = name.lowercased()
        let table: [(String, RGB)] = [
            ("light blue", RGB(r: 0.64, g: 0.76, b: 0.88)),
            ("heather grey", RGB(r: 0.66, g: 0.66, b: 0.65)),
            ("charcoal", RGB(r: 0.25, g: 0.25, b: 0.26)),
            ("black", RGB(r: 0.08, g: 0.08, b: 0.09)),
            ("white", RGB(r: 0.96, g: 0.96, b: 0.94)),
            ("ivory", RGB(r: 0.96, g: 0.94, b: 0.88)),
            ("cream", RGB(r: 0.95, g: 0.91, b: 0.82)),
            ("beige", RGB(r: 0.86, g: 0.79, b: 0.67)),
            ("khaki", RGB(r: 0.76, g: 0.69, b: 0.53)),
            ("tan", RGB(r: 0.78, g: 0.64, b: 0.47)),
            ("taupe", RGB(r: 0.57, g: 0.51, b: 0.45)),
            ("camel", RGB(r: 0.76, g: 0.6, b: 0.42)),
            ("brown", RGB(r: 0.42, g: 0.29, b: 0.2)),
            ("navy", RGB(r: 0.12, g: 0.17, b: 0.3)),
            ("blue", RGB(r: 0.25, g: 0.4, b: 0.65)),
            ("olive", RGB(r: 0.43, g: 0.43, b: 0.25)),
            ("green", RGB(r: 0.2, g: 0.4, b: 0.27)),
            ("grey", RGB(r: 0.6, g: 0.6, b: 0.6)),
            ("gray", RGB(r: 0.6, g: 0.6, b: 0.6)),
            ("burgundy", RGB(r: 0.45, g: 0.12, b: 0.18)),
            ("red", RGB(r: 0.72, g: 0.18, b: 0.18)),
            ("pink", RGB(r: 0.92, g: 0.7, b: 0.74)),
            ("purple", RGB(r: 0.42, g: 0.3, b: 0.55)),
            ("yellow", RGB(r: 0.93, g: 0.8, b: 0.35)),
            ("orange", RGB(r: 0.9, g: 0.5, b: 0.2)),
            ("rust", RGB(r: 0.7, g: 0.33, b: 0.18)),
        ]
        return table.first { key.contains($0.0) }?.1
    }

    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    func mixed(with other: RGB, _ amount: Double) -> RGB {
        RGB(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
    }

    func darker(_ amount: Double) -> RGB { mixed(with: RGB(r: 0, g: 0, b: 0), amount) }
    func lighter(_ amount: Double) -> RGB { mixed(with: RGB(r: 1, g: 1, b: 1), amount) }

    /// Web hex values like #000080 read as screen colors; textile dyes are rarely that pure.
    var dyed: RGB {
        let high = max(r, g, b)
        guard high > 0 else { return self }
        let saturation = (high - min(r, g, b)) / high
        guard saturation > 0.6 else { return self }
        let grey = luminance
        return mixed(with: RGB(r: grey, g: grey, b: grey), (saturation - 0.6) * 0.9)
    }

    var color: Color { Color(red: r, green: g, blue: b) }
}
