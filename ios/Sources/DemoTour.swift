/* Screenshot tour for layout QA in the simulator.
   Launch args: -demo seeds a plausible wardrobe; -shots additionally walks every
   screen and writes PNGs to Documents/shots/ (pulled via simctl get_app_container).
   ponytail: QA harness, not shipped UI — it only runs behind explicit launch args. */

import SwiftUI
import UIKit

enum DemoTour {
    static var demoRequested: Bool { ProcessInfo.processInfo.arguments.contains("-demo") || shotsRequested }
    static var shotsRequested: Bool { ProcessInfo.processInfo.arguments.contains("-shots") }

    // MARK: seed

    @MainActor
    static func seed(_ store: Store) {
        guard store.photos.isEmpty else { return }
        store.addPersonPhoto(personImage())

        let seedItems: [(cat: String, name: String, price: Double?, currency: String?, host: String?, color: UIColor)] = [
            ("top", "Grey cashmere crew", 120, "GBP", "aristide.com", UIColor(white: 0.62, alpha: 1)),
            ("top", "Oversized shirt", 40, "GBP", "zara.com", UIColor(red: 0.75, green: 0.80, blue: 0.88, alpha: 1)),
            ("top", "Merino polo", nil, nil, nil, UIColor(red: 0.35, green: 0.42, blue: 0.35, alpha: 1)),
            ("bottom", "Slim chinos, stone", 75, "GBP", "uniqlo.com", UIColor(red: 0.78, green: 0.72, blue: 0.60, alpha: 1)),
            ("bottom", "Pleated trouser", nil, nil, nil, UIColor(red: 0.25, green: 0.25, blue: 0.28, alpha: 1)),
            ("shoes", "Chelsea boots, black", nil, nil, nil, UIColor(white: 0.12, alpha: 1)),
            ("watch", "Dive watch", 210, "USD", "seiko.com", UIColor(red: 0.15, green: 0.22, blue: 0.35, alpha: 1)),
        ]
        for s in seedItems {
            let source = s.price != nil || s.host != nil
                ? SourceInfo(name: s.name, price: s.price, currency: s.currency, host: s.host, url: s.host.map { "https://\($0)/" })
                : nil
            store.addItem(itemImage(s.name, color: s.color), cat: s.cat, name: s.name, source: source)
        }

        // select a fit: two tops × one bottom + boots + a backdrop
        for name in ["Grey cashmere crew", "Oversized shirt", "Slim chinos, stone", "Chelsea boots, black"] {
            if let it = store.items.first(where: { $0.name == name }) { store.toggle(it) }
        }
        store.backdrop = "studio"

        // a small reel history
        for (i, title) in ["The crew and the chinos", "The shirt and the chinos", "Polo day", "Interview fit"].enumerated() {
            let refs = store.selectedItems.prefix(2).map { LookItemRef(id: $0.id, cat: $0.cat) }
            let look = Look(id: "demo-look-\(i)", items: Array(refs), hairPreset: i == 2 ? "crop" : nil,
                            backdrop: i % 2 == 0 ? "studio" : nil, notes: "", model: GPT_MODEL,
                            size: "1024x1536 · low", ms: 38000,
                            createdAt: nowMs() - Double(i) * 86_400_000)
            if let jpeg = lookImage(title, index: i).jpegData(compressionQuality: 0.9) {
                ImageStore.save(jpeg, id: look.id)
                store.looks.append(look)
            }
        }
        store.looks.sort { $0.createdAt > $1.createdAt }

        // a few catalogued store entries (image URLs are fake — tiles show placeholders)
        for (i, n) in ["P1350suit - 116144", "P690 loafers", "A88 overshirt", "T204 knit", "B12 belt", "S77 runner"].enumerated() {
            store.catalog.append(CatalogEntry(id: "demo-cat-\(i)", name: n, image: "https://example.invalid/\(i).jpg",
                                              albumUrl: "https://x.yupoo.com/albums/demo-\(i)", category: "other",
                                              drawer: i < 4 ? "Summer fits" : "", host: "x.yupoo.com",
                                              storeUrl: nil, createdAt: nowMs() - Double(i) * 60_000, updatedAt: nil))
        }
        store.persist()
    }

    // MARK: tour

