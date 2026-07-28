/* The store — paste a Yupoo store or category link, catalogue every product as a
   lightweight browsable list (drawers), tap one to pull it into your wardrobe.
   Same flow as the webapp's Catalogue; entries sync through /api/sync. */

import SwiftUI

struct StoresView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""
    @State private var drawerText = ""
    @State private var importing = false
    @State private var progress = ""
    @State private var error: String?
    @State private var drawerFilter: String??   // nil = All; .some(name) = that drawer ("" = Unsorted)
    @State private var busy: Set<String> = []

    private var drawers: [String] { store.currentDrawers() }
    private var filtered: [CatalogEntry] {
        let base: [CatalogEntry]
        if let f = drawerFilter, let name = f {
            base = store.catalog.filter { ($0.drawer ?? "") == name }
        } else {
            base = store.catalog
        }
        return store.sortedCatalog(base)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Paste a store or category link and every product lands here as a browsable list — nothing is downloaded until you pull a piece into your wardrobe.")
                        .font(.system(size: 14))
                        .foregroundStyle(T.label2)

                    importForm

                    if let error {
                        Text(error).font(.system(size: 14)).foregroundStyle(T.tint)
                    }

                    if !store.catalog.isEmpty {
                        HStack(alignment: .center) {
                            drawerChips
                            sortMenu
                        }
                        grid
                    } else if !importing {
                        VStack(spacing: 8) {
                            Text("Nothing catalogued yet")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(T.label)
                            Text("Read a store above and its pieces show up here.")
                                .font(.system(size: 15))
                                .foregroundStyle(T.label2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                    }
                }
                .padding(20)
            }
            .background(T.paper)
            .navigationTitle("The store")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private var importForm: some View {
        VStack(spacing: 8) {
            TextField("https:// store or category link", text: $urlText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(T.field, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(T.sep, lineWidth: 1))
            HStack(spacing: 8) {
                TextField("Drawer name (optional)", text: $drawerText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(T.field, in: RoundedRectangle(cornerRadius: 11))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(T.sep, lineWidth: 1))
                Button {
                    Task { await runImport() }
                } label: {
                    Group {
                        if importing { Text(progress.isEmpty ? "Reading…" : progress) } else { Text("Read the store") }
                    }
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(canImport ? T.tint : T.sep2, in: RoundedRectangle(cornerRadius: 11))
                }
                .disabled(!canImport || importing)
            }
        }
    }

    private var canImport: Bool {
        urlText.trimmingCharacters(in: .whitespaces).hasPrefix("http")
    }

    private func runImport() async {
        importing = true
        error = nil
        progress = ""
        let drawer = drawerText.trimmingCharacters(in: .whitespaces)
        let before = store.catalog.count
        let watcher = Task { @MainActor in     // live count while pages stream in
            while !Task.isCancelled {
                progress = "Reading… \(store.catalog.count - before)"
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        let (added, failed) = await store.importStore(urlText.trimmingCharacters(in: .whitespaces), drawer: drawer)
        watcher.cancel()
        importing = false
        if added == 0 {
            error = failed ? "Network hiccup reading the store — try again to resume."
                : (store.catalog.isEmpty ? "Couldn't read that store page." : "No new items — that store is already catalogued.")
        } else {
            drawerFilter = .some(drawer)
            error = nil
        }
    }

    private var drawerChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("All · \(store.catalog.count)", selected: drawerFilter == nil) { drawerFilter = nil }
                ForEach(drawers, id: \.self) { d in
                    let count = store.catalog.filter { ($0.drawer ?? "") == d }.count
                    chip("\(d.isEmpty ? "Unsorted" : d) · \(count)", selected: drawerFilter == .some(d)) {
                        drawerFilter = .some(d)
                    }
                    .contextMenu {   // hold a drawer to reorder it — synced like the webapp
                        Button { store.moveDrawer(d, dir: -1) } label: { Label("Move earlier", systemImage: "arrow.left") }
                        Button { store.moveDrawer(d, dir: 1) } label: { Label("Move later", systemImage: "arrow.right") }
                    }
                }
            }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort", selection: Binding(get: { store.catalogSort }, set: { store.catalogSort = $0 })) {
                Text("Added").tag("added")
                Text("Updated").tag("updated")
                Text("Name").tag("name")
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(T.label2)
                .frame(width: 36, height: 36)
                .background(T.card, in: Circle())
                .overlay(Circle().strokeBorder(T.sep, lineWidth: 1))
        }
    }

    private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 14, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? T.paper : T.label2)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(selected ? AnyShapeStyle(T.label) : AnyShapeStyle(T.card), in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? Color.clear : T.sep, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 14) {
            ForEach(filtered) { entry in
                tile(entry)
            }
        }
    }

    private func tile(_ entry: CatalogEntry) -> some View {
        let owned = store.hasInWardrobe(entry)
        let isBusy = busy.contains(entry.id)
        return VStack(alignment: .leading, spacing: 4) {
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .overlay(
                    AsyncImage(url: entry.image.map { API.proxiedImageURL($0) }) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() } else { T.card2 }
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(owned ? T.tint : T.sep, lineWidth: owned ? 2.5 : 1))
                .overlay {
                    if isBusy {
                        ProgressView().tint(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
                    } else if owned {
                        VStack {
                            HStack {
                                Spacer()
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 20, height: 20)
                                    .background(T.tint, in: Circle())
                                    .padding(5)
                            }
                            Spacer()
                        }
                    }
                }
            Text(entry.name?.isEmpty == false ? entry.name! : catByKey(entry.category ?? "other").label)
                .font(.system(size: 12))
                .foregroundStyle(owned ? T.label3 : T.label)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !owned, !isBusy else { return }
            busy.insert(entry.id)
            Task {
                do { try await store.materialize(entry) }
                catch { self.error = error.localizedDescription }
                busy.remove(entry.id)
            }
        }
        .contextMenu {
            if let urlStr = entry.albumUrl, let url = URL(string: urlStr) {
                Link(destination: url) { Label("View at \(prettyHost(entry.host) ?? "store")", systemImage: "arrow.up.right") }
            }
            Button(role: .destructive) { store.deleteCatalogEntry(entry.id) } label: { Label("Remove", systemImage: "trash") }
        }
    }
}
