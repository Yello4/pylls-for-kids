import Foundation
import Security
import CryptoKit
import MultipeerConnectivity

// MARK: - Playpod sync hub (both apps)
//
// One hub per app (`role` .kid in Pylls, .parent in Pyllot). It keeps the pairings
// (peer id + `SyncSecret`), and sends each message through the first `SyncTransport`
// that can reach the other device:
//   1. `LocalSyncTransport`  – MultipeerConnectivity on the same Wi-Fi (no account needed).
//   2. `RelaySyncTransport`  – an ntfy relay over HTTPS (ntfy.sh by default; a setting).
// Incoming relay messages are pulled with `pollRelay()` (on foreground and on a timer);
// local frames arrive as they're sent. Every message is sealed with the pairing's key, and
// each message id is handled once (`MessageDeduper`), whichever way it came.

enum PlaypodSyncSettings {
    static let relayURLKey = "playpod.relay.base-url.v1"
    static let internetKey = "playpod.relay.enabled.v1"
    static let budgetKey = "playpod.relay.budget.v1"
    /// ntfy.sh allows 250 messages a day per visitor (IP address); stay under it.
    static let dailyRelayBudget = 200

    static var relayBaseURLString: String {
        UserDefaults.standard.string(forKey: relayURLKey) ?? RelayClient.defaultBaseURL
    }

    static var relayBaseURL: URL {
        RelayClient.validatedURL(relayBaseURLString) ?? URL(string: RelayClient.defaultBaseURL)!
    }

    /// Pylls: Grown-ups → Pyllot → "Sync over the internet". Pyllot always allows it.
    static var internetEnabled: Bool {
        (UserDefaults.standard.object(forKey: internetKey) as? Bool ?? true) && !debugRelayOff
    }

    /// `-PlaypodRelayOff YES` (Debug only): never call the relay (CI screenshots).
    static var debugRelayOff: Bool {
#if DEBUG
        UserDefaults.standard.bool(forKey: "PlaypodRelayOff")
#else
        false
#endif
    }

    /// `-PlaypodLocalOff YES` (Debug only): don't start MultipeerConnectivity.
    static var debugLocalOff: Bool {
#if DEBUG
        UserDefaults.standard.bool(forKey: "PlaypodLocalOff")
#else
        false
#endif
    }
}

struct SyncPairing: Codable, Identifiable, Equatable {
    /// The other device: Pylls' deviceID (in Pyllot) or Pyllot's parentID (in Pylls).
    var peerID: String
    var peerName: String
    var secret: SyncSecret
    var created: Date
    /// Last relay message id read on the incoming topic (or a unix time to start from).
    var relaySince: String
    var lastHeard: Date?
    var lastHeardVia: SyncVia?

    var id: String { peerID }

    init(peerID: String, peerName: String, secret: SyncSecret) {
        self.peerID = peerID
        self.peerName = peerName
        self.secret = secret
        created = Date()
        relaySince = String(Int(Date().timeIntervalSince1970) - 600)
        lastHeard = nil
        lastHeardVia = nil
    }
}

enum SyncStatus: Equatable {
    case notPaired, wifi, internet, waiting, internetOff

    func text(for role: SyncRole) -> String {
        switch (self, role) {
        case (.wifi, _): return "Connected on Wi-Fi"
        case (.internet, _): return "Connected over internet"
        case (.notPaired, .parent): return "No kid paired yet"
        case (.notPaired, .kid): return "Not paired · waiting for a grown-up’s phone"
        case (.waiting, .parent): return "Waiting for kid’s device"
        case (.waiting, .kid): return "Waiting for a grown-up’s phone"
        case (.internetOff, .parent): return "Waiting for kid’s device"
        case (.internetOff, .kid): return "Internet sync off · Wi-Fi only"
        }
    }

    var symbol: String {
        switch self {
        case .wifi: return "wifi"
        case .internet: return "globe"
        case .notPaired, .waiting: return "hourglass"
        case .internetOff: return "wifi.exclamationmark"
        }
    }
}

// MARK: - Secret storage (Keychain, this device only)

enum SyncKeyStore {
    private static let service = "com.yello4.playpod.sync"

