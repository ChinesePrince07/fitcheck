/* Full-screen look viewer ("14 of 24"), the docket sheet ("What's in it"),
   and the making-look progress screen. */

import SwiftUI

// MARK: - Generating

struct GeneratingView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(light: 0x0e0d0c, dark: 0x0e0d0c).ignoresSafeArea()
            if let p = store.activePhoto, let ui = ImageStore.load(p.id) {
                Image(uiImage: ui)
                    .resizable().scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .blur(radius: 6)
                    .overlay(Color.black.opacity(0.45))
                    .ignoresSafeArea()
            }

            VStack(alignment: .leading, spacing: 14) {
                let prog = store.genProgress
                Text("MAKING LOOK \(min((prog?.done ?? 0) + 1, prog?.total ?? 1)) OF \(prog?.total ?? 1)")
                    .font(.system(size: 13, weight: .semibold))
                    .tracking(1.4)
                    .foregroundStyle(.white.opacity(0.72))
                Text(prog?.currentLine ?? "Making your look.")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                ProgressView(value: Double(prog?.done ?? 0), total: Double(max(prog?.total ?? 1, 1)))
                    .tint(T.tint)
                Text("About forty seconds each. Keep FitCheck open — every look lands in your sheet as it finishes.")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.86))
                    .fixedSize(horizontal: false, vertical: true)
                if let err = prog?.errors.last {
                    Text(err)
                        .font(.system(size: 13))
                        .foregroundStyle(T.tint)
                        .lineLimit(3)
                }
                HStack(spacing: 12) {
                    Button {
                        store.showGenerating = false   // generation keeps running
                    } label: {
                        Text("Put it away")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color(light: 0x17150f, dark: 0x17150f))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Color(light: 0xf2f0ea, dark: 0xf2f0ea), in: RoundedRectangle(cornerRadius: 14))
                    }
                    Button {
                        store.stopGeneration()
                    } label: {
                        Text("Stop")
                            .font(.system(size: 17))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 22)
                            .frame(minHeight: 50)
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.42), lineWidth: 1))
                    }
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 30)
        }
        .interactiveDismissDisabled()
    }
}

// MARK: - Result viewer

struct ResultView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let startId: String

    @State private var currentId: String = ""
    @State private var showDocket = false

    private var currentLook: Look? { store.looks.first { $0.id == currentId } }
    private var position: Int {
        guard let i = store.looks.firstIndex(where: { $0.id == currentId }) else { return 1 }
        return store.looks.count - i   // oldest = 1, matches the sheet numbering
    }

    var body: some View {
        ZStack {
            Color(light: 0x0e0d0c, dark: 0x0e0d0c).ignoresSafeArea()

            TabView(selection: $currentId) {
                ForEach(store.looks) { look in
                    Group {
                        if let ui = ImageStore.load(look.id) {
                            Image(uiImage: ui).resizable().scaledToFit()
                        } else {
                            T.card2
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .tag(look.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()

            VStack {
                topBar
                Spacer()
                bottomBar
            }
        }
        .onAppear { currentId = startId }
        .sheet(isPresented: $showDocket) {
            if let look = currentLook { DocketView(look: look) }
        }
    }

    private var topBar: some View {
        HStack {
            Button("Done") { dismiss() }
                .font(.system(size: 17))
                .foregroundStyle(.white)
            Spacer()
            Text("\(position) of \(store.looks.count)")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
            Spacer()
            Button("Details") { showDocket = true }
                .font(.system(size: 17))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(LinearGradient(colors: [.black.opacity(0.62), .clear], startPoint: .top, endPoint: .bottom))
    }

    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let look = currentLook {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(pieceChips(look), id: \.self) { label in
                            Text(label)
                                .font(.system(size: 14))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7)
                                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.42), lineWidth: 1))
                        }
                    }
                }
                Text(verdictLine(look))
                    .font(.system(size: 17))
                    .foregroundStyle(.white)
            }
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Text("Keep it")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(T.tint, in: RoundedRectangle(cornerRadius: 14))
                }
                Button {
                    notThisOne()
                } label: {
                    Text("Not this one")
                        .font(.system(size: 17))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.42), lineWidth: 1))
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 26)
        .padding(.bottom, 14)
        .background(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.78), location: 0.42)], startPoint: .top, endPoint: .bottom))
    }

    private func lookItems(_ look: Look) -> [Item] {
        look.items.compactMap { ref in store.items.first { $0.id == ref.id } }
    }

    private func pieceChips(_ look: Look) -> [String] {
        var chips: [String] = look.items.map { ref in
            if let item = store.items.first(where: { $0.id == ref.id }) {
                if let m = moneyString(price: item.source?.price, currency: item.source?.currency) {
                    return "\(item.displayName) · \(m)"
                }
                return item.displayName
            }
            return catByKey(ref.cat).label
        }
        if let hp = look.hairPreset, let p = hairPresetById(hp) { chips.append("💇 " + p.label) }
        if let b = look.backdrop, let bd = backdropById(b) { chips.append("🖼 " + bd.label) }
        return chips
    }

    private func verdictLine(_ look: Look) -> String {
        let items = lookItems(look)
        let priced = items.filter { $0.source?.price != nil }
        if let total = totalString(items), !priced.isEmpty {
            return "Looks right on you. \(total) if you buy the \(priced.count == 1 ? "one" : countWord(priced.count)) you don't own."
        }
        return "Looks right on you. Everything in it is yours already."
    }

    private func notThisOne() {
        guard let look = currentLook else { dismiss(); return }
        let idx = store.looks.firstIndex(where: { $0.id == look.id }) ?? 0
        store.deleteLook(look.id)
        if store.looks.isEmpty {
            dismiss()
        } else {
            currentId = store.looks[min(idx, store.looks.count - 1)].id
        }
    }
}

