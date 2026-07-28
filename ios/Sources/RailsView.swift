/* Tab 1 — the rails. Pull garments off the rails, then "Put it on me".
   One horizontal rail per category with items; hair presets and backdrops as chips. */

import SwiftUI
import PhotosUI

struct ItemThumb: View {
    let id: String

    var body: some View {
        if let ui = ImageStore.load(id) {
            Image(uiImage: ui).resizable().scaledToFill()
        } else {
            T.card2
        }
    }
}

struct ItemCard: View {
    @EnvironmentObject var store: Store
    let item: Item

    var body: some View {
        let selected = store.isSelected(item)
        VStack(alignment: .leading, spacing: 1) {
            ZStack(alignment: .topTrailing) {
                ItemThumb(id: item.id)
                    .frame(width: 132, height: 176)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? T.tint : T.sep, lineWidth: selected ? 3 : 1))
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(T.tint, in: Circle())
                        .padding(8)
                }
            }
            Text(item.displayName)
                .font(.system(size: 15))
                .foregroundStyle(T.label)
                .lineLimit(1)
                .padding(.top, 7)
            Text(item.swingTag)
                .font(.system(size: 14))
                .foregroundStyle(T.label2)
                .lineLimit(1)
        }
        .frame(width: 132)
        .contentShape(Rectangle())
        .onTapGesture { store.toggle(item) }
        .contextMenu {
            if let urlStr = item.source?.url, let url = URL(string: urlStr) {
                Link(destination: url) { Label("View at \(item.source?.host ?? "shop")", systemImage: "arrow.up.right") }
            }
            Button(role: .destructive) { store.deleteItem(item.id) } label: { Label("Delete", systemImage: "trash") }
        }
    }
}

struct RailsView: View {
    @EnvironmentObject var store: Store
    @State private var swapShowing = false
    @State private var path: [String] = []   // pushed category keys

    private var railCats: [Category] { CATS.filter { !store.itemsIn($0.key).isEmpty } }
    private var emptyCats: [Category] { CATS.filter { store.itemsIn($0.key).isEmpty } }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Two rails, one question.")
                        .font(.system(size: 15))
                        .foregroundStyle(T.label2)
                        .padding(.horizontal, 20)

                    thatsYou

                    ForEach(railCats) { cat in
                        rail(cat)
                    }

                    chipSection(title: "A new cut") {
                        ForEach(HAIR_PRESETS) { p in
                            chip(label: p.label, selected: store.hairPresets.contains(p.id)) {
                                store.toggleHairPreset(p.id)
                            }
                        }
                    }

                    chipSection(title: "Standing in") {
                        ForEach(BACKDROPS) { b in
                            chip(label: b.label, selected: store.backdrop == b.id) {
                                store.backdrop = store.backdrop == b.id ? nil : b.id
                            }
                        }
                    }