    static func load<T: Decodable>(_ type: T.Type, account: String) -> T? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data {
            return try? JSONDecoder().decode(type, from: data)
        }
        // Fallback for a build whose Keychain access fails (see save).
        if let data = UserDefaults.standard.data(forKey: fallbackKey(account)) {
            return try? JSONDecoder().decode(type, from: data)
        }
        return nil
    }

    static func save<T: Encodable>(_ value: T, account: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        var status = SecItemUpdate(match as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = match
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(add as CFDictionary, nil)
        }
        if status == errSecSuccess {
            UserDefaults.standard.removeObject(forKey: fallbackKey(account))
        } else {
            // Unsigned/sideloaded builds can lack Keychain access; keep sync working.
            UserDefaults.standard.set(data, forKey: fallbackKey(account))
        }
    }

    private static func fallbackKey(_ account: String) -> String { "playpod.sync.fallback." + account }
}

// MARK: - Local link (MultipeerConnectivity)

/// Pylls advertises, Pyllot browses and invites. Sessions require encryption, and every frame
/// is also sealed with the pairing key (or is part of the code-pairing exchange).
/// Call from the main thread; delegate callbacks hop to main.
final class LocalPeerLink: NSObject {
    /// Bonjour: _playpod-sync._tcp / _playpod-sync._udp (listed in NSBonjourServices).
    static let serviceType = "playpod-sync"

    let role: SyncRole
    private let me: MCPeerID
    private let session: MCSession
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var invited: [MCPeerID: Date] = [:]
    private(set) var connectedPeers: [MCPeerID] = []
    /// Kids advertising that Grown-ups → Pyllot is open (parent side).
    private(set) var pairingModePeers: Set<MCPeerID> = []
    private(set) var running = false

    var onConnected: ((MCPeerID) -> Void)?
    var onDisconnected: ((MCPeerID) -> Void)?
    var onFrame: ((LocalFrame, MCPeerID) -> Void)?

    /// Kid side: advertise "pairing open" while Grown-ups → Pyllot is showing.
    var pairingMode = false {
        didSet {
            if oldValue != pairingMode, running, role == .kid { restartAdvertiser() }
        }
    }

    init(role: SyncRole) {
        self.role = role
        me = MCPeerID(displayName: (role == .kid ? "Pylls-" : "Pyllot-") + SyncRandom.hex(3))
        session = MCSession(peer: me, securityIdentity: nil, encryptionPreference: .required)
        super.init()
        session.delegate = self
    }

    func start() {
        guard !running, !PlaypodSyncSettings.debugLocalOff else { return }
        running = true
        if role == .kid {
            restartAdvertiser()
        } else {
            let b = MCNearbyServiceBrowser(peer: me, serviceType: Self.serviceType)
            b.delegate = self
            b.startBrowsingForPeers()
            browser = b
        }
    }

    func stop() {
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        advertiser = nil
        browser = nil
        session.disconnect()
        connectedPeers = []
        pairingModePeers = []
        running = false
    }

    func isConnected(_ peer: MCPeerID) -> Bool { connectedPeers.contains(peer) }

    @discardableResult
    func send(_ frame: LocalFrame, to peer: MCPeerID) -> Bool {
        guard connectedPeers.contains(peer), let data = try? JSONEncoder().encode(frame) else { return false }
        do {
            try session.send(data, toPeers: [peer], with: .reliable)
            return true
        } catch {
            return false
        }
    }

    private func restartAdvertiser() {
        advertiser?.stopAdvertisingPeer()
        let a = MCNearbyServiceAdvertiser(peer: me, discoveryInfo: ["r": "kid", "p": pairingMode ? "1" : "0"],
                                          serviceType: Self.serviceType)
        a.delegate = self
        a.startAdvertisingPeer()
        advertiser = a
    }

    fileprivate func peerChanged(_ peer: MCPeerID, _ state: MCSessionState) {
        switch state {
        case .connected:
            if !connectedPeers.contains(peer) { connectedPeers.append(peer) }
            invited[peer] = nil
            onConnected?(peer)
        case .notConnected:
            connectedPeers.removeAll { $0 == peer }
            invited[peer] = nil
            onDisconnected?(peer)
        default:
            break
        }
    }