// MARK: - Docket ("What's in it")

struct DocketView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let look: Look

    private var rows: [(ref: LookItemRef, item: Item?)] {
        look.items.map { ref in (ref, store.items.first(where: { i in i.id == ref.id })) }
    }
    private var ownedItems: [Item] { rows.compactMap { $0.item } }
    private var pricedCount: Int { ownedItems.filter { $0.source?.price != nil }.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    itemsCard

                    if let total = totalString(ownedItems) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(pricedCount == 1 ? "One thing to buy" : "\(countWord(pricedCount).capitalized) things to buy")
                                .font(.system(size: 15))
                                .foregroundStyle(T.label2)
                            Spacer()
                            Text(total)
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(T.tint)
                        }
                        .padding(.horizontal, 4)
                    }

                    settingsCard

                    Text(metaLine)
                        .font(.system(size: 13))
                        .foregroundStyle(T.label3)
                        .fixedSize(horizontal: false, vertical: true)

                    if let ui = ImageStore.load(look.id) {
                        ShareLink(item: Image(uiImage: ui), preview: SharePreview("FitCheck look", image: Image(uiImage: ui))) {
                            Text("Share")
                                .font(.system(size: 17))
                                .foregroundStyle(T.label)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(T.sep2, lineWidth: 1))
                        }
                    }
                }
                .padding(20)
            }
            .background(T.paper)
            .navigationTitle("What's in it")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }

    private var itemsCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                HStack(spacing: 14) {
                    Group {
                        if let item = row.item {
                            ItemThumb(id: item.id)
                        } else {
                            T.card2
                        }
                    }
                    .frame(width: 40, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.item?.displayName ?? catByKey(row.ref.cat).label)
                            .font(.system(size: 17))
                            .foregroundStyle(T.label)
                            .lineLimit(1)
                        Text(subtitle(row))
                            .font(.system(size: 14))
                            .foregroundStyle(T.label2)
                            .lineLimit(1)
                    }
                    Spacer()
                    if let item = row.item, let m = moneyString(price: item.source?.price, currency: item.source?.currency) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(m)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(T.label)
                            if let urlStr = item.source?.url, let url = URL(string: urlStr) {
                                Button("Buy") { openURL(url) }
                                    .font(.system(size: 14))
                                    .foregroundStyle(T.tint)
                            }
                        }
                    } else {
                        Text("—")
                            .font(.system(size: 17))
                            .foregroundStyle(T.label3)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                if i < rows.count - 1 { T.sep.frame(height: 0.5).padding(.leading, 16) }
            }
        }
        .background(T.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(T.sep, lineWidth: 1))
    }

    private func subtitle(_ row: (ref: LookItemRef, item: Item?)) -> String {
        guard let item = row.item else { return "No longer in your wardrobe" }
        if item.source?.price != nil {
            return [item.source?.host, catByKey(item.cat).label].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return "Already in your wardrobe"
    }

    private var settingsCard: some View {
        VStack(spacing: 0) {
            infoRow("Standing in", look.backdrop.flatMap { backdropById($0)?.label } ?? "Your own background")
            T.sep.frame(height: 0.5).padding(.leading, 16)
            infoRow("Hair", look.hairPreset.flatMap { hairPresetById($0)?.label } ?? "Your own")
            T.sep.frame(height: 0.5).padding(.leading, 16)
            infoRow("Made", Date(timeIntervalSince1970: look.createdAt / 1000).formatted(date: .abbreviated, time: .shortened))
        }
        .background(T.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(T.sep, lineWidth: 1))
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 17)).foregroundStyle(T.label)
            Spacer()
            Text(value).font(.system(size: 17)).foregroundStyle(T.label2)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
    }

    private var metaLine: String {
        let name = look.model.flatMap { MODEL_NAMES[$0] } ?? "the model"
        let secs = look.ms.map { " in \(Int(($0 / 1000).rounded()))s" } ?? ""
        return "Made by \(name)\(look.size.map { " at \($0)" } ?? "")\(secs) for about $\(String(format: "%.2f", COST_PER_LOOK)). It changes small details, so read it as the overall effect rather than a promise about the garment."
    }
}