    @MainActor
    static func run(_ store: Store) async {
        let pause: UInt64 = 1_400_000_000
        func settle() async { try? await Task.sleep(nanoseconds: pause) }

        await settle()
        if store.photos.isEmpty { snap("01-firstrun") }

        seed(store)
        await settle()
        snap("02-mirror")

        store.closetCat = CatRef(key: "top")
        await settle()
        snap("03-closet")
        store.closetCat = nil
        await settle()

        store.showYou = true
        await settle()
        snap("04-you")
        store.showYou = false
        await settle()

        store.genProgress = GenProgress(done: 0, total: 2, currentLine: "Getting the grey cashmere crew onto you.")
        store.showGenerating = true
        await settle()
        snap("05-making")
        store.showGenerating = false
        store.genProgress = nil
        await settle()

        store.reelFresh = store.looks.prefix(2).map { $0.id }
        store.showReel = true
        await settle()
        snap("06-fresh-look")
        store.showReel = false
        await settle()

        store.showStores = true
        await settle()
        snap("07-stores")
        store.showStores = false
        await settle()

        store.tourDocketLook = store.looks.first
        await settle()
        snap("08-docket")
        store.tourDocketLook = nil
    }

    @MainActor
    private static func snap(_ name: String) {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let img = renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("shots", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? img.pngData()?.write(to: dir.appendingPathComponent(name + ".png"))
    }

    // MARK: seed imagery (flat, labelled — enough to judge layout)

    private static func personImage() -> UIImage {
        render(size: CGSize(width: 1024, height: 1536)) { ctx, size in
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                               colors: [UIColor(red: 0.55, green: 0.52, blue: 0.47, alpha: 1).cgColor,
                                        UIColor(red: 0.30, green: 0.28, blue: 0.25, alpha: 1).cgColor] as CFArray,
                               locations: [0, 1])!
            ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            // rough figure so the mirror reads as a person
            UIColor(white: 0.85, alpha: 0.9).setFill()
            ctx.fillEllipse(in: CGRect(x: size.width / 2 - 70, y: 190, width: 140, height: 150))
            UIBezierPath(roundedRect: CGRect(x: size.width / 2 - 160, y: 350, width: 320, height: 620), cornerRadius: 90).fill()
            UIBezierPath(roundedRect: CGRect(x: size.width / 2 - 130, y: 960, width: 110, height: 460), cornerRadius: 50).fill()
            UIBezierPath(roundedRect: CGRect(x: size.width / 2 + 20, y: 960, width: 110, height: 460), cornerRadius: 50).fill()
        }
    }

    private static func itemImage(_ name: String, color: UIColor) -> UIImage {
        render(size: CGSize(width: 800, height: 1000)) { ctx, size in
            UIColor(white: 0.96, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            color.setFill()
            UIBezierPath(roundedRect: CGRect(x: 120, y: 140, width: size.width - 240, height: size.height - 340), cornerRadius: 60).fill()
            draw(text: name, in: CGRect(x: 40, y: size.height - 150, width: size.width - 80, height: 100),
                 font: .systemFont(ofSize: 54, weight: .semibold), color: .darkGray)
        }
    }

    private static func lookImage(_ title: String, index: Int) -> UIImage {
        render(size: CGSize(width: 1024, height: 1536)) { ctx, size in
            let hues: [UIColor] = [
                UIColor(red: 0.42, green: 0.40, blue: 0.36, alpha: 1),
                UIColor(red: 0.36, green: 0.40, blue: 0.44, alpha: 1),
                UIColor(red: 0.40, green: 0.44, blue: 0.36, alpha: 1),
                UIColor(red: 0.44, green: 0.38, blue: 0.36, alpha: 1),
            ]
            hues[index % hues.count].setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.88, alpha: 0.95).setFill()
            ctx.fillEllipse(in: CGRect(x: size.width / 2 - 65, y: 170, width: 130, height: 140))
            UIBezierPath(roundedRect: CGRect(x: size.width / 2 - 150, y: 320, width: 300, height: 600), cornerRadius: 80).fill()
            UIBezierPath(roundedRect: CGRect(x: size.width / 2 - 120, y: 910, width: 100, height: 470), cornerRadius: 45).fill()
            UIBezierPath(roundedRect: CGRect(x: size.width / 2 + 20, y: 910, width: 100, height: 470), cornerRadius: 45).fill()
            draw(text: title, in: CGRect(x: 40, y: size.height - 120, width: size.width - 80, height: 80),
                 font: .systemFont(ofSize: 48, weight: .bold), color: UIColor(white: 1, alpha: 0.85))
        }
    }

    private static func render(size: CGSize, _ body: (CGContext, CGSize) -> Void) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        return UIGraphicsImageRenderer(size: size, format: fmt).image { rc in
            body(rc.cgContext, size)
        }
    }

    private static func draw(text: String, in rect: CGRect, font: UIFont, color: UIColor) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        (text as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }
}