    fileprivate func found(_ peer: MCPeerID, info: [String: String]?) {
        guard role == .parent, info?["r"] == "kid", let browser else { return }
        if info?["p"] == "1" { pairingModePeers.insert(peer) } else { pairingModePeers.remove(peer) }
        guard !connectedPeers.contains(peer) else { return }
        if let last = invited[peer], Date().timeIntervalSince(last) < 20 { return }
        invited[peer] = Date()
        browser.invitePeer(peer, to: session, withContext: nil, timeout: 15)
    }

    fileprivate func lost(_ peer: MCPeerID) {
        pairingModePeers.remove(peer)
        invited[peer] = nil
    }

    fileprivate var sessionForInvites: MCSession { session }
}

extension LocalPeerLink: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async { self.peerChanged(peerID, state) }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard data.count < 512 * 1024, let frame = try? JSONDecoder().decode(LocalFrame.self, from: data) else { return }
        DispatchQueue.main.async { self.onFrame?(frame, peerID) }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension LocalPeerLink: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        // Anyone on the Wi-Fi may connect, but they can't read or send anything without a
        // pairing key (or the 6-digit code while pairing is open).
        invitationHandler(true, sessionForInvites)
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {}
}

extension LocalPeerLink: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        DispatchQueue.main.async { self.found(peerID, info: info) }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async { self.lost(peerID) }
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {}
}

// MARK: - Transports

/// One way to get a sealed message to the other device.
@MainActor
protocol SyncTransport: AnyObject {
    var via: SyncVia { get }
    /// True when this transport can deliver to the other device of this pairing right now.
    func canReach(_ secret: SyncSecret) -> Bool
    func deliver(_ sealed: Data, secret: SyncSecret, from role: SyncRole) async throws
}

@MainActor
final class LocalSyncTransport: SyncTransport {
    let link: LocalPeerLink
    /// Which connected peer answered for a pairing (learned from a frame that opened with its key).
    var peerForTag: [String: MCPeerID] = [:]

    init(link: LocalPeerLink) { self.link = link }

    var via: SyncVia { .wifi }

    func canReach(_ secret: SyncSecret) -> Bool {
        guard let peer = peerForTag[secret.localTag] else { return false }
        return link.isConnected(peer)
    }

    func deliver(_ sealed: Data, secret: SyncSecret, from role: SyncRole) async throws {
        guard let peer = peerForTag[secret.localTag], link.send(.sealed(tag: secret.localTag, data: sealed), to: peer) else {
            throw SyncError.badFrame
        }
    }

    func forget(_ peer: MCPeerID) {
        peerForTag = peerForTag.filter { $0.value != peer }
    }
}

@MainActor
final class RelaySyncTransport: SyncTransport {
    var via: SyncVia { .internet }

    var client: RelayClient { RelayClient(baseURL: PlaypodSyncSettings.relayBaseURL) }

    func canReach(_ secret: SyncSecret) -> Bool {
        PlaypodSyncSettings.internetEnabled && remainingToday > 0
    }

    func deliver(_ sealed: Data, secret: SyncSecret, from role: SyncRole) async throws {
        let frames = try RelayFraming.frames(for: sealed)
        guard frames.count <= remainingToday else { throw SyncError.relayHTTP(429) }
        let client = self.client
        for frame in frames {
            try await client.publish(frame, topic: secret.relayTopic(from: role))
            spend(1)
        }
    }

    func poll(topic: String, since: String) async throws -> [RelayMessage] {
        try await client.poll(topic: topic, since: since)
    }

    // Daily message budget (ntfy.sh: 250 messages per visitor per day).
    private var today: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    var remainingToday: Int {
        let parts = (UserDefaults.standard.string(forKey: PlaypodSyncSettings.budgetKey) ?? "").split(separator: "|")
        guard parts.count == 2, String(parts[0]) == today, let used = Int(parts[1]) else { return PlaypodSyncSettings.dailyRelayBudget }
        return max(0, PlaypodSyncSettings.dailyRelayBudget - used)
    }

