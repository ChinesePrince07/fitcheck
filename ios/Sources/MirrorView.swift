/* Home — selectors for everything you can put on the fit (webapp-style
   categories), the CTA with the cost printed under it, and the lookbook:
   a bottom strip of every generated look. */

import SwiftUI

struct CatRef: Identifiable {
    let key: String
    var id: String { key }
}

struct MirrorView: View {
    @EnvironmentObject var store: Store
    @State private var showBackdrops = false

    private var cats: [Category] { CATS.filter { $0.key != "hair" } }

    private var makingLabel: String {
        guard let p = store.genProgress else { return "Making your look…" }
        return p.total > 1 ? "Making look \(min(p.done + 1, p.total)) of \(p.total)…" : "Making your look…"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                topBar

                Text("PUT SOMETHING ON THE FIT")
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(1.6)
                    .foregroundStyle(T.label3)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    ForEach(cats) { cat in
                        categoryCard(cat)
                    }
                    hairCard
                    backdropCard
                }

                Color.clear.frame(height: 8)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .background(T.paper)
        .safeAreaInset(edge: .bottom) { bottomTray }
        .sheet(item: $store.closetCat) { ref in ClosetView(catKey: ref.key) }
        .sheet(isPresented: $showBackdrops) { BackdropSheet() }
        .sheet(isPresented: $store.showYou) { YouView() }
        .sheet(isPresented: $store.showStores) { StoresView() }
        .alert("Couldn't make the look", isPresented: Binding(
            get: { store.lastGenError != nil },
            set: { if !$0 { store.lastGenError = nil } }
        )) {
            Button("OK") { store.lastGenError = nil }
        } message: {
            Text(store.lastGenError ?? "")
        }
    }

    // MARK: top bar — crest, stores, you

    private var topBar: some View {
        HStack {
            HStack(spacing: 9) {
                Text("F")
                    .font(.system(size: 18, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(T.tint)
                Text("FITCHECK")
                    .font(.system(size: 17, weight: .black))
                    .tracking(0.5)
                    .foregroundStyle(T.label)
            }
            Spacer()
            HStack(spacing: 8) {
                Button { store.showStores = true } label: {
                    Text(store.catalog.isEmpty ? "Stores" : "Stores · \(store.catalog.count)")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(T.label)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(T.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(T.sep, lineWidth: 1))
                }
                Button { store.showYou = true } label: {
                    Group {
                        if let p = store.activePhoto {
                            ItemThumb(id: p.id, maxDim: 220)
                        } else {
                            Image(systemName: "person.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(T.label3)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(T.card2)
                        }
                    }
                    .frame(width: 34, height: 34)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(store.activePhoto == nil ? T.tint : T.sep, lineWidth: store.activePhoto == nil ? 2 : 1))
                }
            }
        }
        .padding(.top, 4)
    }

    // MARK: selector cards

    private func categoryCard(_ cat: Category) -> some View {
        let count = store.itemsIn(cat.key).count
        let picked = store.sel[cat.key]?.count ?? 0
        return card(icon: cat.icon, label: cat.label,
                    subtitle: count == 0 ? "Nothing yet" : "\(count) item\(count == 1 ? "" : "s")\(picked > 0 ? " · \(picked) on the fit" : "")",
                    active: picked > 0) {
            store.closetCat = CatRef(key: cat.key)
        }
    }

    private var hairCard: some View {
        let picked = store.hairPresets.count + (store.sel["hair"]?.count ?? 0)
        let label = HAIR_PRESETS.first { store.hairPresets.contains($0.id) }?.label
        return card(icon: "💇", label: "A new cut",
                    subtitle: picked > 0 ? (label ?? "On the fit") : "Your own hair",
                    active: picked > 0) {
            store.closetCat = CatRef(key: "hair")
        }
    }

    private var backdropCard: some View {
        let bd = store.backdrop.flatMap { backdropById($0)?.label }
        return card(icon: "🖼", label: "Standing in",
                    subtitle: bd ?? "Your own background",
                    active: bd != nil) {
            showBackdrops = true
        }
    }

    private func card(icon: String, label: String, subtitle: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(icon).font(.system(size: 22))
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(T.label)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(active ? T.tint : T.label3)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background(T.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(active ? T.tint : T.sep, lineWidth: active ? 2 : 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: bottom tray — CTA + the lookbook

    private var bottomTray: some View {
        VStack(spacing: 10) {
            Button {
                if store.generating { store.showGenerating = true }   // back to the progress screen (Stop lives there)
                else { store.startGeneration() }
            } label: {
                Text(store.generating ? makingLabel : store.ctaLabel)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(store.anySelection || store.generating ? T.tint : T.tint.opacity(0.45),
                                in: RoundedRectangle(cornerRadius: 14))
            }
            .disabled(!store.anySelection && !store.generating)

            Text(ctaSubLine)
                .font(.system(size: 13))
                .foregroundStyle(T.label3)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)

            if !store.looks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("YOUR LOOKS · \(store.looks.count)")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(T.label3)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.looks) { look in
                                ItemThumb(id: look.id, maxDim: 220)
                                    .frame(width: 64, height: 84)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(T.sep, lineWidth: 1))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        store.reelBrowseStart = look.id
                                        store.showReel = true
                                    }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(.thinMaterial)
        .overlay(alignment: .top) { T.sep.frame(height: 0.5) }
    }

    private var ctaSubLine: String {
        if store.activePhoto == nil { return "Add a photo of you first — tap the circle up top." }
        if store.comboCount == 0 { return "Pick something from a closet above." }
        return store.ctaSub
    }
}

/// "Standing in" — the backdrop, single-select, tap again to clear.
struct BackdropSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Button {
                    store.backdrop = nil
                    dismiss()
                } label: {
                    HStack {
                        Text("Your own background").foregroundStyle(T.label)
                        Spacer()
                        if store.backdrop == nil { Image(systemName: "checkmark").foregroundStyle(T.tint) }
                    }
                }
                ForEach(BACKDROPS) { b in
                    Button {
                        store.backdrop = store.backdrop == b.id ? nil : b.id
                        dismiss()
                    } label: {
                        HStack {
                            Text(b.label).foregroundStyle(T.label)
                            Spacer()
                            if store.backdrop == b.id { Image(systemName: "checkmark").foregroundStyle(T.tint) }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(T.paper)
            .navigationTitle("Standing in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}