                    if !emptyCats.isEmpty {
                        Menu {
                            // Buttons, not NavigationLinks — links inside a Menu don't fire
                            ForEach(emptyCats) { cat in
                                Button("\(cat.icon)  \(cat.label)") { path.append(cat.key) }
                            }
                        } label: {
                            HStack {
                                Text("Add to another rail")
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                            }
                            .font(.system(size: 17))
                            .foregroundStyle(T.tint)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 48)
                            .background(T.card, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(T.sep, lineWidth: 1))
                        }
                        .padding(.horizontal, 20)
                    }

                    Color.clear.frame(height: 8)
                }
                .padding(.top, 4)
            }
            .background(T.paper)
            .navigationTitle("Wardrobe")
            .navigationDestination(for: String.self) { catKey in
                PickerView(catKey: catKey)
            }
            .safeAreaInset(edge: .bottom) { putItOnMe }
            .sheet(isPresented: $swapShowing) { SwapSheet() }
        }
    }

    // MARK: pieces

    private var thatsYou: some View {
        HStack(spacing: 14) {
            Group {
                if let p = store.activePhoto {
                    ItemThumb(id: p.id)
                } else {
                    Image(systemName: "person.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(T.label3)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(T.card2)
                }
            }
            .frame(width: 52, height: 66)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(store.activePhoto == nil ? "Add a photo of you" : "That's you")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(T.label)
                Text(store.activePhoto.map { photoSubtitle($0) } ?? "Full length, front on — that's all it needs.")
                    .font(.system(size: 14))
                    .foregroundStyle(T.label2)
                    .lineLimit(1)
            }
            Spacer()
            Text(store.activePhoto == nil ? "Add" : "Swap")
                .font(.system(size: 15))
                .foregroundStyle(T.tint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(T.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(T.sep, lineWidth: 1))
        .padding(.horizontal, 20)
        .contentShape(Rectangle())
        .onTapGesture { swapShowing = true }
    }

    private func photoSubtitle(_ p: PersonPhoto) -> String {
        let d = Date(timeIntervalSince1970: p.createdAt / 1000)
        return "Photo from \(d.formatted(.dateTime.month(.wide))) · full length, front on"
    }

    private func rail(_ cat: Category) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(cat.label)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(T.label)
                Spacer()
                NavigationLink(value: cat.key) {
                    Text("All \(store.itemsIn(cat.key).count) ›")
                        .font(.system(size: 15))
                        .foregroundStyle(T.tint)
                }
            }
            .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(store.itemsIn(cat.key)) { item in
                        ItemCard(item: item)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private func chipSection<C: View>(title: String, @ViewBuilder chips: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(T.label)
                .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { chips() }
                    .padding(.horizontal, 20)
            }
        }
    }

    private func chip(label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 15, weight: selected ? .medium : .regular))
                .foregroundStyle(selected ? T.paper : T.label2)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(selected ? AnyShapeStyle(T.label) : AnyShapeStyle(T.card), in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(selected ? Color.clear : T.sep, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var putItOnMe: some View {
        VStack(spacing: 8) {
            Text(store.summaryLine)
                .font(.system(size: 15))
                .foregroundStyle(T.label2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(2)
            Button {
                store.startGeneration()
            } label: {
                Text("Put it on me")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(store.anySelection && store.activePhoto != nil && !store.generating ? T.tint : T.sep2,
                                in: RoundedRectangle(cornerRadius: 14))
            }
            .disabled(!store.anySelection || store.activePhoto == nil || store.generating)
            Text(store.costLine)
                .font(.system(size: 13))
                .foregroundStyle(T.label3)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(.thinMaterial)
        .overlay(alignment: .top) { T.sep.frame(height: 0.5) }
    }
}

/// Photos-of-you grid in a sheet — used by the "That's you / Swap" card.
struct SwapSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                PersonPhotosGrid()
                    .padding(20)
            }
            .background(T.paper)
            .navigationTitle("Photos of you")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Shared grid: pick the in-use photo, add new ones, delete via context menu.
struct PersonPhotosGrid: View {
    @EnvironmentObject var store: Store
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 14) {
            ForEach(store.photos) { p in
                VStack(alignment: .leading, spacing: 6) {
                    Color.clear
                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                        .overlay(ItemThumb(id: p.id))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(p.id == store.activePhotoId ? T.tint : T.sep, lineWidth: p.id == store.activePhotoId ? 3 : 1))
                    Text(p.id == store.activePhotoId ? "In use" : monthLabel(p))
                        .font(.system(size: 13, weight: p.id == store.activePhotoId ? .semibold : .regular))
                        .foregroundStyle(p.id == store.activePhotoId ? T.tint : T.label3)
                }
                .contentShape(Rectangle())
                .onTapGesture { store.setActivePhoto(p.id) }
                .contextMenu {
                    Button(role: .destructive) { store.deletePhoto(p.id) } label: { Label("Delete", systemImage: "trash") }
                }
            }
            PhotosPicker(selection: $pickerItem, matching: .images) {
                VStack(spacing: 4) {
                    Text("＋").font(.system(size: 26)).foregroundStyle(T.tint)
                    Text("Add").font(.system(size: 12)).foregroundStyle(T.label3)
                }
                .frame(maxWidth: .infinity)
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(T.sep2, style: StrokeStyle(lineWidth: 1.5, dash: [5])))
            }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let ui = UIImage(data: data) {
                    store.addPersonPhoto(ui)
                }
                pickerItem = nil
            }
        }
    }

    private func monthLabel(_ p: PersonPhoto) -> String {
        Date(timeIntervalSince1970: p.createdAt / 1000).formatted(.dateTime.month(.wide))
    }
}