    private func spend(_ n: Int) {
        let used = PlaypodSyncSettings.dailyRelayBudget - remainingToday + n
        UserDefaults.standard.set("\(today)|\(used)", forKey: PlaypodSyncSettings.budgetKey)
    }
}

// MARK: - Hub

@MainActor
final class SyncHub: ObservableObject {
    let role: SyncRole
    let selfID: String
    private let account: String

    @Published private(set) var pairings: [SyncPairing] = []
    @Published private(set) var localPeerCount = 0
    @Published private(set) var lastRelayOK: Date?
    @Published private(set) var relayError: String?
    @Published private(set) var lastPublishVia: SyncVia?

    let link: LocalPeerLink
    let localTransport: LocalSyncTransport
    let relayTransport: RelaySyncTransport
    var transports: [SyncTransport] { [localTransport, relayTransport] }

    /// Kid side: the secret in the QR code / given out with the 6-digit code, until a parent uses it.
    private(set) var pendingSecret: SyncSecret?
    private var pendingSince = ""

    private var deduper: MessageDeduper
    private var reassemblers: [String: RelayReassembler] = [:]
    private var polling = false
    private var started = false

    /// A new (not yet seen) message with something in it. `pairing` is nil for a message on the
    /// pending secret (a parent saying hello after scanning the QR code or using the code).
    var onEnvelope: ((SyncEnvelope, SyncPairing?, SyncVia) -> Void)?
    /// A local peer opened a frame with a pairing key (its device is on the same Wi-Fi).
    var onLocalPeerReady: ((SyncPairing) -> Void)?

    // Code pairing (kid side).
    /// The 6-digit code while Grown-ups → Pyllot is open; nil otherwise (code pairing closed).
    var pairingCode: String? {
        didSet {
            link.pairingMode = pairingCode != nil
            if oldValue != pairingCode { codeFailures = 0 }
        }
    }
    var makeGrant: (() -> PairingInvite?)?
    var onTooManyCodeFailures: (() -> Void)?
    private var responder: [MCPeerID: (key: SymmetricKey, transcript: Data)] = [:]
    private var codeFailures = 0
    // Code pairing (parent side).
    private var pairingInbox: [(peer: MCPeerID, frame: LocalFrame)] = []

    init(role: SyncRole, selfID: String, account: String) {
        self.role = role
        self.selfID = selfID
        self.account = account
        link = LocalPeerLink(role: role)
        localTransport = LocalSyncTransport(link: link)
        relayTransport = RelaySyncTransport()
        if let raw = UserDefaults.standard.data(forKey: "playpod.sync.dedupe.\(account)"),
           let saved = try? JSONDecoder().decode(MessageDeduper.self, from: raw) {
            deduper = saved
        } else {
            deduper = MessageDeduper(capacity: 500)
        }
        pairings = SyncKeyStore.load([SyncPairing].self, account: account + ".pairings") ?? []
        if role == .kid, let pending = SyncKeyStore.load(SyncSecret.self, account: account + ".pending"), pending.isValid {
            pendingSecret = pending
            pendingSince = String(Int(Date().timeIntervalSince1970) - 600)
        }
        link.onConnected = { [weak self] peer in Task { @MainActor in self?.peerConnected(peer) } }
        link.onDisconnected = { [weak self] peer in Task { @MainActor in self?.peerDisconnected(peer) } }
        link.onFrame = { [weak self] frame, peer in Task { @MainActor in self?.handleFrame(frame, from: peer) } }
    }

    func start() {
        guard !started else { return }
        started = true
        link.start()
    }

    // MARK: Pairings

    func addPairing(_ pairing: SyncPairing) {
        pairings.removeAll { $0.peerID == pairing.peerID }
        pairings.append(pairing)
        savePairings()
    }

    func removePairing(peerID: String) {
        pairings.removeAll { $0.peerID == peerID }
        savePairings()
    }

    func rename(peerID: String, to name: String) {
        guard let i = pairings.firstIndex(where: { $0.peerID == peerID }), pairings[i].peerName != name, !name.isEmpty else { return }
        pairings[i].peerName = name
        savePairings()
    }

    func pairing(_ peerID: String) -> SyncPairing? { pairings.first { $0.peerID == peerID } }

