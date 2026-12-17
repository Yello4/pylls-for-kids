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

    let parentID: String
    var transport: PlaypodLinkTransport = PlaypodLink.transport
    private var timer: Timer?
    /// Debug sample data (CI screenshots): don't touch the mailbox.
    private(set) var isSample = false

    var parentName: String {
        let n = UserDefaults.standard.string(forKey: Self.parentNameKey) ?? ""
        return n.isEmpty ? "Grown-up" : n
    }

    private init() {
        let d = UserDefaults.standard
        if let id = d.string(forKey: Self.parentIDKey) {
            parentID = id
        } else {
            parentID = UUID().uuidString
            d.set(parentID, forKey: Self.parentIDKey)
        }
        if let raw = d.data(forKey: Self.kidsKey), let saved = try? JSONDecoder().decode([PairedKid].self, from: raw) {
            kids = saved
        }
        if PyllotDebug.sample { loadSample() }
    }

    private func save() {
        guard !isSample else { return }
        if let raw = try? JSONEncoder().encode(kids) { UserDefaults.standard.set(raw, forKey: Self.kidsKey) }
    }

    func kid(_ deviceID: String) -> PairedKid? { kids.first { $0.deviceID == deviceID } }

    // MARK: Sync

    func start() {
        guard timer == nil else { return }
        sync()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in
            Task { @MainActor in PyllotStore.shared.sync() }
        }
    }

    func sync() {
        guard !isSample else { lastSync = Date(); return }
        do {
            for i in kids.indices {
                let id = kids[i].deviceID
                if let snap = try transport.snapshot(for: id) {
                    announceNewRequests(snap, kidIndex: i)
                    kids[i].snapshot = snap
                    kids[i].name = snap.kidName
                }
                // Anything Pylls has picked up is gone from the mailbox.
                let pending = Set(try transport.pendingCommands(for: id).map(\.id))
                kids[i].outbox.removeAll { !pending.contains($0.id) }
            }
            lastSync = Date()
            lastError = nil
            save()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: Pairing

    /// Pairs with a scanned/pasted link or a typed 6-digit code.
    func pair(using text: String) throws -> PairedKid {
        let invite: PairingInvite
        if let parsed = PairingInvite.parse(text) {
            invite = parsed
        } else if let found = try transport.findInvite(code: text) {
            invite = found
        } else {
            throw PlaypodLinkError.badCode
        }
        try transport.recordLink(ParentLink(parentID: parentID, parentName: parentName, deviceID: invite.deviceID))
        var kid = PairedKid(deviceID: invite.deviceID, name: invite.kidName)
        kid.snapshot = try? transport.snapshot(for: invite.deviceID)
        if let i = kids.firstIndex(where: { $0.deviceID == kid.deviceID }) {
            kids[i].name = kid.name
            kids[i].snapshot = kid.snapshot ?? kids[i].snapshot
        } else {
            kids.append(kid)
        }
        save()
        return kid
    }

    func unlink(_ kid: PairedKid) {
        if !isSample {
            try? transport.send(ParentCommand(deviceID: kid.deviceID, parentID: parentID, parentName: parentName, action: .unlink))
            try? transport.removeLink(parentID: parentID, deviceID: kid.deviceID)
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
            do {
                try transport.send(command)
                kids[i].outbox.append(command)
            } catch {
                lastError = error.localizedDescription
                return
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
                      LinkedTile(name: "NORAD Tracks Santa", urlString: "https://www.noradsanta.org", kind: "game"),
                      LinkedTile(name: "Sesame Street Games", urlString: "https://www.sesamestreet.org/games", kind: "game")]
        maya.books = [LinkedBook(title: "The Snowy Day"), LinkedBook(title: "Space Facts", isPDF: true)]
        maya.requests = [LinkedRequest(text: "Can I get Toca Boca World?", group: "kids", date: now.addingTimeInterval(-600)),
                         LinkedRequest(text: "10 more minutes please", group: "kids", date: now.addingTimeInterval(-120))]
        maya.wishes = [LinkedWish(text: "Art set with markers"), LinkedWish(text: "Soccer ball"), LinkedWish(text: "A book about space")]
        maya.activity = [LinkedActivity(name: "PBS KIDS Games", start: now.addingTimeInterval(-1800), seconds: 1260),
                         LinkedActivity(name: "The Snowy Day", start: now.addingTimeInterval(-5400), seconds: 900),
                         LinkedActivity(name: "YouTube Kids", start: now.addingTimeInterval(-9000), seconds: 1560)]
        maya.pinSet = true
        maya.appVersion = "1.3.1"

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
