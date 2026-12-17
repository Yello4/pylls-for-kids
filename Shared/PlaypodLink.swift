import Foundation
import CoreImage
import SwiftUI

// MARK: - Playpod link: how Pylls (kid device) and Pyllot (parent device) talk
//
// This file is compiled into both apps. Pylls publishes a `KidSnapshot` and a pairing
// invite; Pyllot reads snapshots and sends `ParentCommand`s back. Both go through a
// `PlaypodLinkTransport`.
//
// Pairing decision (Playpod hand-off, "Decide pairing"): QR code / 6-digit code.
// It works with any Apple ID (a parent's phone and a kid's iPad usually use different
// ones), and needs no account on our side.
//
// Transports:
// - `LocalLinkTransport` (in use): a JSON mailbox folder in Application Support. On a Mac
//   both unsandboxed apps share ~/Library/Application Support/Playpod/Link, so Pylls and
//   Pyllot on the same Mac really sync. On iPhone/iPad each app only sees its own
//   container, so the mailbox reaches no other device: a stand-in until a server exists.
// - `CloudLinkTransport` (stub): the CloudKit public-database version. Needs a signed
//   build with the iCloud entitlement and container iCloud.com.yello4.playpod; it
//   throws `.notConfigured` until then.

/// Age modes, matching Pylls' `AgeGroup` raw values ("little", "kids", "tweens").
enum PlaypodGroup: String, Codable, CaseIterable, Identifiable, Sendable {
    case little, kids, tweens

    var id: String { rawValue }

    var title: String {
        switch self {
        case .little: return "Little Kids"
        case .kids: return "Kids"
        case .tweens: return "Tweens"
        }
    }

    var ages: String {
        switch self {
        case .little: return "Ages 2–5"
        case .kids: return "Ages 6–9"
        case .tweens: return "Ages 10–12"
        }
    }
}

struct PairingInvite: Codable, Equatable, Sendable {
    var deviceID: String
    var kidName: String
    var code: String
    var created: Date

    /// What the QR code holds, e.g. playpod://pair?d=…&c=123456&n=Jon
    var url: URL {
        var c = URLComponents()
        c.scheme = "playpod"
        c.host = "pair"
        c.queryItems = [URLQueryItem(name: "d", value: deviceID),
                        URLQueryItem(name: "c", value: code),
                        URLQueryItem(name: "n", value: kidName)]
        return c.url ?? URL(string: "playpod://pair")!
    }

    /// Reads a scanned or pasted pairing link. A bare 6-digit code returns nil
    /// (look it up with `PlaypodLinkTransport.findInvite(code:)`).
    static func parse(_ text: String) -> PairingInvite? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed), comps.scheme == "playpod", comps.host == "pair" else { return nil }
        func item(_ name: String) -> String? { comps.queryItems?.first { $0.name == name }?.value }
        guard let device = item("d"), let code = item("c"), !device.isEmpty, !code.isEmpty else { return nil }
        return PairingInvite(deviceID: device, kidName: item("n") ?? "Kid", code: code, created: Date())
    }

    static func newCode() -> String {
        String(format: "%06d", Int.random(in: 0...999_999))
    }
}

struct LinkedTile: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var name: String
    var urlString: String
    /// "app", "website", or "game"
    var kind: String
    var onHome: Bool = true
}

struct LinkedBook: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var title: String
    var isPDF: Bool = false
}

struct LinkedRequest: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var text: String
    var group: String
    var date: Date
}

struct LinkedWish: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var text: String
    var link: String? = nil
}

struct LinkedActivity: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var name: String
    var start: Date
    var seconds: Int? = nil
}

/// Everything Pyllot shows about one kid device, published by Pylls.
struct KidSnapshot: Codable, Equatable, Sendable {
    var deviceID: String
    var kidName: String
    var ageGroup: String
    var dailyLimitMinutes: Int = 0
    var usedMinutesToday: Int = 0
    var extraMinutesToday: Int = 0
    var bedtimeEnabled: Bool = false
    var bedtimeStart: Int = 20 * 60
    var bedtimeEnd: Int = 7 * 60
    var approvedSitesEnabled: Bool = false
    var approvedDomains: [String] = []
    var tiles: [LinkedTile] = []
    var games: [LinkedTile] = []
    var books: [LinkedBook] = []
    var requests: [LinkedRequest] = []
    var wishes: [LinkedWish] = []
    var activity: [LinkedActivity] = []
    var holidayMode: String = "auto"
    var aiConfigured: Bool = false
    var pinSet: Bool = false
    var appVersion: String = ""
    var updated: Date = Date()

