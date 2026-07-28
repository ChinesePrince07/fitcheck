/* FitCheck iOS — app state: persistence (JSON + image files), selection,
   mix-and-match combos, generation orchestration, and cross-device sync.
   Mirrors the webapp's state/logic in app.js. */

import SwiftUI
import UIKit
import UserNotifications

// MARK: - Image files

enum ImageStore {
    static let dir: URL = {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("img", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 192 * 1024 * 1024   // decoded-pixel bytes
        return c
    }()

    static func url(_ id: String) -> URL { dir.appendingPathComponent(id + ".jpg") }

    static func save(_ data: Data, id: String) { try? data.write(to: url(id)); removeCached(id) }

    private static func cost(_ img: UIImage) -> Int {
        Int(img.size.width * img.scale * img.size.height * img.scale * 4)
    }

    static func load(_ id: String) -> UIImage? {
        if let c = cache.object(forKey: id as NSString) { return c }
        guard let img = UIImage(contentsOfFile: url(id).path) else { return nil }
        cache.setObject(img, forKey: id as NSString, cost: cost(img))
        return img
    }

    /// Downsampled copy for grids, slots and filmstrips — never hold full renders for 58pt tiles.
    static func thumb(_ id: String, maxDim: CGFloat) -> UIImage? {
        let key = "\(id)#\(Int(maxDim))" as NSString
        if let c = cache.object(forKey: key) { return c }
        guard let full = load(id) else { return nil }
        let w = full.size.width, h = full.size.height
        let scale = min(1, maxDim / max(w, h))
        guard scale < 1 else { return full }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let size = CGSize(width: max(1, (w * scale).rounded()), height: max(1, (h * scale).rounded()))
        let out = UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            full.draw(in: CGRect(origin: .zero, size: size))
        }
        cache.setObject(out, forKey: key, cost: cost(out))
        return out
    }

    private static func removeCached(_ id: String) {
        cache.removeObject(forKey: id as NSString)
        for dim in [220, 520] { cache.removeObject(forKey: "\(id)#\(dim)" as NSString) }
    }

    static func delete(_ id: String) { try? FileManager.default.removeItem(at: url(id)); removeCached(id) }

    static func dataURL(_ id: String) -> String? {
        guard let d = try? Data(contentsOf: url(id)) else { return nil }
        return "data:image/jpeg;base64," + d.base64EncodedString()
    }
}

/// Resize to max dimension, flatten transparency onto white, return JPEG (like resizeFile in app.js).
func resizedJPEG(_ image: UIImage, maxDim: CGFloat) -> (data: Data, w: Int, h: Int)? {
    let w = image.size.width * image.scale, h = image.size.height * image.scale
    guard w > 0, h > 0 else { return nil }
    let scale = min(1, maxDim / max(w, h))
    let cw = max(1, (w * scale).rounded()), ch = max(1, (h * scale).rounded())
    let fmt = UIGraphicsImageRendererFormat()
    fmt.scale = 1
    let out = UIGraphicsImageRenderer(size: CGSize(width: cw, height: ch), format: fmt).image { ctx in
        UIColor.white.setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: cw, height: ch))
        image.draw(in: CGRect(x: 0, y: 0, width: cw, height: ch))
    }
    guard let data = out.jpegData(compressionQuality: 0.86) else { return nil }
    return (data, Int(cw), Int(ch))
}

// MARK: - Generation state

struct GenProgress: Equatable {
    var done: Int
    var total: Int
    var currentLine: String       // "Getting the grey crew onto you."
    var errors: [String] = []
}

struct Combo {
    var items: [Item]
    var hairPreset: String?
}

// MARK: - Store

@MainActor
final class Store: ObservableObject {
    @Published var photos: [PersonPhoto] = []
    @Published var items: [Item] = []
    @Published var looks: [Look] = []            // newest first
    @Published var activePhotoId: String?
    @Published var sel: [String: Set<String>] = [:]     // category key -> selected item ids
    @Published var hairPresets: Set<String> = []
    @Published var backdrop: String?
    @Published var genProgress: GenProgress?
    @Published var showGenerating = false        // full-screen "making look" cover
    @Published var showReel = false              // full-screen look viewer
    @Published var reelFresh: [String]?          // just-generated batch ids (fresh mode)
    @Published var reelBrowseStart: String?      // lookbook tap → browse all looks from here
    @Published var lastGenError: String?         // surfaced as an alert on the mirror
    @Published var closetCat: CatRef?            // closet sheet (which slot's decision)
    @Published var showYou = false               // the You settings sheet
    @Published var showStores = false            // the store catalogue sheet
    @Published var catalog: [CatalogEntry] = []  // lightweight store entries, synced like the webapp
    @Published var tourDocketLook: Look?         // screenshot tour only
    @Published var lastSynced: Date?
    @Published var syncStatus: String?

