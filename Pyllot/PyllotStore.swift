import SwiftUI
import UserNotifications

/// A kid device this parent paired with.
struct PairedKid: Codable, Identifiable, Equatable {
    var deviceID: String
    var name: String
    var paired: Date = Date()
    var snapshot: KidSnapshot?
    /// Wish-list items the parent marked bought. Kept only in Pyllot so it stays a surprise.
    var boughtWishes: [UUID] = []
    /// Requests already announced in a notification.
    var notifiedRequests: [UUID] = []
    /// Changes sent but not yet picked up by Pylls.
    var outbox: [ParentCommand] = []

    var id: String { deviceID }
}

@MainActor
final class PyllotStore: ObservableObject {
    static let shared = PyllotStore()

    private static let kidsKey = "pyllot.kids.v1"
    private static let parentIDKey = "pyllot.parent-id.v1"
    static let parentNameKey = "pyllot.parent-name.v1"
    static let notificationsKey = "pyllot.notifications.v1"

    @Published private(set) var kids: [PairedKid] = []
    @Published private(set) var lastSync: Date?
    @Published var lastError: String?
    @Published private(set) var pairingInProgress = false

    let parentID: String
    /// Sync to the kids' Pylls: same Wi-Fi first, then the internet relay. See Shared/PlaypodSync.
    let hub: SyncHub
    private var timer: Timer?
    private var syncing = false
    /// Resend schedule for unacknowledged commands and hellos: key → (tries, last try).
    private var retries: [String: (count: Int, last: Date)] = [:]
    /// Debug sample data (CI screenshots): no syncing.
    private(set) var isSample = false

    var parentName: String {
        let n = UserDefaults.standard.string(forKey: Self.parentNameKey) ?? ""
        return n.isEmpty ? "Grown-up" : n
    }

    private init() {
        let d = UserDefaults.standard
        let id: String
        if let saved = d.string(forKey: Self.parentIDKey) {
            id = saved
        } else {
            id = UUID().uuidString
            d.set(id, forKey: Self.parentIDKey)
        }
        parentID = id
        hub = SyncHub(role: .parent, selfID: id, account: "pyllot")
        if let raw = d.data(forKey: Self.kidsKey), let saved = try? JSONDecoder().decode([PairedKid].self, from: raw) {
            kids = saved
        }
        hub.onEnvelope = { [weak self] envelope, pairing, _ in self?.handle(envelope, pairing: pairing) }
        hub.onLocalPeerReady = { [weak self] _ in self?.sync() }
        if PyllotDebug.sample { loadSample() }
    }

    private func save() {
        guard !isSample else { return }
        if let raw = try? JSONEncoder().encode(kids) { UserDefaults.standard.set(raw, forKey: Self.kidsKey) }
    }

    func kid(_ deviceID: String) -> PairedKid? { kids.first { $0.deviceID == deviceID } }

    // MARK: Status

    /// "Connected on Wi-Fi" / "Connected over internet" / "Waiting for kid’s device".
    var statusText: String {
        isSample ? "Sample kids · not syncing" : hub.status().text(for: .parent)
    }

    var status: SyncStatus { isSample ? .waiting : hub.status() }

    func statusText(for kid: PairedKid) -> String {
        if isSample { return "Sample" }
        if hub.pairing(kid.deviceID) == nil { return "Pair again to sync (older pairing)" }
        return hub.status(for: kid.deviceID).text(for: .parent)
    }

    // MARK: Sync

