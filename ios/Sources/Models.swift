/* FitCheck iOS — data model + config ported from app.js (webapp is source of truth).
   Timestamps are JS epoch milliseconds so records round-trip through /api/sync. */

import SwiftUI

// MARK: - Categories (verbs feed the generation prompt — keep identical to app.js)

struct Category: Identifiable {
    let key: String, label: String, icon: String, verb: String
    var id: String { key }
}

let CATS: [Category] = [
    .init(key: "wholeset", label: "Whole set", icon: "🧍", verb: "Dress the person in the COMPLETE outfit shown in this image — every garment, layer and accessory visible in it, reproduced exactly. If another person is shown wearing it, copy ONLY their clothing and accessories, never their face, body or identity"),
    .init(key: "top", label: "Tops", icon: "👕", verb: "Completely remove the subject's original top and dress them in this exact garment instead — none of the old top (collar, sleeves, hem) may remain visible"),
    .init(key: "bottom", label: "Bottoms", icon: "👖", verb: "Completely remove the subject's original bottoms and dress them in these exact bottoms instead — none of the old pair may remain visible"),
    .init(key: "belt", label: "Belts", icon: "🪢", verb: "Fasten this exact belt around their waist over their trousers or bottoms, threaded through the belt loops and buckled naturally at the front"),
    .init(key: "outer", label: "Outerwear", icon: "🧥", verb: "Layer this exact jacket/outerwear naturally over their top"),
    .init(key: "suit", label: "Suits", icon: "🤵", verb: "Dress the subject in this exact suit — the tailored jacket and matching trousers worn together over a shirt, replacing their current outer layer and bottoms, keeping the suit's exact cut, colour and fabric"),
    .init(key: "tie", label: "Ties", icon: "👔", verb: "Place this exact necktie on the subject, knotted neatly at the collar over their shirt and hanging naturally down the front"),
    .init(key: "hat", label: "Hats & Beanies", icon: "🧢", verb: "Place this exact hat/beanie naturally on their head"),
    .init(key: "glasses", label: "Glasses", icon: "👓", verb: "Place these exact glasses on the subject's face, resting naturally on the nose and ears, while keeping their eyes, face and identity unchanged"),
    .init(key: "shoes", label: "Shoes", icon: "👟", verb: "Remove the subject's original footwear entirely and put them in this exact pair instead"),
    .init(key: "necklace", label: "Necklaces", icon: "📿", verb: "Add this exact necklace around their neck, resting naturally"),
    .init(key: "watch", label: "Watches", icon: "⌚", verb: "Place this exact watch on their wrist"),
    .init(key: "bracelet", label: "Bracelets", icon: "🔗", verb: "Add this exact bracelet on their wrist"),
    .init(key: "other", label: "Other", icon: "✨", verb: "Incorporate this exact item into the outfit naturally"),
    .init(key: "hair", label: "Hair", icon: "💇", verb: "Restyle the subject's hair to exactly match the hairstyle and hair colour in this reference image — take ONLY the hair from it, never its face or the person shown, keeping the subject's own face and identity unchanged"),
]

func catByKey(_ k: String) -> Category { CATS.first { $0.key == k } ?? CATS[CATS.count - 1] }   // last element, matching app.js

struct HairPreset: Identifiable {
    let id: String, label: String, desc: String
}

let HAIR_PRESETS: [HairPreset] = [
    .init(id: "buzz", label: "Buzz cut", desc: "a very short, uniform buzz cut — evenly clipped short hair over the whole scalp, with a clean and natural hairline, keeping the head shape realistic"),
    .init(id: "crew", label: "Crew cut", desc: "a classic short crew cut, tapered at the sides"),
    .init(id: "ivy", label: "Ivy League", desc: "a neat Ivy League cut with a clean side part and short tapered sides"),
    .init(id: "slick", label: "Slicked back", desc: "hair slicked straight back, glossy and refined"),
    .init(id: "crop", label: "Textured crop", desc: "a modern textured crop with a soft fringe"),
    .init(id: "curtains", label: "Curtains", desc: "medium-length curtain hair parted in the middle"),
    .init(id: "quiff", label: "Quiff", desc: "a voluminous quiff swept up and back"),
    .init(id: "manbun", label: "Man bun", desc: "longer hair tied up into a neat man bun"),
    .init(id: "waves", label: "Shoulder waves", desc: "shoulder-length loose wavy hair"),
    .init(id: "bob", label: "Classic bob", desc: "a sleek chin-length bob"),
    .init(id: "long", label: "Long & sleek", desc: "long, straight, sleek hair past the shoulders"),
    .init(id: "curls", label: "Natural curls", desc: "natural, voluminous curly hair"),
]