    var group: PlaypodGroup { PlaypodGroup(rawValue: ageGroup) ?? .kids }

    /// Minutes left today, or nil when there is no daily limit.
    var minutesLeft: Int? {
        guard dailyLimitMinutes > 0 else { return nil }
        return max(0, dailyLimitMinutes + extraMinutesToday - usedMinutesToday)
    }
}

/// A change Pyllot asks Pylls to make.
enum ParentAction: Codable, Equatable, Sendable {
    case setAgeGroup(String)
    case setDailyLimit(group: String, minutes: Int)
    case setBedtime(group: String, enabled: Bool, start: Int, end: Int)
    case addTime(group: String, minutes: Int)
    case timesUp(group: String)
    case approveRequest(id: UUID, tile: LinkedTile?)
    case denyRequest(id: UUID)
    case addTile(LinkedTile)
    case removeTile(id: UUID)
    case addBook(title: String, urlString: String)
    case removeBook(id: UUID)
    case setApprovedSites(enabled: Bool)
    case addWebsite(String)
    case removeWebsite(String)
    case setHolidayMode(String)
    case setAIKey(String)
    case setParentPIN(String)
    case unlink

    var summary: String {
        switch self {
        case .setAgeGroup(let g): return "Age mode → \(PlaypodGroup(rawValue: g)?.title ?? g)"
        case .setDailyLimit(_, let m): return m == 0 ? "No daily limit" : "Daily limit \(m) min"
        case .setBedtime(_, let on, _, _): return on ? "Bedtime on" : "Bedtime off"
        case .addTime(_, let m): return "+\(m) min today"
        case .timesUp: return "Time’s up sent"
        case .approveRequest: return "Request approved"
        case .denyRequest: return "Request declined"
        case .addTile(let t): return "Added \(t.name)"
        case .removeTile: return "Removed a tile"
        case .addBook(let title, _): return "Added book \(title)"
        case .removeBook: return "Removed a book"
        case .setApprovedSites(let on): return on ? "Approved sites only" : "Any site"
        case .addWebsite(let d): return "Allowed \(d)"
        case .removeWebsite(let d): return "Removed \(d)"
        case .setHolidayMode(let m): return "Holiday theme \(m)"
        case .setAIKey: return "Pyll AI key updated"
        case .setParentPIN: return "Parent PIN changed"
        case .unlink: return "Unlinked"
        }
    }
}

struct ParentCommand: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var deviceID: String
    var parentID: String
    var parentName: String
    var action: ParentAction
    var sent: Date = Date()
}

struct ParentLink: Codable, Identifiable, Equatable, Sendable {
    var parentID: String
    var parentName: String
    var deviceID: String
    var linked: Date = Date()
    var id: String { parentID + "@" + deviceID }
}

// MARK: - Transport

enum PlaypodLinkError: LocalizedError {
    case notConfigured(String)
    case badCode

    var errorDescription: String? {
        switch self {
        case .notConfigured(let why): return why
        case .badCode: return "That code didn’t match a kid device. Check the code in Pylls → Grown-ups → Pyllot."
        }
    }
}

protocol PlaypodLinkTransport {
    var name: String { get }
    /// False when the transport can't reach a different device (iOS local mailbox).
    var reachesOtherDevices: Bool { get }

    func publishInvite(_ invite: PairingInvite) throws
    func findInvite(code: String) throws -> PairingInvite?
    func publish(_ snapshot: KidSnapshot) throws
    func snapshot(for deviceID: String) throws -> KidSnapshot?
    func send(_ command: ParentCommand) throws
    func pendingCommands(for deviceID: String) throws -> [ParentCommand]
    func acknowledge(_ ids: [UUID], for deviceID: String) throws
    func recordLink(_ link: ParentLink) throws
    func links(for deviceID: String) throws -> [ParentLink]
    func removeLink(parentID: String, deviceID: String) throws
}

/// A JSON mailbox folder. See the note at the top of this file for what it reaches.
struct LocalLinkTransport: PlaypodLinkTransport {
    let root: URL

    init(root: URL? = nil) {
        if let root {
            self.root = root
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.root = base.appendingPathComponent("Playpod/Link", isDirectory: true)
        }
    }

    var name: String { "This device (local mailbox)" }

    var reachesOtherDevices: Bool {
#if os(macOS)
        return true  // Pylls and Pyllot on the same Mac share the folder.
#else
        return false
#endif
    }