    /// Kid side: a fresh secret for the next QR code / code pairing.
    @discardableResult
    func rotatePendingSecret() -> SyncSecret {
        let s = SyncSecret.generate()
        pendingSecret = s
        pendingSince = String(Int(Date().timeIntervalSince1970) - 60)
        SyncKeyStore.save(s, account: account + ".pending")
        return s
    }

    private func savePairings() {
        SyncKeyStore.save(pairings, account: account + ".pairings")
    }

    // MARK: Status

    func isLocal(_ peerID: String) -> Bool {
        guard let p = pairing(peerID) else { return false }
        return localTransport.canReach(p.secret)
    }

    func status(for peerID: String? = nil) -> SyncStatus {
        let list = peerID.map { id in pairings.filter { $0.peerID == id } } ?? pairings
        guard !list.isEmpty else { return .notPaired }
        if list.contains(where: { localTransport.canReach($0.secret) }) { return .wifi }
        guard PlaypodSyncSettings.internetEnabled else { return .internetOff }
        switch role {
        case .parent:
            // Pylls checks in over the relay at least every 15 minutes while it's open.
            let fresh = list.contains { p in
                p.lastHeardVia == .internet && (p.lastHeard.map { Date().timeIntervalSince($0) < 35 * 60 } ?? false)
            }
            if fresh, let ok = lastRelayOK, Date().timeIntervalSince(ok) < 3 * 60 { return .internet }
            return .waiting
        case .kid:
            if let ok = lastRelayOK, Date().timeIntervalSince(ok) < 3 * 60 { return .internet }
            return .waiting
        }
    }

    var statusText: String { status().text(for: role) }

    // MARK: Sending

    /// Sends to one paired device: on Wi-Fi when it's reachable there, otherwise over the relay
    /// (unless `relay` is false). Returns how it went, or nil when it couldn't be sent now.
    @discardableResult
    func send(_ payload: SyncPayload, to peerID: String, relay: Bool = true) async -> SyncVia? {
        guard let p = pairing(peerID) else { return nil }
        return await send(payload, secret: p.secret, relay: relay)
    }

    @discardableResult
    func send(_ payload: SyncPayload, secret: SyncSecret, relay: Bool = true) async -> SyncVia? {
        let envelope = SyncEnvelope(sender: selfID, role: role, payload: payload)
        guard let sealed = try? SyncCodec.seal(envelope, secret: secret) else { return nil }
        for transport in transports where transport.via == .wifi || relay {
            guard transport.canReach(secret) else { continue }
            do {
                try await transport.deliver(sealed, secret: secret, from: role)
                lastPublishVia = transport.via
                return transport.via
            } catch {
                if transport.via == .internet { relayError = error.localizedDescription }
            }
        }
        return nil
    }

    // MARK: Receiving

    /// Pulls new relay messages for every pairing (and, on Pylls, the pending QR/code secret).
    func pollRelay(includePending: Bool = false) async {
        guard PlaypodSyncSettings.internetEnabled, !polling else { return }
        polling = true
        defer { polling = false }
        var targets: [(secret: SyncSecret, since: String, peerID: String?)] = pairings.map {
            (secret: $0.secret, since: $0.relaySince, peerID: Optional($0.peerID))
        }
        if role == .kid, includePending, let pending = pendingSecret {
            targets.append((pending, pendingSince, nil))
        }
        guard !targets.isEmpty else { return }
        var anyOK = false
        var changed = false
        for target in targets {
            let topic = target.secret.relayTopic(from: role.other)
            do {
                let messages = try await relayTransport.poll(topic: topic, since: target.since)
                anyOK = true
                var newest = target.since
                for m in messages {
                    newest = m.id
                    guard let text = m.message, let blob = reassemblers[topic, default: RelayReassembler()].add(text) else { continue }
                    receive(blob, secret: target.secret, peerID: target.peerID, via: .internet, peer: nil)
                }
                if newest != target.since {
                    if let id = target.peerID, let i = pairings.firstIndex(where: { $0.peerID == id }) {
                        pairings[i].relaySince = newest
                        changed = true
                    } else if target.peerID == nil, pendingSecret == target.secret {
                        pendingSince = newest
                    }
                }
            } catch {
                relayError = error.localizedDescription
            }
        }
        if anyOK {
            lastRelayOK = Date()
            relayError = nil
        }
        if changed { savePairings() }
        saveDeduper()
    }