func hairPresetById(_ id: String) -> HairPreset? { HAIR_PRESETS.first { $0.id == id } }

struct Backdrop: Identifiable {
    let id: String, label: String, desc: String
}

let BACKDROPS: [Backdrop] = [
    .init(id: "studio", label: "Studio", desc: "a clean seamless studio backdrop with soft, even lighting"),
    .init(id: "street", label: "Street", desc: "a stylish city street, softly blurred behind them"),
    .init(id: "cafe", label: "Café", desc: "a cosy café interior, softly blurred behind them"),
    .init(id: "beach", label: "Beach", desc: "a sunny beach with the sea and sky behind them"),
    .init(id: "runway", label: "Runway", desc: "a fashion-show runway with subtle stage lighting"),
    .init(id: "park", label: "Park", desc: "a green park in soft natural daylight"),
]

func backdropById(_ id: String) -> Backdrop? { BACKDROPS.first { $0.id == id } }

let MODEL_NAMES: [String: String] = [
    "gemini-3.1-flash-image": "Nano Banana 2",
    "gemini-3-pro-image": "Nano Banana Pro",
    "gpt-image-2": "GPT Image 2",
]
let BEST_MODEL = "gemini-3-pro-image"     // Nano Banana Pro — the fallback engine
let BEST_IMAGE_SIZE = "1K"
let GPT_MODEL = "gpt-image-2"             // primary engine via /api/openai-image
let GPT_QUALITY = "low"
let MAX_LOOKS_PER_RUN = 20
let COST_PER_LOOK = 0.03                  // USD, GPT Image 2 @ low
let PERSON_MAX_DIM: CGFloat = 2048
let ITEM_MAX_DIM: CGFloat = 1280

// MARK: - Records

func nowMs() -> Double { Date().timeIntervalSince1970 * 1000 }

struct SourceInfo: Codable, Equatable {
    var name: String?
    var price: Double?
    var currency: String?
    var host: String?
    var url: String?

    init(name: String? = nil, price: Double? = nil, currency: String? = nil, host: String? = nil, url: String? = nil) {
        self.name = name; self.price = price; self.currency = currency; self.host = host; self.url = url
    }
    enum CodingKeys: String, CodingKey { case name, price, currency, host, url }
    // webapp JSON sometimes carries price as a string — accept both
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        if let d = try? c.decodeIfPresent(Double.self, forKey: .price) { price = d }
        else if let s = try? c.decodeIfPresent(String.self, forKey: .price) { price = Double(s.replacingOccurrences(of: ",", with: "")) }
        currency = try? c.decodeIfPresent(String.self, forKey: .currency)
        host = try? c.decodeIfPresent(String.self, forKey: .host)
        url = try? c.decodeIfPresent(String.self, forKey: .url)
    }
}

struct PersonPhoto: Codable, Identifiable, Equatable {
    var id: String
    var w: Int
    var h: Int
    var createdAt: Double
}

struct Item: Codable, Identifiable, Equatable {
    var id: String
    var cat: String
    var name: String?
    var imageUrl: String?          // set on link-imported items → re-loadable on other devices
    var source: SourceInfo?
    var rawSource: Data?           // verbatim source JSON from sync — re-pushed untouched so a
                                   // string price or legacy field never gets rewritten server-side
    var createdAt: Double
    var updatedAt: Double?

