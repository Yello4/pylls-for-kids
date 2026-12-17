import SwiftUI

struct PyllotHomeView: View {
    @EnvironmentObject private var store: PyllotStore
    @Binding var path: [PyllotRoute]
    @AppStorage(LiquidGlass.key) private var glass = false

    private var pendingCount: Int {
        store.kids.reduce(0) { $0 + ($1.snapshot?.requests.count ?? 0) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                header
                if pendingCount > 0 {
                    requestsBanner
                }
                if store.kids.isEmpty {
                    emptyState
                } else {
                    ForEach(store.kids) { kid in
                        Button { path.append(.kid(kid.deviceID)) } label: {
                            KidCard(kid: kid, syncLine: store.statusText(for: kid))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button { path.append(.pair) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 22, weight: .bold))
                        Text("PAIR A KID")
                            .font(PyllotTheme.heavy(18))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(glass ? PyllotTheme.band.opacity(0.7) : PyllotTheme.band, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .playpodGlass(glass, in: RoundedRectangle(cornerRadius: 22, style: .continuous), interactive: true)
                    .shadow(color: PyllotTheme.band.opacity(0.35), radius: 8, y: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Pair a kid")

                syncFooter
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 30)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(PyllotTheme.cream.ignoresSafeArea())
        .playpodGlassBars(glass)
        .refreshable { store.sync() }
#if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
#endif
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            PyllotMascot()
                .frame(width: 64, height: 52)
            VStack(alignment: .leading, spacing: 0) {
                PyllotOutlinedText("Pyllot", size: 40)
                Text("by Playpod")
                    .font(PyllotTheme.rounded(13, .bold))
                    .foregroundStyle(PyllotTheme.deepBlue)
                    .padding(.leading, 4)
            }
            Spacer()
            Button { path.append(.settings) } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(PyllotTheme.band)
                    .frame(width: 44, height: 44)
                    .background(glass ? Color.clear : Color.white, in: Circle())
                    .playpodGlass(glass, in: Circle(), interactive: true)
                    .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
    }

    private var requestsBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(PyllotTheme.orange, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(pendingCount == 1 ? "1 REQUEST WAITING" : "\(pendingCount) REQUESTS WAITING")
                    .font(PyllotTheme.heavy(15))
                    .foregroundStyle(PyllotTheme.ink)
                Text("Open a kid to approve or decline.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(PyllotTheme.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            PyllotMascot().frame(width: 96, height: 83)
                .padding(.top, 24)
            Text("NO KIDS PAIRED YET")
                .font(PyllotTheme.heavy(20))
                .foregroundStyle(PyllotTheme.ink)
            Text("On your kid’s device, open Pylls → Grown-ups → Pyllot, then scan the code or type it here.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(white: 0.35))
                .padding(.horizontal, 20)
        }
        .padding(.bottom, 8)
    }

    private var syncFooter: some View {
        VStack(spacing: 6) {
            SyncStatusPill(status: store.status, text: store.statusText)
            if let error = store.lastError {
                Text(error).font(.footnote).foregroundStyle(PyllotTheme.red)
            }
            if let last = store.lastSync {
                Text("Checked \(last.formatted(date: .omitted, time: .shortened))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
    }
}

/// "Connected on Wi-Fi" / "Connected over internet" / "Waiting for kid’s device".
struct SyncStatusPill: View {
    let status: SyncStatus
    let text: String

    private var connected: Bool { status == .wifi || status == .internet }

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(connected ? PyllotTheme.green : PyllotTheme.orange)
                .frame(width: 10, height: 10)
            Text(text)
                .font(PyllotTheme.rounded(14, .bold))
                .foregroundStyle(PyllotTheme.ink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.white, in: Capsule())
        .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sync: \(text)")
    }
}

struct KidCard: View {
    let kid: PairedKid
    var syncLine: String? = nil
    @AppStorage(LiquidGlass.key) private var glass = false

    var body: some View {
        let snap = kid.snapshot
        let group = snap?.group ?? .kids
        HStack(spacing: 14) {
            KidAvatar(name: kid.name, group: group)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(kid.name.uppercased())
                        .font(PyllotTheme.heavy(20))
                        .foregroundStyle(PyllotTheme.ink)
                    Text(group.title)
                        .font(PyllotTheme.rounded(12, .bold))
                        .foregroundStyle(PyllotTheme.color(for: group))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(PyllotTheme.color(for: group).opacity(0.14), in: Capsule())
                }
                if let snap {
                    if snap.dailyLimitMinutes > 0 {
                        UsageBar(used: snap.usedMinutesToday, limit: snap.dailyLimitMinutes + snap.extraMinutesToday)
                        Text(usageText(snap))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(snap.usedMinutesToday) min today · no daily limit")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Waiting for Pylls to check in…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let syncLine {
                    Text(syncLine)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if let count = snap?.requests.count, count > 0 {
                Text("\(count)")
                    .font(PyllotTheme.heavy(15))
                    .foregroundStyle(.white)
                    .frame(minWidth: 28, minHeight: 28)
                    .background(PyllotTheme.orange, in: Circle())
                    .accessibilityLabel("\(count) requests")
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color(white: 0.6))
        }
        .padding(16)
        .background(glass ? Color.clear : Color.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .playpodGlass(glass, in: RoundedRectangle(cornerRadius: 24, style: .continuous), interactive: true)
        .shadow(color: .black.opacity(0.07), radius: 6, y: 3)
        .contentShape(Rectangle())
    }

    private func usageText(_ s: KidSnapshot) -> String {
        guard let left = s.minutesLeft else { return "" }
        return left == 0 ? "Time’s up for today" : "\(s.usedMinutesToday) of \(s.dailyLimitMinutes + s.extraMinutesToday) min · \(left) left"
    }
}

struct PyllotSettingsView: View {
    @EnvironmentObject private var store: PyllotStore
    @AppStorage(PyllotStore.parentNameKey) private var parentName = ""
    @AppStorage(PyllotStore.notificationsKey) private var notifications = true
    @AppStorage(LiquidGlass.key) private var liquidGlass = false
    @AppStorage(PlaypodSyncSettings.relayURLKey) private var relayURL = RelayClient.defaultBaseURL
    @State private var relayDraft = ""
    @State private var relayMessage: String?

    var body: some View {
        Form {
            Section {
                TextField("Your name (shown in Pylls)", text: $parentName)
            } header: {
                Text("You")
            }
            Section {
                Toggle("Notify me about requests", isOn: $notifications)
                    .onChange(of: notifications) { on in
                        if on { PyllotStore.requestNotificationPermission() }
                    }
            } header: {
                Text("Notifications")
            } footer: {
                Text("Pyllot tells you when a kid asks for an app, more time, or a website.")
            }
            Section {
                HStack {
                    Text("Status")
                    Spacer()
                    SyncStatusPill(status: store.status, text: store.statusText)
                }
                ForEach(store.kids) { kid in
                    LabeledContent(kid.name, value: store.statusText(for: kid))
                }
                Text("On the same Wi-Fi, Pyllot talks to Pylls directly. Away from home it uses an internet relay (\(PlaypodSyncSettings.relayBaseURL.host ?? "ntfy.sh")), a public server that only passes along end-to-end encrypted messages; it can see when messages are sent, not what’s in them. No account needed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Sync")
            }
            Section {
                TextField(RelayClient.defaultBaseURL, text: $relayDraft)
                    .autocorrectionDisabled()
                    .pyllotURLField()
                Button("Save relay address") {
                    if RelayClient.validatedURL(relayDraft) != nil {
                        relayURL = relayDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        relayMessage = "Saved. Use the same address in Pylls (Grown-ups → Pyllot → Relay server)."
                    } else {
                        relayMessage = "Use an https:// address, e.g. https://ntfy.sh"
                    }
                }
                if let relayMessage {
                    Text(relayMessage).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Relay server")
            } footer: {
                Text("ntfy.sh by default. You can run your own ntfy server and enter its address here and in Pylls.")
            }
            Section {
                Toggle("Liquid Glass", isOn: $liquidGlass)
            } header: {
                Text("Look")
            } footer: {
                Text("Off keeps the classic Pyllot look. " + LiquidGlass.settingFootnote)
            }
            Section {
                LabeledContent("App", value: "Pyllot by Playpod")
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            } header: {
                Text("About")
            }
        }
        .navigationTitle("Settings")
        .pyllotInlineTitle()
        .onAppear { relayDraft = relayURL }
    }
}