    func start() {
        guard timer == nil else { return }
        if !isSample { hub.start() }
        sync()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in
            Task { @MainActor in PyllotStore.shared.sync() }
        }
    }

    func sync() {
        guard !isSample else { lastSync = Date(); return }
        Task { await syncNow() }
    }

    private func syncNow() async {
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        await hub.pollRelay()
        let now = Date()
        for kid in kids where hub.pairing(kid.deviceID) != nil {
            var payload = SyncPayload()
            let helloKey = "hello:" + kid.deviceID
            if kid.snapshot == nil, retryDue(helloKey, now: now) {
                payload.hello = ParentLink(parentID: parentID, parentName: parentName, deviceID: kid.deviceID)
            }
            let local = hub.isLocal(kid.deviceID)
            let due = kid.outbox.filter { local ? retryDue("cmd-local:" + $0.id.uuidString, now: now, base: 30) : retryDue("cmd:" + $0.id.uuidString, now: now) }
            if !due.isEmpty { payload.commands = due }
            guard !payload.isEmpty else { continue }
            if let via = await hub.send(payload, to: kid.deviceID) {
                if payload.hello != nil { markTried(helloKey, now: now) }
                for c in due { markTried((via == .wifi ? "cmd-local:" : "cmd:") + c.id.uuidString, now: now) }
            }
        }
        lastSync = Date()
        lastError = hub.relayError
        save()
    }

    /// Resends back off: 5, 15, 30, then every 60 minutes (relay messages wait 12 h on ntfy.sh,
    /// so the first one is usually enough). On Wi-Fi, every `base` seconds.
    private func retryDue(_ key: String, now: Date, base: TimeInterval? = nil) -> Bool {
        guard let r = retries[key] else { return true }
        let wait: TimeInterval
        if let base { wait = base } else { wait = [5.0, 15.0, 30.0, 60.0][min(max(r.count - 1, 0), 3)] * 60 }
        return now.timeIntervalSince(r.last) >= wait
    }

    private func markTried(_ key: String, now: Date) {
        retries[key] = ((retries[key]?.count ?? 0) + 1, now)
    }

    private func handle(_ envelope: SyncEnvelope, pairing: SyncPairing?) {
        guard let pairing, let i = kids.firstIndex(where: { $0.deviceID == pairing.peerID }) else { return }
        if envelope.payload.unlink == true {
            // Unlinked in Pylls.
            kids.remove(at: i)
            hub.removePairing(peerID: pairing.peerID)
            save()
            return
        }
        if let acks = envelope.payload.acks, !acks.isEmpty {
            kids[i].outbox.removeAll { acks.contains($0.id) }
            for id in acks {
                retries["cmd:" + id.uuidString] = nil
                retries["cmd-local:" + id.uuidString] = nil
            }
        }
        if var snap = envelope.payload.snapshot, snap.deviceID == pairing.peerID {
            announceNewRequests(snap, kidIndex: i)
            // Changes still on their way keep showing until Pylls has applied them.
            for command in kids[i].outbox { Self.preview(command.action, on: &snap) }
            kids[i].snapshot = snap
            kids[i].name = snap.kidName
            hub.rename(peerID: pairing.peerID, to: snap.kidName)
            retries["hello:" + pairing.peerID] = nil
        }
        save()
    }

    // MARK: Pairing

    /// Pairs with a scanned/pasted QR link (works anywhere) or a typed 6-digit code
    /// (exchanged over the same Wi-Fi, see `CodePairing`).
    func pair(using text: String) async throws -> PairedKid {
        let invite: PairingInvite
        if let parsed = PairingInvite.parse(text) {
            guard parsed.secret != nil else { throw PlaypodLinkError.oldPylls }
            invite = parsed
        } else {
            pairingInProgress = true
            defer { pairingInProgress = false }
            invite = try await hub.pairWithCode(text)
        }
        guard let secret = invite.secret else { throw PlaypodLinkError.oldPylls }
        hub.addPairing(SyncPairing(peerID: invite.deviceID, peerName: invite.kidName, secret: secret))
        let kid = PairedKid(deviceID: invite.deviceID, name: invite.kidName)
        if let i = kids.firstIndex(where: { $0.deviceID == kid.deviceID }) {
            kids[i].name = kid.name
            kids[i].outbox = []
        } else {
            kids.append(kid)
        }
        save()
        // Tell Pylls who paired; it answers with its first snapshot.
        retries["hello:" + invite.deviceID] = nil
        let hello = SyncPayload(hello: ParentLink(parentID: parentID, parentName: parentName, deviceID: invite.deviceID))
        if await hub.send(hello, to: invite.deviceID) != nil { markTried("hello:" + invite.deviceID, now: Date()) }
        return kids.first { $0.deviceID == invite.deviceID } ?? kid
    }

    func unlink(_ kid: PairedKid) {
        if !isSample {
            let id = kid.deviceID
            Task {
                await hub.send(SyncPayload(unlink: true), to: id)
                hub.removePairing(peerID: id)
            }
        }
        kids.removeAll { $0.deviceID == kid.deviceID }
        save()
    }

    // MARK: Commands

    /// Sends a change to the kid's Pylls and shows it here right away.
    func send(_ action: ParentAction, to deviceID: String) {
        guard let i = kids.firstIndex(where: { $0.deviceID == deviceID }) else { return }
        let command = ParentCommand(deviceID: deviceID, parentID: parentID, parentName: parentName, action: action)
        if !isSample {
            guard hub.pairing(deviceID) != nil else {
                lastError = "Pair \(kids[i].name) again to send changes."
                return
            }
            kids[i].outbox.append(command)
            Task {
                if let via = await hub.send(SyncPayload(commands: [command]), to: deviceID) {
                    markTried((via == .wifi ? "cmd-local:" : "cmd:") + command.id.uuidString, now: Date())
                }
            }
        }
        if var snap = kids[i].snapshot {
            Self.preview(action, on: &snap)
            kids[i].snapshot = snap
        }
        save()
    }

    func toggleBought(_ wish: LinkedWish, for deviceID: String) {
        guard let i = kids.firstIndex(where: { $0.deviceID == deviceID }) else { return }
        if let j = kids[i].boughtWishes.firstIndex(of: wish.id) {
            kids[i].boughtWishes.remove(at: j)
        } else {
            kids[i].boughtWishes.append(wish.id)
        }
        save()
    }

    /// What the change will look like once Pylls applies it.
    static func preview(_ action: ParentAction, on s: inout KidSnapshot) {
        switch action {
        case .setAgeGroup(let g): s.ageGroup = g
        case .setDailyLimit(_, let m): s.dailyLimitMinutes = m
        case .setBedtime(_, let on, let start, let end):
            s.bedtimeEnabled = on; s.bedtimeStart = start; s.bedtimeEnd = end
        case .addTime(_, let m): s.extraMinutesToday += m
        case .timesUp:
            if let left = s.minutesLeft { s.extraMinutesToday -= left }
        case .approveRequest(let id, let tile):
            s.requests.removeAll { $0.id == id }
            if let tile { if tile.kind == "game" { s.games.append(tile) } else { s.tiles.append(tile) } }
        case .denyRequest(let id): s.requests.removeAll { $0.id == id }
        case .addTile(let tile):
            if tile.kind == "game" { s.games.append(tile) } else { s.tiles.append(tile) }
        case .removeTile(let id):
            s.tiles.removeAll { $0.id == id }
            s.games.removeAll { $0.id == id }
        case .addBook(let title, _): s.books.append(LinkedBook(title: title))
        case .removeBook(let id): s.books.removeAll { $0.id == id }
        case .setApprovedSites(let on): s.approvedSitesEnabled = on
        case .addWebsite(let d): if !s.approvedDomains.contains(d) { s.approvedDomains.append(d) }
        case .removeWebsite(let d): s.approvedDomains.removeAll { $0 == d }
        case .setHolidayMode(let m): s.holidayMode = m
        case .setAIKey: s.aiConfigured = true
        case .setParentPIN: s.pinSet = true
        case .setSchedule(let slots): s.editExtras { $0.schedule = slots }
        case .addChore(let c): s.editExtras { $0.chores.append(c) }
        case .removeChore(let id): s.editExtras { $0.chores.removeAll { $0.id == id } }
        case .approveChore(let id):
            s.editExtras { e in if let i = e.chores.firstIndex(where: { $0.id == id }) { e.chores[i].state = "approved" } }
        case .declineChore(let id):
            s.editExtras { e in if let i = e.chores.firstIndex(where: { $0.id == id }) { e.chores[i].state = "declined" } }
        case .ping: break
        case .pauseNow(let m): s.editExtras { $0.pausedUntil = m > 0 ? Date().addingTimeInterval(Double(m) * 60) : Date.distantFuture }
        case .resume: s.editExtras { $0.pausedUntil = nil }
        case .customize(let c):
            s.editExtras { $0.customization = c }
            if !c.kidName.isEmpty { s.kidName = c.kidName }
            s.ageGroup = c.ageGroup
        case .unlink: break
        }
    }

    // MARK: Notifications

    static func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func announceNewRequests(_ snap: KidSnapshot, kidIndex i: Int) {
        let new = snap.requests.filter { !kids[i].notifiedRequests.contains($0.id) }
        guard !new.isEmpty else { return }
        kids[i].notifiedRequests.append(contentsOf: new.map(\.id))
        if kids[i].notifiedRequests.count > 200 { kids[i].notifiedRequests.removeFirst(kids[i].notifiedRequests.count - 200) }
        guard UserDefaults.standard.object(forKey: Self.notificationsKey) as? Bool ?? true else { return }
        for request in new {
            let content = UNMutableNotificationContent()
            content.title = "\(snap.kidName) is asking"
            content.body = request.text
            content.sound = .default
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: request.id.uuidString, content: content, trigger: nil))
        }
    }

    // MARK: Sample data (debug only, for CI screenshots)

    private func loadSample() {
        isSample = true
        let now = Date()
        var maya = KidSnapshot(deviceID: "sample-maya", kidName: "Maya", ageGroup: "kids")
        maya.dailyLimitMinutes = 90
        maya.usedMinutesToday = 62
        maya.bedtimeEnabled = true
        maya.bedtimeStart = 20 * 60 + 30
        maya.bedtimeEnd = 7 * 60
        maya.tiles = [LinkedTile(name: "YouTube Kids", urlString: "youtubekids://", kind: "app"),
                      LinkedTile(name: "PBS KIDS Video", urlString: "pbskidsvideo://", kind: "app"),
                      LinkedTile(name: "Khan Academy Kids", urlString: "https://learn.khanacademy.org/khan-academy-kids/", kind: "website")]
        maya.games = [LinkedTile(name: "PBS KIDS Games", urlString: "https://pbskids.org/games", kind: "game"),
                      LinkedTile(name: "Santa Tracker", urlString: "https://www.noradsanta.org", kind: "game"),
                      LinkedTile(name: "Sesame Street Games", urlString: "https://www.sesamestreet.org/games", kind: "game")]
        maya.books = [LinkedBook(title: "The Snowy Day"), LinkedBook(title: "Space Facts", isPDF: true)]
        maya.requests = [LinkedRequest(text: "Can I get Toca Boca World?", group: "kids", date: now.addingTimeInterval(-600)),
                         LinkedRequest(text: "10 more minutes please", group: "kids", date: now.addingTimeInterval(-120))]
        maya.wishes = [LinkedWish(text: "Art set with markers"), LinkedWish(text: "Soccer ball"), LinkedWish(text: "A book about space")]
        maya.activity = [LinkedActivity(name: "PBS KIDS Games", start: now.addingTimeInterval(-1800), seconds: 1260),
                         LinkedActivity(name: "The Snowy Day", start: now.addingTimeInterval(-5400), seconds: 900),
                         LinkedActivity(name: "YouTube Kids", start: now.addingTimeInterval(-9000), seconds: 1560)]
        maya.pinSet = true
        maya.appVersion = "1.4.0"
        var mx = KidExtras()
        mx.streak = 6
        mx.stickersEarned = 14
        mx.weekDays = [48, 72, 35, 90, 61, 84, 62]
        mx.weekMinutesByKind = ["Games": 168, "Apps": 142, "Learning": 64, "Books": 50, "Websites": 28]
        mx.topItems = [LinkedUsage(name: "PBS KIDS Games", kind: "Games", minutes: 121),
                       LinkedUsage(name: "YouTube Kids", kind: "Apps", minutes: 98),
                       LinkedUsage(name: "ABC", kind: "Learning", minutes: 40),
                       LinkedUsage(name: "The Snowy Day", kind: "Books", minutes: 35),
                       LinkedUsage(name: "Santa Tracker", kind: "Games", minutes: 30)]
        mx.approvedThisWeek = 5
        mx.deniedThisWeek = 2
        mx.chores = [LinkedChore(title: "Make your bed", minutes: 5, state: "done", doneAt: now.addingTimeInterval(-900)),
                     LinkedChore(title: "Feed the cat", minutes: 10),
                     LinkedChore(title: "Tidy the toy box", minutes: 15, state: "approved")]
        mx.schedule = DowntimeSlot.defaults().map { var d = $0; d.enabled = true; d.start = $0.weekday == 6 || $0.weekday == 7 ? 21 * 60 : 20 * 60; return d }
        mx.customization = KidCustomization(kidName: "Maya", ageGroup: "kids", themeColor: "purple",
                                            tileOrder: maya.tiles.map(\.id), hiddenTiles: [maya.tiles[2].id],
                                            favoriteSubjects: ["Animals", "Space"], readingLevel: "Early reader",
                                            welcomeMessage: "Hi Maya! Great job on your streak!", liquidGlass: false,
                                            stickers: true, doodle: true, boredom: true, windDown: true)
        maya.extras = mx

        var leo = KidSnapshot(deviceID: "sample-leo", kidName: "Leo", ageGroup: "tweens")
        leo.dailyLimitMinutes = 120
        leo.usedMinutesToday = 35
        leo.approvedSitesEnabled = true
        leo.approvedDomains = ["khanacademy.org", "kids.nationalgeographic.com", "pbskids.org", "noradsanta.org"]
        leo.tiles = [LinkedTile(name: "Duolingo", urlString: "duolingo://", kind: "app"),
                     LinkedTile(name: "Minecraft", urlString: "minecraft://", kind: "app")]
        leo.games = [LinkedTile(name: "Coolmath Games", urlString: "https://www.coolmathgames.com", kind: "game")]
        leo.requests = [LinkedRequest(text: "Can I add scratch.mit.edu?", group: "tweens", date: now.addingTimeInterval(-3000))]
        leo.wishes = [LinkedWish(text: "LEGO space shuttle"), LinkedWish(text: "Headphones")]
        leo.aiConfigured = true
        leo.pinSet = true
        leo.appVersion = "1.3.1"

        var lily = KidSnapshot(deviceID: "sample-lily", kidName: "Lily", ageGroup: "little")
        lily.dailyLimitMinutes = 45
        lily.usedMinutesToday = 45
        lily.tiles = [LinkedTile(name: "Lingokids", urlString: "lingokids://", kind: "app")]
        lily.appVersion = "1.3.1"

        kids = [PairedKid(deviceID: maya.deviceID, name: "Maya", snapshot: maya, boughtWishes: [maya.wishes[1].id]),
                PairedKid(deviceID: leo.deviceID, name: "Leo", snapshot: leo),
                PairedKid(deviceID: lily.deviceID, name: "Lily", snapshot: lily)]
        UserDefaults.standard.set("Jonathan", forKey: Self.parentNameKey)
    }
}

/// Debug-only launch options used by CI screenshots, e.g. `-PyllotSample YES -PyllotScreen kid`.
enum PyllotDebug {
    static var sample: Bool {
#if DEBUG
        UserDefaults.standard.bool(forKey: "PyllotSample")
#else
        false
#endif
    }

    /// home | kid | requests | pair | settings
    static var screen: String? {
#if DEBUG
        UserDefaults.standard.string(forKey: "PyllotScreen")
#else
        nil
#endif
    }

    static var kidIndex: Int {
#if DEBUG
        UserDefaults.standard.integer(forKey: "PyllotKid")
#else
        0
#endif
    }
}