    var displayName: String { (name?.isEmpty == false ? name! : catByKey(cat).label) }
    /// "£120 · Zara" • "Yours already" when it has no shop price
    var swingTag: String {
        if let m = moneyString(price: source?.price, currency: source?.currency) {
            return [m, prettyHost(source?.host) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return "Yours already"
    }
}

/// "www.uniqlo.com" → "Uniqlo" — swing tags carry a shop name, not a domain.
func prettyHost(_ host: String?) -> String? {
    guard var h = host?.trimmingCharacters(in: .whitespaces), !h.isEmpty else { return nil }
    if h.hasPrefix("www.") { h = String(h.dropFirst(4)) }
    let label = h.split(separator: ".").first.map(String.init) ?? h
    return label.isEmpty ? nil : label.prefix(1).uppercased() + label.dropFirst()
}

/// A catalogued store product — lightweight entry, no image bytes (webapp's catalog records).
struct CatalogEntry: Codable, Identifiable, Equatable {
    var id: String
    var name: String?
    var image: String?       // cover image URL, loaded through /api/import?img=
    var albumUrl: String?
    var category: String?
    var drawer: String?
    var host: String?
    var storeUrl: String?    // local only — the webapp's sync shape drops it too
    var createdAt: Double
    var updatedAt: Double?
}

struct LookItemRef: Codable, Equatable {
    var id: String
    var cat: String
}

struct Look: Codable, Identifiable, Equatable {
    var id: String
    var items: [LookItemRef]
    var hairPreset: String?
    var backdrop: String?
    var notes: String?
    var model: String?
    var size: String?
    var ms: Double?
    var createdAt: Double
}

// MARK: - Money / phrase formatters

private let CURRENCY_SYMBOLS: [String: String] = [
    "GBP": "£", "USD": "$", "EUR": "€", "JPY": "¥", "CNY": "¥", "RMB": "¥",
    "KRW": "₩", "AUD": "A$", "CAD": "C$", "HKD": "HK$", "SEK": "kr", "DKK": "kr", "NOK": "kr",
]

func moneyString(price: Double?, currency: String?) -> String? {
    guard let price else { return nil }
    let num = price == price.rounded() && abs(price) < 100_000
        ? String(Int(price))
        : String(format: "%.2f", price)
    let cur = (currency ?? "").uppercased()
    if let sym = CURRENCY_SYMBOLS[cur] { return sym + num }
    if let c = currency, !c.isEmpty, c.count <= 2 { return c + num }   // already a symbol
    if let c = currency, !c.isEmpty { return c + " " + num }
    return "$" + num
}

/// Per-currency totals over priced items: "£195" or "£120 + $75". Nil if nothing priced.
func totalString(_ items: [Item]) -> String? {
    var sums: [String: Double] = [:]
    var order: [String] = []
    for it in items {
        guard let p = it.source?.price else { continue }
        let cur = (it.source?.currency ?? "").uppercased()
        if sums[cur] == nil { order.append(cur) }
        sums[cur, default: 0] += p
    }
    guard !order.isEmpty else { return nil }
    return order.compactMap { moneyString(price: sums[$0], currency: $0) }.joined(separator: " + ")
}

func listPhrase(_ parts: [String]) -> String {
    switch parts.count {
    case 0: return ""
    case 1: return parts[0]
    default: return parts.dropLast().joined(separator: ", ") + " and " + parts.last!
    }
}

func countWord(_ n: Int) -> String {
    let words = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
    return n < words.count ? words[n] : String(n)
}

// MARK: - The swing-tag crest (the universal icon, drawn native)

struct TagShape: Shape {
    func path(in r: CGRect) -> Path {
        let c = r.width * 0.22   // corner clip, 123/560 of the tag width
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.closeSubpath()
        return p
    }
}

/// Mini swing tag — geometry from the icon master (560×750 tag, hole ⌀81 at 88, −8°).
struct Crest: View {
    var size: CGFloat = 30
    var hole: Color = T.paper   // pass the backdrop colour so the punch reads as a hole

    var body: some View {
        let w = size * 0.72
        let h = w * 750 / 560
        ZStack {
            TagShape().fill(T.tint)
            Circle().fill(hole)
                .frame(width: w * 0.145, height: w * 0.145)
                .position(x: w / 2, y: h * 0.117)
            Text("F")
                .font(.system(size: h * 0.5, weight: .black))
                .foregroundStyle(Color(light: 0xf2f0ea, dark: 0xf2f0ea))
                .position(x: w / 2, y: h * 0.58)
        }
        .frame(width: w, height: h)
        .rotationEffect(.degrees(-8))
        .frame(width: size, height: h + 4)
    }
}

// MARK: - Design tokens (FitCheck paper-and-ink palette, light/dark)

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let v = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 0xff) / 255,
                           green: CGFloat((v >> 8) & 0xff) / 255,
                           blue: CGFloat(v & 0xff) / 255, alpha: 1)
        })
    }
}

enum T {
    static let paper  = Color(light: 0xe9e7e0, dark: 0x121110)
    static let card   = Color(light: 0xf2f0ea, dark: 0x1b1916)
    static let card2  = Color(light: 0xe0ddd3, dark: 0x262219)
    static let field  = Color(light: 0xf6f5f1, dark: 0x201d17)
    static let label  = Color(light: 0x17150f, dark: 0xece8de)
    static let label2 = Color(light: 0x55514a, dark: 0xa19b8e)
    static let label3 = Color(light: 0x8b867b, dark: 0x726c60)
    static let sep    = Color(light: 0xcbc8bd, dark: 0x322e27)
    static let sep2   = Color(light: 0xb3afa2, dark: 0x433e34)
    static let tint   = Color(light: 0xe2360f, dark: 0xf04a1f)
}