    private func receive(_ blob: Data, secret: SyncSecret, peerID: String?, via: SyncVia, peer: MCPeerID?) {
        guard let envelope = try? SyncCodec.open(blob, secret: secret, from: role.other) else { return }
        if let peerID, envelope.sender != peerID { return }
        if let peer { localTransport.peerForTag[secret.localTag] = peer }
        var pairing: SyncPairing?
        if let peerID, let i = pairings.firstIndex(where: { $0.peerID == peerID }) {
            pairings[i].lastHeard = Date()
            pairings[i].lastHeardVia = via
            pairing = pairings[i]
            if peer != nil { onLocalPeerReady?(pairings[i]) }
        }
        guard deduper.insert(envelope.id) else { return }
        if peer != nil { saveDeduper() }
        guard !envelope.payload.isEmpty else { return }
        onEnvelope?(envelope, pairing, via)
    }

    private func saveDeduper() {
        if let raw = try? JSONEncoder().encode(deduper) {
            UserDefaults.standard.set(raw, forKey: "playpod.sync.dedupe.\(account)")
        }
    }

    // MARK: Local link events

    private func peerConnected(_ peer: MCPeerID) {
        localPeerCount = link.connectedPeers.count
        // Say hi under each pairing's key; the other side learns which pairing this peer is.
        for p in pairings {
            let envelope = SyncEnvelope(sender: selfID, role: role, payload: SyncPayload())
            if let sealed = try? SyncCodec.seal(envelope, secret: p.secret) {
                link.send(.sealed(tag: p.secret.localTag, data: sealed), to: peer)
            }
        }
    }

    private func peerDisconnected(_ peer: MCPeerID) {
        localPeerCount = link.connectedPeers.count
        localTransport.forget(peer)
        responder[peer] = nil
        pairingInbox.removeAll { $0.peer == peer }
        objectWillChange.send()
    }

    private func handleFrame(_ frame: LocalFrame, from peer: MCPeerID) {
        switch frame {
        case .sealed(let tag, let data):
            let wasLocal = Set(pairings.filter { localTransport.canReach($0.secret) }.map(\.peerID))
            if let p = pairings.first(where: { $0.secret.localTag == tag }) {
                receive(data, secret: p.secret, peerID: p.peerID, via: .wifi, peer: peer)
                if !wasLocal.contains(p.peerID) {
                    objectWillChange.send()
                    // First frame from this pairing on Wi-Fi: answer so it learns us too.
                    let envelope = SyncEnvelope(sender: selfID, role: role, payload: SyncPayload())
                    if let sealed = try? SyncCodec.seal(envelope, secret: p.secret) {
                        link.send(.sealed(tag: tag, data: sealed), to: peer)
                    }
                }
            } else if role == .kid, let pending = pendingSecret, pending.localTag == tag {
                receive(data, secret: pending, peerID: nil, via: .wifi, peer: peer)
                // Answer under the pending key so a parent that just scanned the QR code can
                // reach this device on Wi-Fi (its pairing's peer id is this device's id).
                let envelope = SyncEnvelope(sender: selfID, role: role, payload: SyncPayload())
                if let sealed = try? SyncCodec.seal(envelope, secret: pending) {
                    link.send(.sealed(tag: tag, data: sealed), to: peer)
                }
            }
        default:
            if role == .kid {
                handleKidPairingFrame(frame, from: peer)
            } else {
                pairingInbox.append((peer, frame))
                if pairingInbox.count > 20 { pairingInbox.removeFirst() }
            }
        }
    }

    // MARK: Code pairing, kid side

