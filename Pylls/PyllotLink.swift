import SwiftUI

// MARK: - Pylls side of the Pyllot link
//
// Pylls publishes a snapshot (screen time, tiles, books, games, sites, requests, wish
// list) and a pairing invite, and applies the commands a paired Pyllot sends. It runs
// every 30 seconds while Pylls is open and whenever Grown-ups → Pyllot is shown.
// Transport and its limits: see Shared/PlaypodLink.swift.

@MainActor
final class PyllotLinkAgent: ObservableObject {
    static let shared = PyllotLinkAgent()

    private static let deviceKey = "pylls.link.device-id.v1"
    private static let codeKey = "pylls.link.code.v1"

    @Published private(set) var links: [ParentLink] = []
    @Published private(set) var lastSync: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var code: String

    let deviceID: String
    private weak var launcher: LauncherStore?
    private var timer: Timer?

    private init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: Self.deviceKey) {
            deviceID = saved
        } else {
            deviceID = UUID().uuidString
            defaults.set(deviceID, forKey: Self.deviceKey)
        }
        if let saved = defaults.string(forKey: Self.codeKey) {
            code = saved
        } else {
            code = PairingInvite.newCode()
            defaults.set(code, forKey: Self.codeKey)
        }
    }

    var kidName: String {
        let name = UserDefaults.standard.string(forKey: PyllsSettingsKeys.childName) ?? ""
        return name.isEmpty ? PyllsSettingsKeys.defaultChildName : name
    }

    var invite: PairingInvite {
        PairingInvite(deviceID: deviceID, kidName: kidName, code: code, created: Date())
    }

    func start(launcher: LauncherStore) {
        self.launcher = launcher
        guard timer == nil else { return }
        sync()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            Task { @MainActor in PyllotLinkAgent.shared.sync() }
        }
    }

    func newCode() {
        code = PairingInvite.newCode()
        UserDefaults.standard.set(code, forKey: Self.codeKey)
        sync()
    }

    func unlink(_ link: ParentLink) {
        try? PlaypodLink.transport.removeLink(parentID: link.parentID, deviceID: deviceID)
        sync()
    }

    func sync() {
        let transport = PlaypodLink.transport
        do {
            try transport.publishInvite(invite)
            links = try transport.links(for: deviceID)
            let commands = try transport.pendingCommands(for: deviceID)
            let linkedParents = Set(links.map(\.parentID))
            var handled: [UUID] = []
            for command in commands {
                // Only parents who paired with this device may change it.
                if linkedParents.contains(command.parentID) { apply(command) }
                handled.append(command.id)
            }
            if !handled.isEmpty { try transport.acknowledge(handled, for: deviceID) }
            links = try transport.links(for: deviceID)
            try transport.publish(makeSnapshot())
            lastSync = Date()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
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
            }
            if let tile { addTile(tile) }
        case .denyRequest(let id):
            if let request = rules.data.requests.first(where: { $0.id == id }) {
                rules.removeRequest(request)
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
        case .unlink:
            try? PlaypodLink.transport.removeLink(parentID: command.parentID, deviceID: deviceID)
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

/// Grown-ups → Pyllot: pairing code + QR, linked parents, unlink.
struct PyllotLinkSection: View {
    @ObservedObject private var agent = PyllotLinkAgent.shared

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
                    Text("In Pyllot, tap Pair a kid and scan this or type the code.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            Button("New code") { agent.newCode() }
            if agent.links.isEmpty {
                Text("No grown-up phones paired yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(agent.links) { link in
                    HStack {
                        Image(systemName: "iphone")
                        Text(link.parentName)
                        Spacer()
                        Button("Unlink", role: .destructive) { agent.unlink(link) }
                            .buttonStyle(.borderless)
                    }
                }
            }
            if let error = agent.lastError {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
        } header: {
            Text("Pyllot (parent app)")
        } footer: {
            Text(PlaypodLink.transport.reachesOtherDevices
                 ? "Pyllot on this Mac sees Pylls’ screen time, requests, and wish list, and can change settings."
                 : "Pairing works with Pyllot on this device for now. Phone-to-iPad sync needs iCloud, which isn’t set up yet.")
        }
        .onAppear { agent.sync() }
    }
}
