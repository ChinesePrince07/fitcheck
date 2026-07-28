/* Surface 2 — the reel. Every look full-bleed, swiped like photos; the
   filmstrip is the contact sheet; the money stays visible. Plus the
   making-look progress screen and the docket ("What's in it"). */

import SwiftUI

// MARK: - Generating

struct GeneratingView: View {
    @EnvironmentObject var store: Store
    @State private var phaseStart = Date()

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(light: 0x141210, dark: 0x141210).ignoresSafeArea()
            if let p = store.activePhoto, let ui = ImageStore.load(p.id) {
                // GeometryReader pins the fill to screen bounds — a bare scaledToFill
                // blows the ZStack out past the screen edges
                GeometryReader { geo in
                    Image(uiImage: ui)
                        .resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .blur(radius: 6)
                        .overlay(Color.black.opacity(0.45))
                }
                .ignoresSafeArea()
            }

            VStack(alignment: .leading, spacing: 14) {
                let prog = store.genProgress
                Text((prog?.total ?? 1) > 1 ? "MAKING LOOK \(min((prog?.done ?? 0) + 1, prog?.total ?? 1)) OF \(prog?.total ?? 1)" : "MAKING YOUR LOOK")
                    .font(.system(size: 13, weight: .semibold))
                    .tracking(1.4)
                    .foregroundStyle(.white.opacity(0.72))
                Text(prog?.currentLine ?? "Making your look.")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                // completed looks + a ~40s time estimate within the current one,
                // so the bar moves even on a single-look run
                TimelineView(.periodic(from: .now, by: 0.5)) { timeline in
                    let done = Double(prog?.done ?? 0)
                    let total = Double(max(prog?.total ?? 1, 1))
                    let frac = min(timeline.date.timeIntervalSince(phaseStart) / 40.0, 0.93)
                    ProgressView(value: min((done + frac) / total, 1))
                        .tint(T.tint)
                }
                Text("About forty seconds each. Pocket the phone if you like — it keeps making looks in the background, and we'll nudge you when they're done.")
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
                        Text("Back to the mirror")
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
        .onChange(of: store.genProgress?.done) { _, _ in phaseStart = Date() }
        .interactiveDismissDisabled()
    }
}

// MARK: - The reel