    private func handleKidPairingFrame(_ frame: LocalFrame, from peer: MCPeerID) {
        guard let code = pairingCode else {
            link.send(.pairRejected, to: peer)
            return
        }
        switch frame {
        case .pairHello(let nonce, let masked):
            guard nonce.count == 16, masked.count == 32 else { return }
            let privateKey = Curve25519.KeyAgreement.PrivateKey()
            let parentPublic = CodePairing.unmask(masked, code: code, role: .parent, nonce: nonce)
            let myMasked = CodePairing.mask(privateKey.publicKey.rawRepresentation, code: code, role: .kid, nonce: nonce)
            let transcript = CodePairing.transcript(nonce: nonce, parentMasked: masked, kidMasked: myMasked)
            guard let key = try? CodePairing.sessionKey(privateKey: privateKey, peerPublicKey: parentPublic, transcript: transcript) else {
                link.send(.pairRejected, to: peer)
                return
            }
            responder[peer] = (key, transcript)
            link.send(.pairReply(masked: myMasked), to: peer)
        case .pairConfirm(let mac):
            guard let state = responder.removeValue(forKey: peer) else { return }
            if CodePairing.verify(mac, key: state.key, role: .parent, transcript: state.transcript),
               let invite = makeGrant?(), invite.secret != nil,
               let sealed = try? CodePairing.sealGrant(invite, key: state.key) {
                link.send(.pairGrant(sealed: sealed), to: peer)
            } else {
                codeFailures += 1
                link.send(.pairRejected, to: peer)
                if codeFailures >= 3 {
                    codeFailures = 0
                    onTooManyCodeFailures?()
                }
            }
        default:
            break
        }
    }

    // MARK: Code pairing, parent side

    /// Finds Pylls with Grown-ups → Pyllot open on this Wi-Fi and runs the code exchange.
    /// Returns the invite with the pairing's topic + key.
    func pairWithCode(_ text: String, timeout: TimeInterval = 25) async throws -> PairingInvite {
        guard role == .parent, let code = CodePairing.normalized(text) else { throw PlaypodLinkError.badCode }
        start()
        let deadline = Date().addingTimeInterval(timeout)
        var tried: Set<MCPeerID> = []
        while Date() < deadline {
            let candidates = link.connectedPeers.filter { link.pairingModePeers.contains($0) && !tried.contains($0) }
            for peer in candidates {
                tried.insert(peer)
                if let invite = try await runCodeExchange(code: code, with: peer) { return invite }
            }
            try await Task.sleep(nanoseconds: 300_000_000)
        }
        throw tried.isEmpty ? PlaypodLinkError.noKidNearby : PlaypodLinkError.pairingFailed
    }

    private func runCodeExchange(code: String, with peer: MCPeerID) async throws -> PairingInvite? {
        pairingInbox.removeAll { $0.peer == peer }
        let nonce = SyncRandom.bytes(16)
        let privateKey = Curve25519.KeyAgreement.PrivateKey()
        let masked = CodePairing.mask(privateKey.publicKey.rawRepresentation, code: code, role: .parent, nonce: nonce)
        guard link.send(.pairHello(nonce: nonce, masked: masked), to: peer) else { return nil }
        let reply = await nextPairingFrame(from: peer, timeout: 8)
        if reply == .pairRejected { throw PlaypodLinkError.badCode }
        guard case .pairReply(let kidMasked)? = reply, kidMasked.count == 32 else { return nil }
        let kidPublic = CodePairing.unmask(kidMasked, code: code, role: .kid, nonce: nonce)
        let transcript = CodePairing.transcript(nonce: nonce, parentMasked: masked, kidMasked: kidMasked)
        guard let key = try? CodePairing.sessionKey(privateKey: privateKey, peerPublicKey: kidPublic, transcript: transcript) else {
            throw PlaypodLinkError.badCode
        }
        guard link.send(.pairConfirm(mac: CodePairing.confirmation(key: key, role: .parent, transcript: transcript)), to: peer) else {
            return nil
        }
        let grant = await nextPairingFrame(from: peer, timeout: 8)
        if grant == .pairRejected { throw PlaypodLinkError.badCode }
        guard case .pairGrant(let sealed)? = grant,
              let invite = try? CodePairing.openGrant(sealed, key: key),
              invite.secret?.isValid == true else { return nil }
        return invite
    }

    private func nextPairingFrame(from peer: MCPeerID, timeout: TimeInterval) async -> LocalFrame? {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if let i = pairingInbox.firstIndex(where: { $0.peer == peer }) {
                return pairingInbox.remove(at: i).frame
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return nil
    }
}