    private var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private func dir(_ parts: String...) throws -> URL {
        var url = root
        for p in parts { url.appendPathComponent(Self.safe(p), isDirectory: true) }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func safe(_ s: String) -> String {
        String(s.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" })
    }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        try encoder.encode(value).write(to: url, options: .atomic)
    }

    private func read<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    private func files(in url: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
    }

    func publishInvite(_ invite: PairingInvite) throws {
        let folder = try dir("invites")
        // One live invite per device.
        for file in files(in: folder) where read(PairingInvite.self, at: file)?.deviceID == invite.deviceID {
            try? FileManager.default.removeItem(at: file)
        }
        try write(invite, to: folder.appendingPathComponent(Self.safe(invite.code) + ".json"))
    }

    func findInvite(code: String) throws -> PairingInvite? {
        let digits = code.filter(\.isNumber)
        guard digits.count == 6 else { throw PlaypodLinkError.badCode }
        return read(PairingInvite.self, at: try dir("invites").appendingPathComponent(digits + ".json"))
    }

    func publish(_ snapshot: KidSnapshot) throws {
        try write(snapshot, to: try dir("snapshots").appendingPathComponent(Self.safe(snapshot.deviceID) + ".json"))
    }

    func snapshot(for deviceID: String) throws -> KidSnapshot? {
        read(KidSnapshot.self, at: try dir("snapshots").appendingPathComponent(Self.safe(deviceID) + ".json"))
    }

    func send(_ command: ParentCommand) throws {
        try write(command, to: try dir("commands", command.deviceID).appendingPathComponent(command.id.uuidString + ".json"))
    }

    func pendingCommands(for deviceID: String) throws -> [ParentCommand] {
        files(in: try dir("commands", deviceID))
            .compactMap { read(ParentCommand.self, at: $0) }
            .sorted { $0.sent < $1.sent }
    }

    func acknowledge(_ ids: [UUID], for deviceID: String) throws {
        let folder = try dir("commands", deviceID)
        for id in ids {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(id.uuidString + ".json"))
        }
    }

    func recordLink(_ link: ParentLink) throws {
        try write(link, to: try dir("links", link.deviceID).appendingPathComponent(Self.safe(link.parentID) + ".json"))
    }

    func links(for deviceID: String) throws -> [ParentLink] {
        files(in: try dir("links", deviceID)).compactMap { read(ParentLink.self, at: $0) }.sorted { $0.linked < $1.linked }
    }

    func removeLink(parentID: String, deviceID: String) throws {
        try? FileManager.default.removeItem(at: try dir("links", deviceID).appendingPathComponent(Self.safe(parentID) + ".json"))
    }
}

/// CloudKit version of the link. Not wired up: unsigned CI builds can't carry the iCloud
/// entitlement. Every call throws `.notConfigured` so nothing pretends to sync.
struct CloudLinkTransport: PlaypodLinkTransport {
    static let containerID = "iCloud.com.yello4.playpod"
    var name: String { "iCloud (not set up)" }
    var reachesOtherDevices: Bool { false }

    private func fail() -> PlaypodLinkError {
        .notConfigured("iCloud sync needs a signed build with the \(Self.containerID) container. Not set up yet.")
    }

    func publishInvite(_ invite: PairingInvite) throws { throw fail() }
    func findInvite(code: String) throws -> PairingInvite? { throw fail() }
    func publish(_ snapshot: KidSnapshot) throws { throw fail() }
    func snapshot(for deviceID: String) throws -> KidSnapshot? { throw fail() }
    func send(_ command: ParentCommand) throws { throw fail() }
    func pendingCommands(for deviceID: String) throws -> [ParentCommand] { throw fail() }
    func acknowledge(_ ids: [UUID], for deviceID: String) throws { throw fail() }
    func recordLink(_ link: ParentLink) throws { throw fail() }
    func links(for deviceID: String) throws -> [ParentLink] { throw fail() }
    func removeLink(parentID: String, deviceID: String) throws { throw fail() }
}

enum PlaypodLink {
    /// The transport both apps use today.
    static var transport: PlaypodLinkTransport = LocalLinkTransport()
}

// MARK: - QR code

enum PlaypodQR {
    static func cgImage(for text: String) -> CGImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}

struct PlaypodQRView: View {
    let text: String

    var body: some View {
        if let cg = PlaypodQR.cgImage(for: text) {
            Image(decorative: cg, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "qrcode").resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }
}

/// Minutes after midnight <-> Date, for DatePicker bindings.
enum PlaypodClock {
    static func date(fromMinutes minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    static func minutes(from date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static func label(_ minutes: Int) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f.string(from: date(fromMinutes: minutes))
    }
}