struct ReelView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let ids: [String]              // looks to page through
    let startId: String?           // open on this one
    let fresh: Bool                // just-generated batch vs lookbook browse

    @State private var currentId: String = ""
    @State private var showDocket = false
    @State private var hideChrome = false      // tap the picture to view it clean
    @State private var savedFlash = false

    private var reelLooks: [Look] {
        store.looks.filter { ids.contains($0.id) }
    }
    private var currentLook: Look? { reelLooks.first { $0.id == currentId } }
    private var position: Int {
        (reelLooks.firstIndex { $0.id == currentId } ?? 0) + 1
    }

    var body: some View {
        ZStack {
            Color(light: 0x0e0d0c, dark: 0x0e0d0c).ignoresSafeArea()

            // paged TabView is eager — decode full renders only within one page of the
            // current look, cheap thumbs elsewhere, or a long reel jetsams the app
            GeometryReader { geo in
                let idxById = Dictionary(uniqueKeysWithValues: reelLooks.enumerated().map { ($1.id, $0) })
                let curIdx = idxById[currentId] ?? 0
                TabView(selection: $currentId) {
                    ForEach(reelLooks) { look in
                        Group {
                            if abs((idxById[look.id] ?? 0) - curIdx) <= 1, let ui = ImageStore.load(look.id) {
                                Image(uiImage: ui).resizable().scaledToFill()
                            } else if let ui = ImageStore.thumb(look.id, maxDim: 520) {
                                Image(uiImage: ui).resizable().scaledToFill()
                            } else {
                                T.card2
                            }
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .tag(look.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            .ignoresSafeArea()
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.2)) { hideChrome.toggle() }
            }

            VStack {
                topBar
                Spacer()
                bottomBar
            }
            .opacity(hideChrome ? 0 : 1)
            .allowsHitTesting(!hideChrome)
        }
        .onAppear {
            currentId = startId ?? reelLooks.first?.id ?? ""
        }
        .sheet(isPresented: $showDocket) {
            if let look = currentLook { DocketView(look: look) }
        }
    }

    private var topBar: some View {
        HStack {
            Button("Mirror") { dismiss() }
                .font(.system(size: 17))
                .foregroundStyle(.white)
            Spacer()
            Text(fresh ? "Fresh · \(position) of \(reelLooks.count)" : "\(position) of \(reelLooks.count)")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
            Spacer()
            HStack(spacing: 18) {
                Button { saveToPhotos() } label: {
                    Image(systemName: savedFlash ? "checkmark" : "square.and.arrow.down")
                        .font(.system(size: 17))
                        .foregroundStyle(.white)
                }
                Button("Details") { showDocket = true }
                    .font(.system(size: 17))
                    .foregroundStyle(.white)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(LinearGradient(colors: [.black.opacity(0.6), .clear], startPoint: .top, endPoint: .bottom))
    }

    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let look = currentLook {
                Text(titleLine(look))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 4)
                HStack(alignment: .firstTextBaseline) {
                    Text(madeLine(look))
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.65))
                    Spacer(minLength: 12)
                    Text(priceLine(look))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color(light: 0xff6b45, dark: 0xff6b45))
                }
                .padding(.bottom, 14)
            }

            HStack(spacing: 10) {
                Button { showDocket = true } label: {
                    Text(fresh ? "Keep it" : "Details")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(T.tint, in: RoundedRectangle(cornerRadius: 14))
                }
                Button { toss() } label: {
                    Text(fresh ? "Toss it" : "Toss")
                        .font(.system(size: 17))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.42), lineWidth: 1))
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 90)
        .padding(.bottom, 14)
        .background(
            LinearGradient(stops: [.init(color: .clear, location: 0),
                                   .init(color: .black.opacity(0.62), location: 0.3),
                                   .init(color: .black.opacity(0.85), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    private func lookItems(_ look: Look) -> [Item] {
        look.items.compactMap { ref in store.items.first { $0.id == ref.id } }
    }

    /// "The crew and the chinos"
    private func titleLine(_ look: Look) -> String {
        let names = look.items.map { ref in
            store.items.first { $0.id == ref.id }?.displayName ?? catByKey(ref.cat).label
        }
        if names.isEmpty, let hp = look.hairPreset, let p = hairPresetById(hp) { return p.label }
        return listPhrase(names)
    }

    private func priceLine(_ look: Look) -> String {
        if let total = totalString(lookItems(look)) { return "\(total) to buy" }
        return "All yours"
    }

    private func madeLine(_ look: Look) -> String {
        let d = Date(timeIntervalSince1970: look.createdAt / 1000)
        let cal = Calendar.current
        let day: String
        if cal.isDateInToday(d) { day = "today" }
        else if cal.isDateInYesterday(d) { day = "yesterday" }
        else { day = d.formatted(.dateTime.weekday(.wide).day().month()) }
        return "Made \(day)" + (look.hairPreset != nil || look.backdrop != nil ? " · restyled" : "")
    }

    private func saveToPhotos() {
        guard let ui = ImageStore.load(currentId) else { return }
        UIImageWriteToSavedPhotosAlbum(ui, nil, nil, nil)
        savedFlash = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { savedFlash = false }
    }

    private func toss() {
        guard let look = currentLook else { dismiss(); return }
        let idx = reelLooks.firstIndex { $0.id == look.id } ?? 0
        store.deleteLook(look.id)
        let remaining = reelLooks
        if remaining.isEmpty {
            dismiss()
        } else {
            currentId = remaining[min(idx, remaining.count - 1)].id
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

                    Text("It shows the overall effect, not the fit — small details are invented. Sizes are still your call.")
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
                            ItemThumb(id: item.id, maxDim: 220)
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
            return [prettyHost(item.source?.host), catByKey(item.cat).label].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
        return "Already in your wardrobe"
    }

    private var settingsCard: some View {
        let scene = look.backdrop.flatMap { backdropById($0)?.label } ?? "Your background"
        let hair = look.hairPreset.flatMap { hairPresetById($0)?.label.lowercased() } ?? "your hair"
        let made = Date(timeIntervalSince1970: look.createdAt / 1000).formatted(date: .abbreviated, time: .shortened)
        let model = look.model.flatMap { MODEL_NAMES[$0] } ?? "the model"
        return VStack(spacing: 0) {
            infoRow("The picture", "\(scene) · \(hair)")
            T.sep.frame(height: 0.5).padding(.leading, 16)
            infoRow("Made", "\(made) · ~$\(String(format: "%.2f", COST_PER_LOOK))")
            T.sep.frame(height: 0.5).padding(.leading, 16)
            infoRow("By", model + (look.ms.map { " · \(Int(($0 / 1000).rounded()))s" } ?? ""))
        }
        .background(T.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(T.sep, lineWidth: 1))
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 17)).foregroundStyle(T.label)
            Spacer()
            Text(value).font(.system(size: 17)).foregroundStyle(T.label2).lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
    }
}
