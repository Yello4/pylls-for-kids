import SwiftUI
import CryptoKit

// MARK: - Pylls side of the Pyllot link
//
// Pylls sends a snapshot (screen time, tiles, books, games, sites, requests, wish list,
// settings) to each paired Pyllot and applies the commands it sends back. Messages go over
// the same Wi-Fi when Pyllot is reachable there, otherwise through the internet relay
// (unless a grown-up turned "Sync over the internet" off). See Shared/PlaypodSync.
//
// Relay budget: ntfy.sh allows 250 messages a day per IP address, so a snapshot goes over
// the relay only when something a parent acts on changed (at most every 15 s), when only
// screen-time minutes changed (at most every 5 min), or as a 15-minute check-in. On Wi-Fi
// it goes whenever anything changed.

@MainActor
final class PyllotLinkAgent: ObservableObject {
    static let shared = PyllotLinkAgent()

    private static let deviceKey = "pylls.link.device-id.v1"
    private static let codeKey = "pylls.link.code.v1"
    private static let appliedKey = "pylls.link.applied.v1"

    @Published private(set) var lastSync: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var code: String

    let deviceID: String
    let hub: SyncHub
    private weak var launcher: LauncherStore?
    private var timer: Timer?
    /// Command ids already applied (a resent command is acknowledged again, not re-applied).
    private var applied: MessageDeduper
    private var pendingAcks: [String: [UUID]] = [:]
    private var lastSent: [String: SentMark] = [:]
    private var pairingWindowUntil: Date?
    private var syncing = false
    private var publishing = false
    private var publishAgain = false

    private struct SentMark {
        var full: String
        var important: String
        var date: Date
        var via: SyncVia
    }

    private init() {
        let defaults = UserDefaults.standard
        let device: String
        if let saved = defaults.string(forKey: Self.deviceKey) {
            device = saved
        } else {
            device = UUID().uuidString
            defaults.set(device, forKey: Self.deviceKey)
        }
        deviceID = device
        if let saved = defaults.string(forKey: Self.codeKey) {
            code = saved
        } else {
            let fresh = PairingInvite.newCode()
            code = fresh
            defaults.set(fresh, forKey: Self.codeKey)
        }
        if let raw = defaults.data(forKey: Self.appliedKey), let saved = try? JSONDecoder().decode(MessageDeduper.self, from: raw) {
            applied = saved
        } else {
            applied = MessageDeduper(capacity: 500)
        }
        hub = SyncHub(role: .kid, selfID: device, account: "pylls")
        if hub.pendingSecret == nil { hub.rotatePendingSecret() }
        hub.makeGrant = { [weak self] in self?.invite }
        hub.onTooManyCodeFailures = { [weak self] in self?.newCode() }
        hub.onEnvelope = { [weak self] envelope, pairing, _ in self?.handle(envelope, pairing: pairing) }
        hub.onLocalPeerReady = { [weak self] _ in self?.publishSoon() }
    }

    var kidName: String {
        let name = UserDefaults.standard.string(forKey: PyllsSettingsKeys.childName) ?? ""
        return name.isEmpty ? PyllsSettingsKeys.defaultChildName : name
    }

    /// What the QR code holds (and what the 6-digit code hands over on Wi-Fi):
    /// this device, the code, and the pending pairing's relay topic + key.
    var invite: PairingInvite {
        PairingInvite(deviceID: deviceID, kidName: kidName, code: code, created: Date(), secret: hub.pendingSecret)
    }

    var links: [ParentLink] {
        hub.pairings.map { ParentLink(parentID: $0.peerID, parentName: $0.peerName, deviceID: deviceID, linked: $0.created) }
    }