    var pendingDeleted: Set<String> = []
    private var genTask: Task<Void, Never>?
    private var syncDebounce: Task<Void, Never>?
    private var genNext = 0
    private var genBatchIds: [String] = []
    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    // settings (UserDefaults)
    var syncSecret: String {
        get { UserDefaults.standard.string(forKey: "fitcheck.syncSecret") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "fitcheck.syncSecret"); objectWillChange.send() }
    }
    var appearance: String {   // "" system, "light", "dark"
        get { UserDefaults.standard.string(forKey: "fitcheck.appearance") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "fitcheck.appearance"); objectWillChange.send() }
    }
    // default ON — the mirror promises "we'll nudge you", so opt-out rather than opt-in
    var notifyEnabled: Bool {
        get { !UserDefaults.standard.bool(forKey: "fitcheck.notifyOff") }
        set { UserDefaults.standard.set(!newValue, forKey: "fitcheck.notifyOff"); objectWillChange.send() }
    }

    var colorScheme: ColorScheme? {
        appearance == "light" ? .light : appearance == "dark" ? .dark : nil
    }

    init() { load() }

    // MARK: persistence

    private struct StoreFile: Codable {
        var photos: [PersonPhoto] = []
        var items: [Item] = []
        var looks: [Look] = []
        var catalog: [CatalogEntry]?
        var pendingDeleted: [String] = []
    }

    private var storeURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("store.json")
    }

    private func load() {
        if let data = try? Data(contentsOf: storeURL),
           let f = try? JSONDecoder().decode(StoreFile.self, from: data) {
            photos = f.photos.sorted { $0.createdAt < $1.createdAt }
            items = f.items.sorted { $0.createdAt < $1.createdAt }
            looks = f.looks.sorted { $0.createdAt > $1.createdAt }
            catalog = (f.catalog ?? []).sorted { $0.createdAt < $1.createdAt }
            pendingDeleted = Set(f.pendingDeleted)
        }
        activePhotoId = UserDefaults.standard.string(forKey: "fitcheck.activePhoto")
        if !photos.contains(where: { $0.id == activePhotoId }) { activePhotoId = photos.first?.id }
        if let t = UserDefaults.standard.object(forKey: "fitcheck.lastSynced") as? Date { lastSynced = t }
        drawerOrder = UserDefaults.standard.stringArray(forKey: "fitcheck.drawerOrder") ?? []
    }

    func persist() {
        let f = StoreFile(photos: photos, items: items, looks: looks, catalog: catalog, pendingDeleted: Array(pendingDeleted))
        if let data = try? JSONEncoder().encode(f) { try? data.write(to: storeURL) }
    }

    // MARK: photos of you

    func addPersonPhoto(_ image: UIImage) {
        guard let (data, w, h) = resizedJPEG(image, maxDim: PERSON_MAX_DIM) else { return }
        let rec = PersonPhoto(id: UUID().uuidString, w: w, h: h, createdAt: nowMs())
        ImageStore.save(data, id: rec.id)
        photos.append(rec)
        setActivePhoto(rec.id)
        persist()
    }

    func setActivePhoto(_ id: String) {
        activePhotoId = id
        UserDefaults.standard.set(id, forKey: "fitcheck.activePhoto")
    }

    func deletePhoto(_ id: String) {
        ImageStore.delete(id)
        photos.removeAll { $0.id == id }
        if activePhotoId == id { activePhotoId = photos.first?.id; UserDefaults.standard.set(activePhotoId, forKey: "fitcheck.activePhoto") }
        persist()
    }

    var activePhoto: PersonPhoto? { photos.first { $0.id == activePhotoId } }

    // MARK: wardrobe items

    func addItem(_ image: UIImage, cat: String, name: String? = nil, imageUrl: String? = nil, source: SourceInfo? = nil) {
        guard let (data, _, _) = resizedJPEG(image, maxDim: ITEM_MAX_DIM) else { return }
        let rec = Item(id: UUID().uuidString, cat: cat, name: name, imageUrl: imageUrl, source: source, rawSource: nil, createdAt: nowMs(), updatedAt: nil)
        ImageStore.save(data, id: rec.id)
        items.append(rec)
        persist()
        if imageUrl != nil { scheduleSync() }
    }

    func deleteItem(_ id: String) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        ImageStore.delete(id)
        items.removeAll { $0.id == id }
        if var set = sel[item.cat] { set.remove(id); sel[item.cat] = set.isEmpty ? nil : set }
        if item.imageUrl != nil { pendingDeleted.insert(id); scheduleSync() }   // tombstone synced items
        persist()
    }

    func itemsIn(_ cat: String) -> [Item] { items.filter { $0.cat == cat } }

    // MARK: selection / combos (port of buildCombos)

    func isSelected(_ item: Item) -> Bool { sel[item.cat]?.contains(item.id) ?? false }

    func toggle(_ item: Item) {
        var set = sel[item.cat] ?? []
        if set.contains(item.id) { set.remove(item.id) } else { set.insert(item.id) }
        sel[item.cat] = set.isEmpty ? nil : set
    }

    func toggleHairPreset(_ id: String) {
        if hairPresets.contains(id) { hairPresets.remove(id) } else { hairPresets.insert(id) }
    }

    var selectedItems: [Item] {
        CATS.flatMap { c in itemsIn(c.key).filter { isSelected($0) } }
    }

    var anySelection: Bool { !selectedItems.isEmpty || !hairPresets.isEmpty || backdrop != nil }

    func buildCombos() -> [Combo] {
        var dims: [[(item: Item?, hairPreset: String?)]] = []
        for c in CATS where c.key != "hair" {
            let chosen = itemsIn(c.key).filter { isSelected($0) }
            if !chosen.isEmpty { dims.append(chosen.map { (item: $0, hairPreset: nil) }) }
        }
        var hairOpts: [(item: Item?, hairPreset: String?)] = HAIR_PRESETS.filter { hairPresets.contains($0.id) }.map { (item: nil, hairPreset: $0.id) }
        hairOpts += itemsIn("hair").filter { isSelected($0) }.map { (item: $0, hairPreset: nil) }
        if !hairOpts.isEmpty { dims.append(hairOpts) }

        var combos: [Combo] = [Combo(items: [], hairPreset: nil)]
        for dim in dims {
            combos = combos.flatMap { base in
                dim.map { opt in
                    Combo(items: opt.item.map { base.items + [$0] } ?? base.items,
                          hairPreset: opt.hairPreset ?? base.hairPreset)
                }
            }
        }
        return combos
    }

    var comboCount: Int { anySelection ? buildCombos().count : 0 }

    var ctaLabel: String {
        let n = min(comboCount, MAX_LOOKS_PER_RUN)
        return n > 1 ? "Put it on me · \(n) looks" : "Put it on me"
    }

    /// The wait and the cost printed in plain sight under the button.
    var ctaSub: String {
        let raw = comboCount
        if raw == 0 { return "Pick something for the top first — tap a slot." }
        let n = min(raw, MAX_LOOKS_PER_RUN)
        var s = "About \(n * 40) seconds · about $\(String(format: "%.2f", Double(n) * COST_PER_LOOK)) · lands in your looks"
        if raw > MAX_LOOKS_PER_RUN { s += " · first \(MAX_LOOKS_PER_RUN) of \(raw)" }
        return s
    }

    // MARK: generation (port of generate() — 3 concurrent, GPT primary, Gemini fallback)

    var generating: Bool { genTask != nil }

    func startGeneration() {
        guard genTask == nil, let person = activePhoto, anySelection else { return }
        var combos = buildCombos()
        if combos.count > MAX_LOOKS_PER_RUN { combos = Array(combos.prefix(MAX_LOOKS_PER_RUN)) }
        let notes = ""   // style notes live in the webapp; the phone flow keeps it simple
        let bd = backdrop

        guard let personDataURL = ImageStore.dataURL(person.id) else { return }
        var itemDataURLs: [String: String] = [:]
        for combo in combos {
            for it in combo.items where itemDataURLs[it.id] == nil {
                itemDataURLs[it.id] = ImageStore.dataURL(it.id)
            }
        }

        let firstName = combos.first?.items.first?.displayName.lowercased()
        genProgress = GenProgress(done: 0, total: combos.count,
                                  currentLine: firstName.map { "Getting the \($0) onto you." } ?? "Making your look.")
        showGenerating = true
        genNext = 0
        genBatchIds = []
        if notifyEnabled {   // the mirror promises a nudge — ask the first time we could deliver one
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }

        // expiration handler ends the task before the watchdog kills the app (0x8badf00d)
        bgTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            Task { @MainActor in
                self?.stopGeneration()
                self?.endBgTask()
            }
        }
        genTask = Task { [weak self] in
            await self?.runGeneration(combos: combos, person: person, personDataURL: personDataURL,
                                      itemDataURLs: itemDataURLs, notes: notes, backdrop: bd)
            await MainActor.run { self?.endBgTask() }
        }
    }

    private func endBgTask() {
        if bgTask != .invalid { UIApplication.shared.endBackgroundTask(bgTask); bgTask = .invalid }
    }

    func stopGeneration() {
        genTask?.cancel()
    }

    private func nextComboIndex(_ count: Int) -> Int? {
        guard genNext < count else { return nil }
        defer { genNext += 1 }
        return genNext
    }

    private func runGeneration(combos: [Combo], person: PersonPhoto, personDataURL: String,
                               itemDataURLs: [String: String], notes: String, backdrop: String?) async {
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<min(3, combos.count) {
                group.addTask { @MainActor [weak self] in
                    guard let self else { return }
                    while !Task.isCancelled, let idx = self.nextComboIndex(combos.count) {
                        let combo = combos[idx]
                        let prompt = API.buildPrompt(items: combo.items, notes: notes,
                                                     hairPreset: combo.hairPreset, backdrop: backdrop)
                        let urls = combo.items.compactMap { itemDataURLs[$0.id] }
                        let t0 = Date()
                        do {
                            let res = try await API.generateLook(personDataURL: personDataURL,
                                                                 personW: person.w, personH: person.h,
                                                                 itemDataURLs: urls, prompt: prompt)
                            // re-encode whatever came back (png/jpeg) as JPEG on disk
                            guard let ui = UIImage(data: res.imageData),
                                  let jpeg = ui.jpegData(compressionQuality: 0.92) else {
                                throw API.Failure(message: "Unreadable image from the model.")
                            }
                            let look = Look(id: UUID().uuidString,
                                            items: combo.items.map { LookItemRef(id: $0.id, cat: $0.cat) },
                                            hairPreset: combo.hairPreset, backdrop: backdrop, notes: notes,
                                            model: res.model, size: res.size,
                                            ms: Date().timeIntervalSince(t0) * 1000, createdAt: nowMs())
                            ImageStore.save(jpeg, id: look.id)
                            self.looks.insert(look, at: 0)
                            self.genBatchIds.append(look.id)
                            self.persist()
                            self.genProgress?.done += 1
                            if let nxt = combos[safe: self.genNext]?.items.first?.displayName.lowercased() {
                                self.genProgress?.currentLine = "Getting the \(nxt) onto you."
                            }
                        } catch is CancellationError {
                            return
                        } catch {
                            self.genProgress?.errors.append(error.localizedDescription)
                            self.genProgress?.done += 1
                        }
                    }
                }
            }
            await group.waitForAll()
        }

        let batch = genBatchIds
        let errors = genProgress?.errors ?? []
        genTask = nil
        genProgress = nil
        showGenerating = false
        if !batch.isEmpty {
            // open the fresh-look viewer even if the user backed out to the mirror mid-run
            reelFresh = batch
            showReel = true
        } else if let err = errors.last {
            lastGenError = err       // an all-failure run must not end silently
        }
        notifyLooksReady(batch.count)
    }

    private func notifyLooksReady(_ n: Int) {
        guard n > 0, notifyEnabled, UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = n == 1 ? "Your look is ready" : "Your looks are ready"
        content.body = n == 1 ? "It's waiting in your reel." : "\(n) looks are waiting in your reel."
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func deleteLook(_ id: String) {
        ImageStore.delete(id)
        looks.removeAll { $0.id == id }
        persist()
    }

    // MARK: the store catalogue (port of importStoreFromUrl / materializeCatalog)

    /// Paginate a Yupoo store/category into lightweight catalogue entries. Returns entries added.
    func importStore(_ raw: String, drawer: String) async -> (added: Int, failed: Bool) {
        var seen = Set(catalog.compactMap { $0.albumUrl })
        var added = 0
        var failed = false
        for page in 1...40 {
            var result: API.StorePageResult?
            for _ in 0..<3 where result == nil {          // one flaky fetch must not abort the store
                result = try? await API.importStorePage(raw, page: page)
                if result == nil { try? await Task.sleep(nanoseconds: 700_000_000) }
            }
            guard let result else { failed = true; break }
            if result.items.isEmpty { break }             // past the last page
            var fresh: [CatalogEntry] = []
            for it in result.items {
                guard let album = it.albumUrl, !seen.contains(album) else { continue }
                seen.insert(album)
                fresh.append(CatalogEntry(id: UUID().uuidString, name: it.name, image: it.image,
                                          albumUrl: album, category: it.category ?? "other", drawer: drawer,
                                          host: result.host, storeUrl: raw, createdAt: nowMs(), updatedAt: nowMs()))
            }
            catalog.append(contentsOf: fresh)             // persist per page — survives interruption
            added += fresh.count
            persist()
            if catalog.count >= 3000 { break }            // safety cap
        }
        if added > 0 { scheduleSync() }
        return (added, failed)
    }

    /// The category URL(s) a drawer came from — storeUrl when we have it, else rebuilt
    /// from the album URL's referrercate/isSubCate params (synced-down entries).
    private func drawerSources(_ drawer: String) -> [String] {
        var urls: [String] = []
        for c in catalog where (c.drawer ?? "") == drawer {
            if let s = c.storeUrl {
                if !urls.contains(s) { urls.append(s) }
                continue
            }
            guard let album = c.albumUrl, let u = URLComponents(string: album),
                  let cate = u.queryItems?.first(where: { $0.name == "referrercate" })?.value,
                  let scheme = u.scheme, let host = u.host else { continue }
            let uid = u.queryItems?.first(where: { $0.name == "uid" })?.value ?? "1"
            let sub = u.queryItems?.first(where: { $0.name == "isSubCate" })?.value ?? "false"
            let src = "\(scheme)://\(host)/categories/\(cate)?uid=\(uid)&isSubCate=\(sub)"
            if !urls.contains(src) { urls.append(src) }
        }
        return urls
    }

    /// Stores restock constantly — re-read every drawer's source and append what's new.
    /// New albums land at the FRONT on Yupoo, so a source stops once a whole page is known.
    func refreshCatalog() async -> (added: Int, failed: Bool) {
        guard !catalog.isEmpty else { return (0, false) }
        var seen = Set(catalog.compactMap { $0.albumUrl })
        var added = 0
        var failed = false
        for drawer in currentDrawers() {
            for src in drawerSources(drawer) {
                pageLoop: for page in 1...40 {
                    var result: API.StorePageResult?
                    for _ in 0..<3 where result == nil {
                        result = try? await API.importStorePage(src, page: page)
                        if result == nil { try? await Task.sleep(nanoseconds: 700_000_000) }
                    }
                    guard let result else { failed = true; break pageLoop }   // flaky source — try next
                    if result.items.isEmpty { break }                         // past the last page
                    var fresh: [CatalogEntry] = []
                    for it in result.items {
                        guard let album = it.albumUrl, !seen.contains(album) else { continue }
                        seen.insert(album)
                        fresh.append(CatalogEntry(id: UUID().uuidString, name: it.name, image: it.image,
                                                  albumUrl: album, category: it.category ?? "other", drawer: drawer,
                                                  host: result.host, storeUrl: src, createdAt: nowMs(), updatedAt: nowMs()))
                    }
                    if fresh.isEmpty { break }   // whole page already known — nothing newer behind it
                    catalog.append(contentsOf: fresh)
                    added += fresh.count
                    persist()
                    if catalog.count >= 6000 { break }
                }
            }
        }
        if added > 0 { scheduleSync() }
        return (added, failed)
    }

    /// Pull one catalogued item's cover, classify it by image, add it to the wardrobe.
    /// Returns the label of the closet it landed in ("Tops", …).
    @discardableResult
    func materialize(_ entry: CatalogEntry) async throws -> String {
        guard let albumUrl = entry.albumUrl else { throw API.Failure(message: "That entry has no album link.") }
        if let existing = items.first(where: { $0.source?.url == albumUrl }) {
            return catByKey(existing.cat).label
        }
        let raw = try await API.fetchImportImage(entry.image ?? "")
        guard let ui = UIImage(data: raw), let out = resizedJPEG(ui, maxDim: ITEM_MAX_DIM) else {
            throw API.Failure(message: "Couldn't read that image.")
        }
        let dataURL = "data:image/jpeg;base64," + out.data.base64EncodedString()
        let cat = await API.classifyGarment(dataURL: dataURL) ?? entry.category ?? "other"   // image beats the coded title
        addItem(ui, cat: cat, name: entry.name, imageUrl: entry.image,
                source: SourceInfo(name: entry.name, price: nil, currency: nil, host: entry.host, url: albumUrl))
        return catByKey(cat).label
    }

    func hasInWardrobe(_ entry: CatalogEntry) -> Bool {
        entry.albumUrl.map { url in items.contains { $0.source?.url == url } } ?? false
    }

    func deleteCatalogEntry(_ id: String) {
        catalog.removeAll { $0.id == id }
        pendingDeleted.insert(id)
        persist()
        scheduleSync()
    }

    // MARK: catalogue sorting + drawer order (port of catalogSort / drawerOrder)

    /// 'added' (import order) | 'updated' (newest touch first) | 'name' (SKU-aware)
    var catalogSort: String {
        get { UserDefaults.standard.string(forKey: "fitcheck.catalogSort") ?? "added" }
        set { UserDefaults.standard.set(newValue, forKey: "fitcheck.catalogSort"); objectWillChange.send() }
    }

    func sortedCatalog(_ list: [CatalogEntry]) -> [CatalogEntry] {
        switch catalogSort {
        case "name":
            // numeric-aware so SKU codes sort naturally (P450 < P690); blank names sink
            return list.sorted { a, b in
                let an = a.name ?? "", bn = b.name ?? ""
                if an.isEmpty != bn.isEmpty { return !an.isEmpty }
                return an.localizedStandardCompare(bn) == .orderedAscending
            }
        case "updated":
            return list.sorted { ($0.updatedAt ?? $0.createdAt) > ($1.updatedAt ?? $1.createdAt) }
        default:
            return list   // 'added' — leave in catalogue (import) order
        }
    }

    @Published var drawerOrder: [String] = []

    /// Drawers that exist, in the user's saved order first, then any new ones by age.
    func currentDrawers() -> [String] {
        var present: [String] = []
        for c in catalog {
            let d = c.drawer ?? ""
            if !present.contains(d) { present.append(d) }
        }
        var ordered = drawerOrder.filter { present.contains($0) }
        for d in present where !ordered.contains(d) { ordered.append(d) }
        return ordered
    }

    /// Move a drawer one slot earlier (-1) or later (+1).
    func moveDrawer(_ drawer: String, dir: Int) {
        var order = currentDrawers()
        guard let i = order.firstIndex(of: drawer) else { return }
        let j = i + dir
        guard j >= 0, j < order.count else { return }
        order.swapAt(i, j)
        drawerOrder = order
        saveDrawerOrder()
        scheduleSync()
    }

    private func saveDrawerOrder() {
        UserDefaults.standard.set(drawerOrder, forKey: "fitcheck.drawerOrder")
    }

    // MARK: sync (metadata-only clothing library, same merge contract as the webapp)

    var syncEnabled: Bool { !syncSecret.isEmpty }

    func scheduleSync() {
        guard syncEnabled else { return }
        syncDebounce?.cancel()
        syncDebounce = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            await self?.syncNow(silent: true)
        }
    }

    private func buildLocalLibrary() -> [String: Any] {
        let urlBacked = items.filter { $0.imageUrl?.isEmpty == false }
        let itemDicts: [[String: Any]] = urlBacked.map { it in
            // prefer the verbatim source dict a sync delivered — never rewrite other devices' fields
            var src: [String: Any] = [:]
            if let raw = it.rawSource, let d = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] {
                src = d
            } else if let s = it.source {
                src = ["name": s.name ?? "", "price": s.price as Any, "currency": s.currency ?? "",
                       "host": s.host ?? "", "url": s.url ?? ""]
            }
            return ["id": it.id, "cat": it.cat, "name": it.name ?? "", "imageUrl": it.imageUrl ?? "",
                    "source": src, "createdAt": it.createdAt, "updatedAt": it.updatedAt ?? it.createdAt]
        }
        // same catalog shape the webapp pushes (storeUrl is local-only there too)
        let catDicts: [[String: Any]] = catalog.map { c in
            ["id": c.id, "name": c.name ?? "", "image": c.image ?? "", "albumUrl": c.albumUrl ?? "",
             "category": c.category ?? "other", "drawer": c.drawer ?? "", "host": c.host ?? "",
             "createdAt": c.createdAt, "updatedAt": c.updatedAt ?? c.createdAt]
        }
        var lib: [String: Any] = ["v": 1, "catalog": catDicts, "items": itemDicts, "deleted": Array(pendingDeleted)]
        // a preference, not a record set — the server keeps the stored order unless we send a non-empty one
        if !drawerOrder.isEmpty { lib["drawerOrder"] = drawerOrder }
        return lib
    }

    private var syncing = false

    func syncNow(silent: Bool) async {
        guard syncEnabled, !syncing else { return }   // reentrancy guard — overlapping syncs duplicate items
        syncing = true
        defer { syncing = false }
        syncStatus = "Syncing…"
        do {
            let merged = try await API.sync(library: buildLocalLibrary(), secret: syncSecret)
            await applyMergedLibrary(merged)
            pendingDeleted.removeAll()
            lastSynced = Date()
            UserDefaults.standard.set(lastSynced, forKey: "fitcheck.lastSynced")
            syncStatus = nil
            persist()
        } catch {
            syncStatus = error.localizedDescription
        }
    }

    private func applyMergedLibrary(_ lib: [String: Any]) async {
        if let order = lib["drawerOrder"] as? [String], !order.isEmpty {
            drawerOrder = order
            saveDrawerOrder()
        }
        // catalogue: replace local set with the merged one (webapp behavior), keeping local storeUrl
        let oldStoreUrls = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0.storeUrl) })
        if let mergedCat = lib["catalog"] as? [[String: Any]] {
            catalog = mergedCat.compactMap { m in
                guard let id = m["id"] as? String else { return nil }
                return CatalogEntry(id: id, name: m["name"] as? String, image: m["image"] as? String,
                                    albumUrl: m["albumUrl"] as? String, category: m["category"] as? String,
                                    drawer: m["drawer"] as? String, host: m["host"] as? String,
                                    storeUrl: oldStoreUrls[id] ?? nil,
                                    createdAt: (m["createdAt"] as? Double) ?? nowMs(),
                                    updatedAt: m["updatedAt"] as? Double)
            }.sorted { $0.createdAt < $1.createdAt }
        }
        let mergedItems = (lib["items"] as? [[String: Any]]) ?? []
        let mergedIds = Set(mergedItems.compactMap { $0["id"] as? String })
        // drop URL-backed local items deleted elsewhere
        for it in items where (it.imageUrl?.isEmpty == false) && !mergedIds.contains(it.id) {
            ImageStore.delete(it.id)
        }
        items.removeAll { ($0.imageUrl?.isEmpty == false) && !mergedIds.contains($0.id) }
        // re-materialise items that exist elsewhere but not here
        let localIds = Set(items.map { $0.id })
        for meta in mergedItems {
            guard let id = meta["id"] as? String, !localIds.contains(id),
                  !items.contains(where: { $0.id == id }),   // re-check after each await — no duplicate ids
                  let imageUrl = meta["imageUrl"] as? String, !imageUrl.isEmpty else { continue }
            do {
                let raw = try await API.fetchImportImage(imageUrl)
                guard let ui = UIImage(data: raw), let out = resizedJPEG(ui, maxDim: ITEM_MAX_DIM) else { continue }
                var source: SourceInfo?
                var rawSource: Data?
                if let s = meta["source"] as? [String: Any] {
                    rawSource = try? JSONSerialization.data(withJSONObject: s)
                    var price: Double?
                    if let n = s["price"] as? NSNumber { price = n.doubleValue }
                    else if let str = s["price"] as? String { price = Double(str.replacingOccurrences(of: ",", with: "")) }
                    source = SourceInfo(name: s["name"] as? String, price: price, currency: s["currency"] as? String,
                                        host: s["host"] as? String, url: s["url"] as? String)
                }
                let rec = Item(id: id, cat: (meta["cat"] as? String) ?? "other", name: meta["name"] as? String,
                               imageUrl: imageUrl, source: source, rawSource: rawSource,
                               createdAt: (meta["createdAt"] as? Double) ?? nowMs(),
                               updatedAt: meta["updatedAt"] as? Double)
                ImageStore.save(out.data, id: id)
                items.append(rec)
            } catch { continue }   // one flaky image must not kill the sync
        }
        items.sort { $0.createdAt < $1.createdAt }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
