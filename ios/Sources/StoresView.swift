/* The store — browse everything you've catalogued, drawer by drawer.
   Adding a store lives in its own sheet so the page stays uncramped;
   Refresh re-reads every drawer's source for restocks (webapp parity). */

import SwiftUI

struct StoresView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var showAddStore = false
    @State private var refreshing = false
    @State private var message: String?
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
            Group {
                if store.catalog.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            HStack(alignment: .center, spacing: 10) {
                                drawerChips
                                sortMenu
                                refreshButton
                            }
                            if let message {
                                Text(message).font(.system(size: 14)).foregroundStyle(T.label2)
                            }
                            grid
                        }
                        .padding(20)
                    }
                }
            }
            .background(T.paper)
            .navigationTitle("The store")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showAddStore = true } label: { Image(systemName: "plus") }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showAddStore) { AddStoreSheet(onAdded: { drawer in drawerFilter = .some(drawer) }) }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Text("Nothing catalogued yet")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(T.label)
            Text("Paste a store or category link and every product lands here as a browsable list — nothing is downloaded until you pull a piece into your wardrobe.")
                .font(.system(size: 15))
                .foregroundStyle(T.label2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button { showAddStore = true } label: {
                Text("Add a store")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .frame(minHeight: 50)
                    .background(T.tint, in: RoundedRectangle(cornerRadius: 14))
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    /// Stores restock constantly — pull anything new into every drawer.
    private var refreshButton: some View {
        Button {
            guard !refreshing else { return }
            refreshing = true
            message = "Refreshing…"
            Task {
                let (added, failed) = await store.refreshCatalog()
                refreshing = false
                message = added > 0
                    ? "Added \(added) new item\(added == 1 ? "" : "s") across your drawers.\(failed ? " (a store was flaky — refresh again)" : "")"
                    : (failed ? "A store was flaky — try refresh again." : "Everything is already up to date.")
            }
        } label: {
            Group {
                if refreshing { ProgressView().controlSize(.small) }
                else { Image(systemName: "arrow.clockwise").font(.system(size: 14, weight: .medium)) }
            }
            .foregroundStyle(T.label2)
            .frame(width: 36, height: 36)
            .background(T.card, in: Circle())
            .overlay(Circle().strokeBorder(T.sep, lineWidth: 1))
        }
        .disabled(refreshing)
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 18) {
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
                do {
                    let label = try await store.materialize(entry)
                    message = "Added “\(entry.name?.isEmpty == false ? entry.name! : "item")” to \(label)."
                } catch {
                    message = error.localizedDescription
                }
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

/* Adding a store gets its own sheet — link, drawer, one button, room to breathe. */
struct AddStoreSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    var onAdded: (String) -> Void

    @State private var urlText = ""
    @State private var drawerText = ""
    @State private var importing = false
    @State private var progress = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Paste a store or category link and every product lands in the catalogue as a browsable list — nothing is downloaded until you pull a piece into your wardrobe.")
                        .font(.system(size: 15))
                        .foregroundStyle(T.label2)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("STORE LINK")
                            .font(.system(size: 13)).tracking(0.3).foregroundStyle(T.label3)
                        TextField("https:// store or category link", text: $urlText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 48)
                            .background(T.field, in: RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(T.sep, lineWidth: 1))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("DRAWER")
                            .font(.system(size: 13)).tracking(0.3).foregroundStyle(T.label3)
                        TextField("Name a drawer for these items (optional)", text: $drawerText)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 48)
                            .background(T.field, in: RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(T.sep, lineWidth: 1))
                        Text("Drawers keep sellers or moods apart — reorder them any time.")
                            .font(.system(size: 13)).foregroundStyle(T.label3)
                    }

                    if let error {
                        Text(error).font(.system(size: 14)).foregroundStyle(T.tint)
                    }

                    Button {
                        Task { await runImport() }
                    } label: {
                        Group {
                            if importing { Text(progress.isEmpty ? "Reading…" : progress) } else { Text("Read the store") }
                        }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(canImport && !importing ? T.tint : T.sep2, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled(!canImport || importing)
                }
                .padding(24)
            }
            .background(T.paper)
            .navigationTitle("Add a store")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear {
                if let clip = UIPasteboard.general.string, clip.hasPrefix("http"), urlText.isEmpty {
                    urlText = clip
                }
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
            onAdded(drawer)
            dismiss()
        }
    }
}
