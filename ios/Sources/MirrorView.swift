/* The mirror — you fill the screen. The outfit sits in a tray of slots at your
   thumb; tap a slot to pull the closet up over the mirror. */

import SwiftUI

struct CatRef: Identifiable {
    let key: String
    var id: String { key }
}

struct MirrorView: View {
    @EnvironmentObject var store: Store
    @State private var showBackdrops = false
    @State private var showAnything = false

    /// Slots always on the tray, in wear order.
    private let primary = ["top", "bottom", "shoes"]

    private var extraCats: [Category] {
        CATS.filter { !primary.contains($0.key) && $0.key != "hair" && !(store.sel[$0.key]?.isEmpty ?? true) }
    }
    private var anythingCats: [Category] {
        CATS.filter { !primary.contains($0.key) && $0.key != "hair" }
    }
    private var makingLabel: String {
        guard let p = store.genProgress else { return "Making your look…" }
        return p.total > 1 ? "Making look \(min(p.done + 1, p.total)) of \(p.total)…" : "Making your look…"
    }

    var body: some View {
        ZStack {
            Color(light: 0x141210, dark: 0x141210).ignoresSafeArea()
            if let p = store.activePhoto, let ui = ImageStore.load(p.id) {
                GeometryReader { geo in
                    Image(uiImage: ui)
                        .resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
                .ignoresSafeArea()
            }

            VStack(spacing: 0) {
                topBar
                Spacer()
                tray
            }
        }
        .sheet(item: $store.closetCat) { ref in ClosetView(catKey: ref.key) }
        .sheet(isPresented: $showBackdrops) { BackdropSheet() }
        .sheet(isPresented: $store.showYou) { YouView() }
        .alert("Couldn't make the look", isPresented: Binding(
            get: { store.lastGenError != nil },
            set: { if !$0 { store.lastGenError = nil } }
        )) {
            Button("OK") { store.lastGenError = nil }
        } message: {
            Text(store.lastGenError ?? "")
        }
        .confirmationDialog("Anything else on the fit", isPresented: $showAnything, titleVisibility: .visible) {
            ForEach(anythingCats) { cat in
                Button("\(cat.icon)  \(cat.label)") { store.closetCat = CatRef(key: cat.key) }
            }
            Button("💇  A new cut") { store.closetCat = CatRef(key: "hair") }
            Button("🖼  Standing in…") { showBackdrops = true }
        }
    }

    // MARK: top bar — crest, reel, you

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
                    .foregroundStyle(Color(light: 0xf2f0ea, dark: 0xf2f0ea))
            }
            Spacer()
            HStack(spacing: 8) {
                Button {
                    store.reelStartId = store.looks.first?.id
                    store.showReel = true
                } label: {
                    Text("Reel · \(store.looks.count)")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color(light: 0xf2f0ea, dark: 0xf2f0ea))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(.black.opacity(0.3), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.45), lineWidth: 1))
                }
                .disabled(store.looks.isEmpty)
                .opacity(store.looks.isEmpty ? 0.5 : 1)

                Button { store.showYou = true } label: {
                    Group {
                        if let p = store.activePhoto {
                            ItemThumb(id: p.id, maxDim: 220)
                        } else {
                            T.card2
                        }
                    }
                    .frame(width: 34, height: 34)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1))
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 40)
        .background(LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom))
    }

    // MARK: the tray — "On the fit"

    private var tray: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("ON THE FIT")
                .font(.system(size: 12, weight: .semibold))
                .tracking(1.6)
                .foregroundStyle(.white.opacity(0.78))
                .padding(.bottom, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(primary, id: \.self) { key in
                        slot(catByKey(key))
                    }
                    ForEach(extraCats) { cat in
                        slot(cat)
                    }
                    if !store.hairPresets.isEmpty || !(store.sel["hair"]?.isEmpty ?? true) {
                        hairSlot
                    }
                    anythingSlot
                }
            }
            .padding(.bottom, 18)

            Button {
                if store.generating { store.showGenerating = true }   // back to the progress screen (Stop lives there)
                else { store.startGeneration() }
            } label: {
                Text(store.generating ? makingLabel : store.ctaLabel)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(store.anySelection || store.generating ? T.tint : T.tint.opacity(0.45),
                                in: RoundedRectangle(cornerRadius: 16))
            }
            .disabled(!store.anySelection && !store.generating)

            Text(store.ctaSub)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .padding(.top, 9)
        }
        .padding(.horizontal, 20)
        .padding(.top, 80)
        .padding(.bottom, 10)
        .background(
            LinearGradient(stops: [.init(color: .clear, location: 0),
                                   .init(color: .black.opacity(0.58), location: 0.34),
                                   .init(color: .black.opacity(0.82), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    private func slot(_ cat: Category) -> some View {
        let chosen = store.itemsIn(cat.key).filter { store.isSelected($0) }
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                if let first = chosen.first {
                    ItemThumb(id: first.id, maxDim: 220)
                        .frame(width: 86, height: 86)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(T.tint, lineWidth: 1.5))
                    if chosen.count > 1 {
                        Text("+\(chosen.count - 1)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 20, minHeight: 20)
                            .background(T.tint, in: Capsule())
                            .padding(5)
                    }
                } else {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(.white.opacity(0.12))
                        .frame(width: 86, height: 86)
                        .overlay(Text(cat.icon).font(.system(size: 24)).opacity(0.75))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.35), lineWidth: 1))
                }
            }
            Text(chosen.first?.displayName ?? cat.label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(light: 0xf2f0ea, dark: 0xf2f0ea))
                .lineLimit(1)
                .padding(.top, 7)
                .frame(width: 96, alignment: .leading)   // labels may run into the 10pt gap
            Text(chosen.first.map { $0.swingTag } ?? "Tap to pick")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
                .frame(width: 96, alignment: .leading)
        }
        .frame(width: 86, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { store.closetCat = CatRef(key: cat.key) }
    }

    private var hairSlot: some View {
        let presetLabel = HAIR_PRESETS.first { store.hairPresets.contains($0.id) }?.label
        let count = store.hairPresets.count + (store.sel["hair"]?.count ?? 0)
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 14)
                    .fill(.white.opacity(0.12))
                    .frame(width: 86, height: 86)
                    .overlay(Text("💇").font(.system(size: 24)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(T.tint, lineWidth: 1.5))
                if count > 1 {
                    Text("+\(count - 1)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 20, minHeight: 20)
                        .background(T.tint, in: Capsule())
                        .padding(5)
                }
            }
            Text(presetLabel ?? "A new cut")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(light: 0xf2f0ea, dark: 0xf2f0ea))
                .lineLimit(1)
                .padding(.top, 7)
            Text("Hair")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.62))
        }
        .frame(width: 86)
        .contentShape(Rectangle())
        .onTapGesture { store.closetCat = CatRef(key: "hair") }
    }

    private var anythingSlot: some View {
        VStack(alignment: .leading, spacing: 0) {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.white.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                .frame(width: 86, height: 86)
                .overlay(Text("＋").font(.system(size: 26, weight: .medium)).foregroundStyle(T.tint))
            Text("Anything")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.62))
                .padding(.top, 7)
            Text(store.backdrop.flatMap { backdropById($0)?.label } ?? " ")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.62))
        }
        .frame(width: 86)
        .contentShape(Rectangle())
        .onTapGesture { showAnything = true }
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
