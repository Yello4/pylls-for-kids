import Foundation
import CoreImage
import SwiftUI

// MARK: - Playpod link: how Pylls (kid device) and Pyllot (parent device) talk
//
// This file is compiled into both apps and holds the shared models. Pylls publishes a
// `KidSnapshot`; Pyllot sends `ParentCommand`s back. How they travel is in
// Shared/PlaypodSync: `SyncHub` sends each message over the local network
// (MultipeerConnectivity, same Wi-Fi) when the other device is reachable there, and
// otherwise over an internet relay (ntfy, no account). Every message is sealed end to end
// with the pairing's AES-GCM key, so the relay only sees ciphertext.
//
// Pairing decision (Playpod hand-off, "Decide pairing"): QR code / 6-digit code. It works
// with any Apple ID and needs no account on our side. The QR code carries the relay topic and
// key directly; the 6-digit code exchanges them over the local link (see `CodePairing`).
//
// The earlier same-Mac mailbox folder and the CloudKit stub were removed: the local link and
// the relay cover the same Mac too, and CloudKit needs signed builds that aren't available.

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
    /// The pairing's relay topic + end-to-end key. In the QR code; sent over the local link
    /// for the 6-digit code. Nil only in links from Pylls builds before sync 2.
    var secret: SyncSecret? = nil

    /// What the QR code holds, e.g. playpod://pair?d=…&c=123456&n=Jon&t=…&k=…
    var url: URL {
        var c = URLComponents()
        c.scheme = "playpod"
        c.host = "pair"
        var items = [URLQueryItem(name: "d", value: deviceID),
                     URLQueryItem(name: "c", value: code),
                     URLQueryItem(name: "n", value: kidName)]
        if let secret {
            items.append(URLQueryItem(name: "t", value: secret.topic))
            items.append(URLQueryItem(name: "k", value: secret.key))
        }
        c.queryItems = items
        return c.url ?? URL(string: "playpod://pair")!
    }

    /// Reads a scanned or pasted pairing link. A bare 6-digit code returns nil
    /// (Pyllot pairs those over the local link).
    static func parse(_ text: String) -> PairingInvite? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed), comps.scheme == "playpod", comps.host == "pair" else { return nil }
        func item(_ name: String) -> String? { comps.queryItems?.first { $0.name == name }?.value }
        guard let device = item("d"), let code = item("c"), !device.isEmpty, !code.isEmpty else { return nil }
        var invite = PairingInvite(deviceID: device, kidName: item("n") ?? "Kid", code: code, created: Date())
        if let t = item("t"), let k = item("k") {
            let secret = SyncSecret(topic: t, key: k)
            if secret.isValid { invite.secret = secret }
        }
        return invite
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
    /// Weekly report, chores, schedule, customization (Pylls 1.4+). Optional so older saved
    /// snapshots still decode.
    var extras: KidExtras? = nil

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
    case setSchedule([DowntimeSlot])
    case addChore(LinkedChore)
    case removeChore(id: UUID)
    case approveChore(id: UUID)
    case declineChore(id: UUID)
    /// Full-screen friendly alert on Pylls: kind "timesup" or "dinner" (or "custom").
    case ping(kind: String, message: String)
    /// Pause Pylls now for `minutes` (0 = until resumed).
    case pauseNow(minutes: Int)
    case resume
    case customize(KidCustomization)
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
        case .setSchedule: return "Downtime schedule updated"
        case .addChore(let c): return "Chore added: \(c.title)"
        case .removeChore: return "Chore removed"
        case .approveChore: return "Chore approved"
        case .declineChore: return "Chore declined"
        case .ping(let kind, _): return kind == "dinner" ? "Dinner ping sent" : "Ping sent"
        case .pauseNow: return "Paused"
        case .resume: return "Resumed"
        case .customize: return "Pylls customized"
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

// MARK: - Errors

enum PlaypodLinkError: LocalizedError {
    case badCode
    case oldPylls
    case noKidNearby
    case pairingFailed

    var errorDescription: String? {
        switch self {
        case .badCode: return "That code didn’t match. Check the code in Pylls → Grown-ups → Pyllot."
        case .oldPylls: return "That QR code is from an older Pylls. Update Pylls on the kid’s device, then scan again."
        case .noKidNearby: return "Couldn’t find Pylls on this Wi-Fi. Keep Grown-ups → Pyllot open on the kid’s device, make sure both are on the same Wi-Fi, or scan the QR code instead."
        case .pairingFailed: return "Pairing didn’t finish. Try again, or scan the QR code."
        }
    }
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
