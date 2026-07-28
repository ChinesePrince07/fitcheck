/* Tab 2 — your sheet. Every generated look, newest first, grouped by when
   it was made. Tap one to view it full screen. */

import SwiftUI

struct SheetView: View {
    @EnvironmentObject var store: Store

    private struct LookGroup: Identifiable {
        let id: String
        let title: String
        let looks: [Look]
    }

    private var groups: [LookGroup] {
        let cal = Calendar.current
        let now = Date()
        var out: [LookGroup] = []
        for look in store.looks {
            let d = Date(timeIntervalSince1970: look.createdAt / 1000)
            let title: String
            if let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: now)).day, days < 7 {
                title = "This week"
            } else if cal.isDate(d, equalTo: now, toGranularity: .month) {
                title = "Earlier in \(d.formatted(.dateTime.month(.wide)))"
            } else {
                title = d.formatted(.dateTime.month(.wide).year())
            }
            if let last = out.indices.last, out[last].title == title {
                out[last] = LookGroup(id: title, title: title, looks: out[last].looks + [look])
            } else {
                out.append(LookGroup(id: title, title: title, looks: [look]))
            }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(subtitle)
                        .font(.system(size: 15))
                        .foregroundStyle(T.label2)
                        .padding(.horizontal, 20)

                    if store.looks.isEmpty {
                        VStack(spacing: 8) {
                            Text("Nothing here yet")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(T.label)
                            Text("Pull something off a rail and hit Put it on me — every look lands here.")
                                .font(.system(size: 15))
                                .foregroundStyle(T.label2)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 80)
                    }

                    ForEach(groups) { group in
                        Text(group.title.uppercased())
                            .font(.system(size: 13))
                            .tracking(0.3)
                            .foregroundStyle(T.label3)
                            .padding(.horizontal, 20)
                            .padding(.top, 14)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 14) {
                            ForEach(group.looks) { look in
                                lookTile(look)
                            }
                        }
                        .padding(.horizontal, 20)
                    }

                    Color.clear.frame(height: 12)
                }
                .padding(.top, 4)
            }
            .background(T.paper)
            .navigationTitle("Your sheet")
        }
    }

    private var subtitle: String {
        let n = store.looks.count
        if n == 0 { return "Where you actually decide." }
        return "\(n) look\(n == 1 ? "" : "s") · newest first"
    }

    private func number(of look: Look) -> Int {
        guard let i = store.looks.firstIndex(where: { $0.id == look.id }) else { return 0 }
        return store.looks.count - i
    }

    private func lookTile(_ look: Look) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .overlay(ItemThumb(id: look.id))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(T.sep, lineWidth: 1))
            Text(String(format: "%02d", number(of: look)))
                .font(.system(size: 13))
                .foregroundStyle(T.label3)
        }
        .contentShape(Rectangle())
        .onTapGesture { store.viewingLookId = look.id }
        .contextMenu {
            Button(role: .destructive) { store.deleteLook(look.id) } label: { Label("Delete", systemImage: "trash") }
        }
    }
}
