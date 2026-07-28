/* Tab 3 — you. Photos, sync, and the limits stated plainly. */

import SwiftUI
import UserNotifications

struct YouView: View {
    @EnvironmentObject var store: Store
    @State private var secretDraft = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    section("Photos of you") {
                        PersonPhotosGrid()
                    } footer: {
                        Text("Full length, front on, arms clear of your sides. That is all it needs.")
                    }

                    section("Across your devices") {
                        card {
                            HStack {
                                Text("Passphrase").foregroundStyle(T.label)
                                Spacer()
                                SecureField("none — sync off", text: $secretDraft)
                                    .multilineTextAlignment(.trailing)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .foregroundStyle(T.label2)
                                    .onSubmit { saveSecret() }
                            }
                            .font(.system(size: 17))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            divider
                            HStack {
                                Text("Last synced").foregroundStyle(T.label)
                                Spacer()
                                Text(syncLine).foregroundStyle(T.label2)
                            }
                            .font(.system(size: 17))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            divider
                            Button {
                                saveSecret()
                                Task { await store.syncNow(silent: false) }
                            } label: {
                                HStack {
                                    Text("Sync now").foregroundStyle(store.syncEnabled || !secretDraft.isEmpty ? T.tint : T.label3)
                                    Spacer()
                                }
                                .font(.system(size: 17))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                            }
                            .disabled(!store.syncEnabled && secretDraft.isEmpty)
                        }
                    } footer: {
                        Text("Only garment names and links travel. Your photos and your looks stay on this phone.")
                    }

                    section("Look and feel") {
                        card {
                            HStack {
                                Text("Appearance").foregroundStyle(T.label)
                                Spacer()
                                Picker("", selection: Binding(get: { store.appearance }, set: { store.appearance = $0 })) {
                                    Text("Match iPhone").tag("")
                                    Text("Light").tag("light")
                                    Text("Dark").tag("dark")
                                }
                                .pickerStyle(.menu)
                                .tint(T.label2)
                            }
                            .font(.system(size: 17))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            divider
                            Toggle(isOn: Binding(get: { store.notifyEnabled }, set: { setNotify($0) })) {
                                Text("Tell me when a look is ready").foregroundStyle(T.label)
                            }
                            .font(.system(size: 17))
                            .tint(T.tint)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                        }
                    } footer: {
                        EmptyView()
                    }

                    section("Worth knowing") {
                        card {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("FitCheck shows you the overall effect, not the fit. It cannot tell you whether a size is right, and it invents small details — a stitch, a logo, a shadow.")
                                Text("Each look costs about $\(String(format: "%.2f", COST_PER_LOOK)) to make and takes about forty seconds. Built by one person, for fun.")
                            }
                            .font(.system(size: 15))
                            .foregroundStyle(T.label2)
                            .padding(16)
                        }
                    } footer: {
                        EmptyView()
                    }

                    Color.clear.frame(height: 12)
                }
                .padding(.top, 4)
            }
            .background(T.paper)
            .navigationTitle("You")
            .onAppear { secretDraft = store.syncSecret }
        }
    }

    private var syncLine: String {
        if let s = store.syncStatus { return s }
        guard store.syncEnabled else { return "Sync off" }
        guard let t = store.lastSynced else { return "Not yet" }
        return t.formatted(.relative(presentation: .named))
    }

    private func saveSecret() {
        let s = secretDraft.trimmingCharacters(in: .whitespaces)
        guard s != store.syncSecret else { return }
        store.syncSecret = s
        if !s.isEmpty { Task { await store.syncNow(silent: true) } }
    }

    private func setNotify(_ on: Bool) {
        store.notifyEnabled = on
        if on {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    // MARK: layout helpers

    private func section<C: View, F: View>(_ title: String, @ViewBuilder content: () -> C, @ViewBuilder footer: () -> F) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 13))
                .tracking(0.3)
                .foregroundStyle(T.label3)
                .padding(.leading, 4)
            content()
            footer()
                .font(.system(size: 13))
                .foregroundStyle(T.label3)
                .padding(.leading, 4)
        }
        .padding(.horizontal, 20)
    }

    private func card<C: View>(@ViewBuilder content: () -> C) -> some View {
        VStack(spacing: 0) { content() }
            .background(T.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(T.sep, lineWidth: 1))
    }

    private var divider: some View {
        T.sep.frame(height: 0.5).padding(.leading, 16)
    }
}
