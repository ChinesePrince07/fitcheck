/* The closet — a sheet pulled up over the mirror for one slot's decision.
   Grid with swing tags; add by camera snap, photo, or a pasted shop link. */

import SwiftUI
import PhotosUI

private let CLOSET_TITLES: [String: String] = [
    "top": "On top", "bottom": "On the bottom", "shoes": "On your feet", "hair": "A new cut",
]

struct ClosetView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let catKey: String

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showImport = false
    @State private var showAddDialog = false
    @State private var showPhotosPicker = false
    @State private var showCamera = false

    private var cat: Category { catByKey(catKey) }
    private var title: String { CLOSET_TITLES[catKey] ?? cat.label }
    private var pickedCount: Int {
        (store.sel[catKey]?.count ?? 0) + (catKey == "hair" ? store.hairPresets.count : 0)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Pick one — or two, and we'll make a look for each.")
                        .font(.system(size: 14))
                        .foregroundStyle(T.label2)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 18)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 22) {
                        ForEach(store.itemsIn(catKey)) { item in
                            gridCard(item)
                        }
                        if catKey == "hair" {
                            hairPresetTiles
                        }
                        addTile
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 120)
                }
                .padding(.top, 4)
            }
            .background(T.paper)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Button { dismiss() } label: {
                    Text(ctaLabel)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(T.tint, in: RoundedRectangle(cornerRadius: 14))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(.thinMaterial)
            }
        }
        .sheet(isPresented: $showImport) { ImportSheet(defaultCat: catKey) }
        .confirmationDialog("Add to \(title.lowercased())", isPresented: $showAddDialog) {
            Button("Snap it with the camera") { showCamera = true }
            Button("From your photos") { showPhotosPicker = true }
            Button("Paste a shop link") { showImport = true }
        }
        .photosPicker(isPresented: $showPhotosPicker, selection: $pickerItems, maxSelectionCount: 10, matching: .images)
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                if let image { store.addItem(image, cat: catKey) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let ui = UIImage(data: data) {
                        store.addItem(ui, cat: catKey)
                    }
                }
                pickerItems = []
            }
        }
    }

    private var ctaLabel: String {
        switch pickedCount {
        case 0: return "Back to the mirror"
        case 1: return "Wear it in the mirror"
        case 2: return "Wear both in the mirror"
        default: return "Wear all \(pickedCount) in the mirror"
        }
    }

    private func gridCard(_ item: Item) -> some View {
        let selected = store.isSelected(item)
        return VStack(alignment: .leading, spacing: 2) {
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .aspectRatio(3.0 / 4.0, contentMode: .fit)
                    .overlay(ItemThumb(id: item.id))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? T.tint : T.sep, lineWidth: selected ? 3 : 1))
                Group {
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(T.tint, in: Circle())
                    } else {
                        Circle()
                            .strokeBorder(.white.opacity(0.9), lineWidth: 1.5)
                            .background(Circle().fill(.black.opacity(0.22)))
                            .frame(width: 26, height: 26)
                    }
                }
                .padding(8)
            }
            Text(item.displayName)
                .font(.system(size: 16))
                .foregroundStyle(T.label)
                .lineLimit(1)
                .padding(.top, 6)
            Text(item.swingTag)
                .font(.system(size: 14))
                .foregroundStyle(T.label2)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .onTapGesture { store.toggle(item) }
        .contextMenu {
            if let urlStr = item.source?.url, let url = URL(string: urlStr) {
                Link(destination: url) { Label("View at \(item.source?.host ?? "shop")", systemImage: "arrow.up.right") }
            }
            Button(role: .destructive) { store.deleteItem(item.id) } label: { Label("Delete", systemImage: "trash") }
        }
    }

    /// In the hair closet, the preset cuts show alongside uploaded references.
    private var hairPresetTiles: some View {
        ForEach(HAIR_PRESETS) { p in
            let selected = store.hairPresets.contains(p.id)
            VStack(alignment: .leading, spacing: 2) {
                RoundedRectangle(cornerRadius: 14)
                    .fill(T.card2)
                    .aspectRatio(3.0 / 4.0, contentMode: .fit)
                    .overlay(Text("💇").font(.system(size: 40)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? T.tint : T.sep, lineWidth: selected ? 3 : 1))
                Text(p.label)
                    .font(.system(size: 16))
                    .foregroundStyle(T.label)
                    .padding(.top, 6)
                Text("Preset")
                    .font(.system(size: 14))
                    .foregroundStyle(T.label2)
            }
            .contentShape(Rectangle())
            .onTapGesture { store.toggleHairPreset(p.id) }
        }
    }

    private var addTile: some View {
        Button { showAddDialog = true } label: {
            // Color.clear takes the full 3:4 cell; content-sized VStacks collapse the aspect ratio
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .overlay(
                    VStack(spacing: 6) {
                        Text("＋").font(.system(size: 30)).foregroundStyle(T.tint)
                        Text("Snap it, or paste\na shop link")
                            .font(.system(size: 14))
                            .foregroundStyle(T.label3)
                            .multilineTextAlignment(.center)
                    }
                )
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(T.sep2, style: StrokeStyle(lineWidth: 1.5, dash: [6])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/* Import from a link: read the product page through /api/import, pick the
   image(s), confirm the category, land it on the rail with its swing tag. */
struct ImportSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let defaultCat: String

    @State private var urlText = ""
    @State private var loading = false
    @State private var adding = false
    @State private var error: String?
    @State private var meta: API.ImportMeta?
    @State private var chosen: Set<Int> = [0]
    @State private var cat: String = "other"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 8) {
                        TextField("https:// product link", text: $urlText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(T.field, in: RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(T.sep, lineWidth: 1))
                        Button { Task { await load() } } label: {
                            if loading { ProgressView() } else { Text("Read") }
                        }
                        .font(.system(size: 16, weight: .semibold))
                        .disabled(loading || !urlText.trimmingCharacters(in: .whitespaces).hasPrefix("http"))
                    }

                    if let error {
                        Text(error).font(.system(size: 14)).foregroundStyle(T.tint)
                    }

                    if let meta {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(meta.name ?? "Imported item")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(T.label)
                            Text([prettyHost(meta.host), moneyString(price: meta.price, currency: meta.currency)].compactMap { $0 }.joined(separator: "  ·  "))
                                .font(.system(size: 14))
                                .foregroundStyle(T.label2)
                        }

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                            ForEach(Array(meta.images.enumerated()), id: \.offset) { i, img in
                                Color.clear
                                    .aspectRatio(3.0 / 4.0, contentMode: .fit)
                                    .overlay(
                                        AsyncImage(url: API.proxiedImageURL(img)) { phase in
                                            if let image = phase.image { image.resizable().scaledToFill() } else { T.card2 }
                                        }
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(chosen.contains(i) ? T.tint : T.sep, lineWidth: chosen.contains(i) ? 3 : 1))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        if chosen.contains(i) { chosen.remove(i) } else { chosen.insert(i) }
                                    }
                            }
                        }

                        Picker("Category", selection: $cat) {
                            ForEach(CATS) { c in Text("\(c.icon) \(c.label)").tag(c.key) }
                        }
                        .pickerStyle(.menu)

                        Button { Task { await add() } } label: {
                            Group {
                                if adding { ProgressView().tint(.white) }
                                else { Text("Add to wardrobe") }
                            }
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(chosen.isEmpty ? T.sep2 : T.tint, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .disabled(chosen.isEmpty || adding)
                    }
                }
                .padding(20)
            }
            .background(T.paper)
            .navigationTitle("From a shop link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear {
                cat = defaultCat
                if let clip = UIPasteboard.general.string, clip.hasPrefix("http"), urlText.isEmpty {
                    urlText = clip
                }
            }
        }
    }

    private func load() async {
        loading = true
        error = nil
        do {
            let m = try await API.importPage(urlText.trimmingCharacters(in: .whitespaces))
            meta = m
            chosen = [0]
            if let suggested = m.suggestedCategory, CATS.contains(where: { $0.key == suggested }) { cat = suggested }
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func add() async {
        guard let meta else { return }
        adding = true
        var ok = 0
        for i in chosen.sorted() {
            guard let img = meta.images[safe: i] else { continue }
            do {
                let raw = try await API.fetchImportImage(img)
                guard let ui = UIImage(data: raw) else { continue }
                store.addItem(ui, cat: cat, name: meta.name,
                              imageUrl: img,
                              source: SourceInfo(name: meta.name, price: meta.price, currency: meta.currency,
                                                 host: meta.host, url: urlText.trimmingCharacters(in: .whitespaces)))
                ok += 1
            } catch { self.error = error.localizedDescription }
        }
        adding = false
        if ok > 0 { dismiss() }
    }
}