    func start(launcher: LauncherStore) {
        self.launcher = launcher
        guard timer == nil else { return }
        hub.start()
        sync()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            Task { @MainActor in PyllotLinkAgent.shared.sync() }
        }
    }

    /// Grown-ups → Pyllot is showing: answer the 6-digit code on Wi-Fi and watch the QR
    /// code's relay topic (for 10 more minutes after it closes).
    func openPairing() {
        hub.pairingCode = code
        pairingWindowUntil = Date().addingTimeInterval(10 * 60)
        sync()
    }

    func closePairing() {
        hub.pairingCode = nil
        pairingWindowUntil = Date().addingTimeInterval(10 * 60)
    }

    func newCode() {
        code = PairingInvite.newCode()
        UserDefaults.standard.set(code, forKey: Self.codeKey)
        hub.rotatePendingSecret()
        if hub.pairingCode != nil { hub.pairingCode = code }
        objectWillChange.send()
    }

    func unlink(_ link: ParentLink) {
        Task {
            await hub.send(SyncPayload(unlink: true), to: link.parentID)
            hub.removePairing(peerID: link.parentID)
            lastSent[link.parentID] = nil
            objectWillChange.send()
        }
    }

    func sync() {
        Task { await syncNow() }
    }

    private func syncNow() async {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        let pairingWindow = hub.pairingCode != nil || (pairingWindowUntil.map { $0 > Date() } ?? false)
        await hub.pollRelay(includePending: pairingWindow)
        await publishSnapshots()
        lastSync = Date()
        lastError = PlaypodSyncSettings.internetEnabled ? hub.relayError : nil
    }

    private func publishSoon() {
        Task { await publishSnapshots() }
    }

    // MARK: Incoming

    private func handle(_ envelope: SyncEnvelope, pairing: SyncPairing?) {
        guard let pairing else {
            // A parent used the QR code / 6-digit code: adopt the pending secret for it.
            guard let hello = envelope.payload.hello, hello.deviceID == deviceID, hello.parentID == envelope.sender,
                  let secret = hub.pendingSecret else { return }
            hub.addPairing(SyncPairing(peerID: envelope.sender, peerName: hello.parentName, secret: secret))
            hub.rotatePendingSecret()
            lastSent[envelope.sender] = nil
            objectWillChange.send()
            publishSoon()
            return
        }
        if let hello = envelope.payload.hello, hello.parentID == pairing.peerID {
            hub.rename(peerID: pairing.peerID, to: hello.parentName)
        }
        if envelope.payload.unlink == true {
            hub.removePairing(peerID: pairing.peerID)
            lastSent[pairing.peerID] = nil
            objectWillChange.send()
            return
        }
        let commands = (envelope.payload.commands ?? []).sorted { $0.sent < $1.sent }
        guard !commands.isEmpty else { return }
        for command in commands {
            // Only the parent this pairing belongs to may change this device.
            guard command.parentID == pairing.peerID, command.deviceID == deviceID else { continue }
            if applied.insert(command.id) { apply(command) }
            pendingAcks[pairing.peerID, default: []].append(command.id)
        }
        if let raw = try? JSONEncoder().encode(applied) { UserDefaults.standard.set(raw, forKey: Self.appliedKey) }
        objectWillChange.send()
        publishSoon()
    }

    // MARK: Outgoing

    private func publishSnapshots() async {
        guard !publishing else { publishAgain = true; return }
        publishing = true
        defer { publishing = false }
        repeat {
            publishAgain = false
            guard !hub.pairings.isEmpty else { return }
            let snap = makeSnapshot()
            let full = Self.fingerprint(snap, importantOnly: false)
            let important = Self.fingerprint(snap, importantOnly: true)
            let now = Date()
            for p in hub.pairings {
                let acks = pendingAcks[p.peerID] ?? []
                let local = hub.isLocal(p.peerID)
                var due = true
                if acks.isEmpty, let prev = lastSent[p.peerID] {
                    let age = now.timeIntervalSince(prev.date)
                    if local {
                        due = prev.full != full || prev.via != .wifi || age >= 120
                    } else {
                        due = (prev.important != important && age >= 15)
                            || (prev.full != full && age >= 5 * 60)
                            || (prev.via == .wifi && age >= 15)
                            || age >= 15 * 60
                    }
                }
                guard due else { continue }
                var payload = SyncPayload(snapshot: snap)
                if !acks.isEmpty { payload.acks = acks }
                if let via = await hub.send(payload, to: p.peerID) {
                    lastSent[p.peerID] = SentMark(full: full, important: important, date: now, via: via)
                    pendingAcks[p.peerID]?.removeAll { acks.contains($0) }
                    if pendingAcks[p.peerID]?.isEmpty == true { pendingAcks[p.peerID] = nil }
                }
            }
        } while publishAgain
    }

    /// Hash of the snapshot without its timestamp (and, for `importantOnly`, without the
    /// minutes used and activity, which change every minute while the kid plays).
    private static func fingerprint(_ snapshot: KidSnapshot, importantOnly: Bool) -> String {
        var s = snapshot
        s.updated = Date(timeIntervalSince1970: 0)
        if importantOnly {
            s.usedMinutesToday = 0
            s.activity = []
            s.extras?.weekDays = []
            s.extras?.weekMinutesByKind = [:]
            s.extras?.topItems = []
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(s)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Snapshot

    private var currentGroup: AgeGroup {
        AgeGroup(rawValue: UserDefaults.standard.string(forKey: AgeGroup.storageKey) ?? "") ?? .default
    }

    private func makeSnapshot() -> KidSnapshot {
        let rules = KidRulesStore.shared
        let group = currentGroup
        let r = rules.rules(for: group)
        let today = KidRulesStore.dayString()
        let data = rules.data
        let used = data.usageDay == today ? (data.usedSeconds[group.rawValue] ?? 0) : 0
        let extra = data.usageDay == today ? (data.extraMinutes[group.rawValue] ?? 0) : 0

        var snap = KidSnapshot(deviceID: deviceID, kidName: kidName, ageGroup: group.rawValue)
        snap.dailyLimitMinutes = r.dailyLimitMinutes
        snap.usedMinutesToday = used / 60
        snap.extraMinutesToday = extra
        snap.bedtimeEnabled = r.bedtimeEnabled
        snap.bedtimeStart = r.bedtimeStart
        snap.bedtimeEnd = r.bedtimeEnd
        snap.approvedSitesEnabled = data.approvedSitesEnabled
        snap.approvedDomains = data.approvedDomains
        snap.requests = data.requests.map { LinkedRequest(id: $0.id, text: $0.text, group: $0.group, date: $0.date) }
        snap.activity = data.activity.prefix(30).map { LinkedActivity(id: $0.id, name: $0.name, start: $0.start, seconds: $0.seconds) }
        snap.wishes = HolidayStore.shared.data.wishes.map { LinkedWish(id: $0.id, text: $0.text, link: $0.link) }
        if let launcher {
            snap.tiles = launcher.shortcuts.map { s in
                let web = s.urlString.lowercased().hasPrefix("http")
                return LinkedTile(id: s.id, name: s.name, urlString: s.urlString,
                                  kind: web && s.appStoreID == nil ? "website" : "app", onHome: s.showOnHome)
            }
            snap.games = launcher.games(for: group).map {
                LinkedTile(id: $0.id, name: $0.name, urlString: $0.urlString, kind: "game")
            }
            snap.books = launcher.books.map { LinkedBook(id: $0.id, title: $0.title, isPDF: $0.isPDF) }
        }
        snap.holidayMode = UserDefaults.standard.string(forKey: HolidayTheme.modeKey) ?? "auto"
        snap.aiConfigured = PyllKeychain.read() != nil
        snap.pinSet = ParentPINStore.read() != nil
        snap.appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        snap.extras = KidFunStore.shared.extras(rules: rules, launcher: launcher)
        snap.updated = Date()
        return snap
    }

    // MARK: Commands

    private func apply(_ command: ParentCommand) {
        let rules = KidRulesStore.shared
        func group(_ raw: String) -> AgeGroup { AgeGroup(rawValue: raw) ?? currentGroup }

        switch command.action {
        case .setAgeGroup(let raw):
            if AgeGroup(rawValue: raw) != nil { UserDefaults.standard.set(raw, forKey: AgeGroup.storageKey) }
        case .setDailyLimit(let g, let minutes):
            var r = rules.rules(for: group(g))
            r.dailyLimitMinutes = max(0, minutes)
            rules.setRules(r, for: group(g))
        case .setBedtime(let g, let enabled, let start, let end):
            var r = rules.rules(for: group(g))
            r.bedtimeEnabled = enabled
            r.bedtimeStart = start
            r.bedtimeEnd = end
            rules.setRules(r, for: group(g))
        case .addTime(let g, let minutes):
            rules.extend(minutes: minutes, for: group(g))
        case .timesUp(let g):
            // Uses up what's left today. Needs a daily limit to be set.
            if let left = rules.remainingSeconds(for: group(g)), left > 0 {
                rules.extend(minutes: -(left / 60 + 1), for: group(g))
            }
        case .approveRequest(let id, let tile):
            if let request = rules.data.requests.first(where: { $0.id == id }) {
                rules.removeRequest(request)
                KidFunStore.shared.recordRequest(approved: true)
            }
            if let tile { addTile(tile) }
        case .denyRequest(let id):
            if let request = rules.data.requests.first(where: { $0.id == id }) {
                rules.removeRequest(request)
                KidFunStore.shared.recordRequest(approved: false)
            }
        case .addTile(let tile):
            addTile(tile)
        case .removeTile(let id):
            if let launcher, let s = launcher.shortcuts.first(where: { $0.id == id }) { launcher.remove(s) }
        case .addBook(let title, let url):
            launcher?.addBook(KidBook(title: title, urlString: url, colorIndex: LauncherPalette.royalBlue))
        case .removeBook(let id):
            if let launcher, let b = launcher.books.first(where: { $0.id == id }) { launcher.removeBook(b) }
        case .setApprovedSites(let enabled):
            rules.binding(\.approvedSitesEnabled).wrappedValue = enabled
        case .addWebsite(let domain):
            rules.addDomain(domain)
        case .removeWebsite(let domain):
            if let i = rules.data.approvedDomains.firstIndex(of: domain) { rules.removeDomains(at: IndexSet(integer: i)) }
        case .setHolidayMode(let mode):
            if ["auto", "on", "off"].contains(mode) { UserDefaults.standard.set(mode, forKey: HolidayTheme.modeKey) }
        case .setAIKey(let key):
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { _ = PyllKeychain.save(trimmed) }
        case .setParentPIN(let pin):
            if pin.count >= 4, pin.allSatisfy(\.isNumber) { ParentPINStore.save(pin) }
        case .setSchedule, .addChore, .removeChore, .approveChore, .declineChore, .ping, .pauseNow, .resume, .customize:
            KidFunStore.shared.apply(command.action, from: command.parentName, rules: rules, launcher: launcher)
        case .unlink:
            hub.removePairing(peerID: command.parentID)
            lastSent[command.parentID] = nil
        }
    }

    private func addTile(_ tile: LinkedTile) {
        guard let launcher else { return }
        if tile.kind == "game" {
            let game = KidAppShortcut(name: tile.name, urlString: tile.urlString, symbol: "gamecontroller.fill",
                                      colorIndex: LauncherPalette.red)
            launcher.addGame(game, to: currentGroup)
        } else {
            guard !launcher.shortcuts.contains(where: { $0.urlString == tile.urlString && $0.name == tile.name }) else { return }
            let symbol = tile.kind == "website" ? "globe" : "app.badge.fill"
            launcher.add(KidAppShortcut(name: tile.name, urlString: tile.urlString, symbol: symbol,
                                        colorIndex: LauncherPalette.royalBlue))
        }
    }
}

/// Grown-ups → Pyllot: pairing code + QR, sync status, internet sync switch, linked parents.
struct PyllotLinkSection: View {
    @ObservedObject private var agent = PyllotLinkAgent.shared
    @ObservedObject private var hub = PyllotLinkAgent.shared.hub
    @AppStorage(PlaypodSyncSettings.internetKey) private var internetSync = true
    @AppStorage(PlaypodSyncSettings.relayURLKey) private var relayURL = RelayClient.defaultBaseURL
    @State private var relayDraft = ""
    @State private var relayMessage: String?
    @AppStorage(LiquidGlass.key) private var glass = false

    var body: some View {
        Section {
            HStack(alignment: .center, spacing: 16) {
                PlaypodQRView(text: agent.invite.url.absoluteString)
                    .frame(width: 120, height: 120)
                    .padding(6)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 6) {
                    Text("Pairing code")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(String(agent.code.prefix(3))) \(String(agent.code.suffix(3)))")
                        .font(.system(size: 30, weight: .black, design: .rounded))
                        .monospacedDigit()
                    Text("In Pyllot, tap Pair a kid and scan this (works anywhere) or type the code (same Wi-Fi).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            Button("New code") { agent.newCode() }
                .playpodGlassButton(glass)

            HStack(spacing: 8) {
                Image(systemName: hub.status().symbol)
                    .foregroundStyle(hub.status() == .wifi || hub.status() == .internet ? Color.green : Color.secondary)
                Text(hub.status().text(for: .kid))
                    .font(.subheadline.weight(.semibold))
            }
            .accessibilityElement(children: .combine)

            Toggle("Sync over the internet", isOn: $internetSync)
                .onChange(of: internetSync) { _ in agent.sync() }

            if agent.links.isEmpty {
                Text("No grown-up phones paired yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(agent.links) { link in
                    HStack {
                        Image(systemName: "iphone")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(link.parentName)
                            Text(hub.status(for: link.parentID).text(for: .kid))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Unlink", role: .destructive) { agent.unlink(link) }
                            .buttonStyle(.borderless)
                    }
                }
            }
            if let error = agent.lastError, internetSync {
                Text(error).font(.footnote).foregroundStyle(.red)
            }

            DisclosureGroup("Relay server") {
                TextField(RelayClient.defaultBaseURL, text: $relayDraft)
                    .autocorrectionDisabled()
#if os(iOS)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
#endif
                Button("Save relay address") {
                    if RelayClient.validatedURL(relayDraft) != nil {
                        relayURL = relayDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        relayMessage = "Saved. Use the same address in Pyllot."
                    } else {
                        relayMessage = "Use an https:// address, e.g. https://ntfy.sh"
                    }
                }
                if let relayMessage {
                    Text(relayMessage).font(.footnote).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Pyllot (parent app)")
        } footer: {
            Text("On the same Wi-Fi, Pylls and Pyllot talk directly. Away from home they use an internet relay (\(PlaypodSyncSettings.relayBaseURL.host ?? "ntfy.sh")), a public server that only passes along locked (end-to-end encrypted) messages. Turn internet sync off to sync on Wi-Fi only.")
        }
        .onAppear {
            relayDraft = relayURL
            agent.openPairing()
        }
        .onDisappear { agent.closePairing() }
    }
}
