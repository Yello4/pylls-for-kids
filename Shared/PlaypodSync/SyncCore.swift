import Foundation
import CryptoKit

// MARK: - Playpod sync core (shared by Pylls, Pyllot, and the unit tests)
//
// Pure Foundation + CryptoKit: no UI, no networking state. What lives here:
// - `SyncSecret`: the relay topic + end-to-end key a pairing shares.
// - `SyncCrypto` / `SyncCodec`: zlib + AES-GCM sealing of `SyncEnvelope`s.
// - `MessageDeduper`: drops a message id seen before (local + relay can both deliver it).
// - `RelayFraming` / `RelayReassembler`: split a sealed blob into ntfy-sized text frames.
// - `RelayClient`: HTTPS publish + poll against an ntfy server (ntfy.sh by default).
// - `CodePairing`: the math for pairing with the 6-digit code over the local link.

enum SyncRole: String, Codable, Sendable {
    case kid, parent

    var other: SyncRole { self == .kid ? .parent : .kid }
}

enum SyncVia: String, Codable, Sendable {
    case wifi, internet
}

enum SyncError: LocalizedError, Equatable {
    case crypto
    case badFrame
    case wrongSender
    case relayHTTP(Int)
    case relayBadURL
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .crypto: return "A sync message couldn’t be unlocked."
        case .badFrame: return "A sync message was damaged."
        case .wrongSender: return "A sync message came from an unexpected device."
        case .relayHTTP(let code): return "The internet relay answered \(code)."
        case .relayBadURL: return "The internet relay address isn’t valid."
        case .tooLarge: return "A sync message was too large to send."
        }
    }
}

enum Base64URL {
    static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ text: String) -> Data? {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        return Data(base64Encoded: s)
    }
}

enum SyncRandom {
    static func bytes(_ count: Int) -> Data {
        var g = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &g) })
    }

    static func hex(_ count: Int) -> String {
        bytes(count).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Secret

/// What a kid device and one parent device share after pairing.
struct SyncSecret: Codable, Equatable, Sendable {
    /// 192 random bits, base64url (32 characters). Relay topics are "<topic>-k" (kid → parent)
    /// and "<topic>-p" (parent → kid). Anyone who knows the topic can read the ciphertext and
    /// post to it, so it is unguessable, and every message is also sealed with `key`.
    var topic: String
    /// 256-bit AES-GCM key, base64url.
    var key: String

    static func generate() -> SyncSecret {
        let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        return SyncSecret(topic: Base64URL.encode(SyncRandom.bytes(24)), key: Base64URL.encode(key))
    }

    var symmetricKey: SymmetricKey? {
        guard let raw = Base64URL.decode(key), raw.count == 32 else { return nil }
        return SymmetricKey(data: raw)
    }

    var isValid: Bool {
        symmetricKey != nil && topic.count >= 22 && topic.count <= 60
            && topic.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_").contains($0) }
    }

    /// The ntfy topic a side publishes to.
    func relayTopic(from role: SyncRole) -> String { topic + (role == .kid ? "-k" : "-p") }

    /// Tells a local peer which pairing a frame belongs to. Derived one-way from the topic,
    /// so it doesn't reveal the topic or the key.
    var localTag: String {
        let digest = SHA256.hash(data: Data(("playpod-local-tag-v1|" + topic).utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Sealing

enum SyncCrypto {
    static let version: UInt8 = 1

    /// zlib-compresses, then seals with AES-GCM. `context` (the relay topic of the sending
    /// side) is authenticated as associated data, so a message can't be replayed in the other
    /// direction or under another pairing.
    static func seal(_ plaintext: Data, key: SymmetricKey, context: String) throws -> Data {
        let compressed = try (plaintext as NSData).compressed(using: .zlib) as Data
        let box = try AES.GCM.seal(compressed, using: key, authenticating: Data(context.utf8))
        guard let combined = box.combined else { throw SyncError.crypto }
        var out = Data([version])
        out.append(combined)
        return out
    }

    static func open(_ sealed: Data, key: SymmetricKey, context: String) throws -> Data {
        guard sealed.count > 1 + 12 + 16, sealed.first == version else { throw SyncError.crypto }
        do {
            let box = try AES.GCM.SealedBox(combined: Data(sealed.dropFirst()))
            let compressed = try AES.GCM.open(box, using: key, authenticating: Data(context.utf8))
            return try (compressed as NSData).decompressed(using: .zlib) as Data
        } catch {
            throw SyncError.crypto
        }
    }
}

// MARK: - Messages

/// One sync message. Every existing kind of change rides in `payload`.
struct SyncPayload: Codable, Equatable, Sendable {
    /// Kid → parent: screen time, requests, apps/games/books/websites, wish list, settings, activity.
    var snapshot: KidSnapshot? = nil
    /// Parent → kid: changes to make (screen time, approvals, tiles, books, sites, Pylls settings).
    var commands: [ParentCommand]? = nil
    /// Kid → parent: ids of commands Pylls has applied (the parent stops resending them).
    var acks: [UUID]? = nil
    /// Parent → kid: "I paired with you" (name shown in Pylls).
    var hello: ParentLink? = nil
    /// Either side: forget this pairing.
    var unlink: Bool? = nil

    var isEmpty: Bool { snapshot == nil && (commands ?? []).isEmpty && (acks ?? []).isEmpty && hello == nil && unlink == nil }
}

struct SyncEnvelope: Codable, Equatable, Identifiable, Sendable {
    var id: UUID = UUID()
    /// Pylls' deviceID or Pyllot's parentID.
    var sender: String
    var role: SyncRole
    var sent: Date = Date()
    var payload: SyncPayload
}

enum SyncCodec {
    static func seal(_ envelope: SyncEnvelope, secret: SyncSecret) throws -> Data {
        guard let key = secret.symmetricKey else { throw SyncError.crypto }
        let json = try JSONEncoder().encode(envelope)
        return try SyncCrypto.seal(json, key: key, context: secret.relayTopic(from: envelope.role))
    }

    /// Opens a message the `from` side sent.
    static func open(_ sealed: Data, secret: SyncSecret, from role: SyncRole) throws -> SyncEnvelope {
        guard let key = secret.symmetricKey else { throw SyncError.crypto }
        let json = try SyncCrypto.open(sealed, key: key, context: secret.relayTopic(from: role))
        let envelope = try JSONDecoder().decode(SyncEnvelope.self, from: json)
        guard envelope.role == role else { throw SyncError.wrongSender }
        return envelope
    }
}

/// Remembers the last `capacity` message ids so a message delivered twice (local and relay,
/// or a relay replay) is handled once.
struct MessageDeduper: Codable, Equatable {
    private(set) var order: [UUID] = []
    private var seen: Set<UUID> = []
    var capacity: Int

    init(capacity: Int = 500) {
        self.capacity = max(1, capacity)
    }

    var count: Int { order.count }

    func contains(_ id: UUID) -> Bool { seen.contains(id) }

    /// True the first time `id` is seen.
    @discardableResult
    mutating func insert(_ id: UUID) -> Bool {
        guard !seen.contains(id) else { return false }
        seen.insert(id)
        order.append(id)
        while order.count > capacity {
            seen.remove(order.removeFirst())
        }
        return true
    }
}

// MARK: - Relay framing

/// ntfy keeps a message body up to 4,096 bytes (longer bodies become attachments), so a sealed
/// blob is sent as one or more text frames: "pp1.<set>.<index>.<count>.<base64url>".
enum RelayFraming {
    static let prefix = "pp1"
    /// 2,800 raw bytes → at most 3,734 base64 characters plus a ~30-character header.
    static let maxChunk = 2800
    static let maxFrames = 24

    static func frames(for sealed: Data, maxChunk: Int = maxChunk) throws -> [String] {
        let chunk = max(1, maxChunk)
        let count = max(1, (sealed.count + chunk - 1) / chunk)
        guard count <= maxFrames else { throw SyncError.tooLarge }
        let set = SyncRandom.hex(6)
        return (0..<count).map { i in
            let start = sealed.startIndex + i * chunk
            let end = min(sealed.endIndex, start + chunk)
            let part = Base64URL.encode(Data(sealed[start..<end]))
            return "\(prefix).\(set).\(i).\(count).\(part)"
        }
    }

    struct Frame: Equatable {
        var set: String
        var index: Int
        var count: Int
        var data: Data
    }

    static func parse(_ text: String) -> Frame? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 5, parts[0] == prefix,
              let index = Int(parts[2]), let count = Int(parts[3]),
              count >= 1, count <= maxFrames, index >= 0, index < count,
              !parts[1].isEmpty, parts[1].count <= 32,
              let data = Base64URL.decode(String(parts[4])) else { return nil }
        return Frame(set: String(parts[1]), index: index, count: count, data: data)
    }
}

/// Collects frames until a set is complete.
struct RelayReassembler {
    private var parts: [String: [Int: Data]] = [:]
    private var counts: [String: Int] = [:]
    private var order: [String] = []

    init() {}

    /// Returns the whole sealed blob once every frame of its set has arrived.
    mutating func add(_ text: String) -> Data? {
        guard let frame = RelayFraming.parse(text) else { return nil }
        if frame.count == 1 { return frame.data }
        if let known = counts[frame.set], known != frame.count { return nil }
        if counts[frame.set] == nil {
            counts[frame.set] = frame.count
            order.append(frame.set)
            if order.count > 20 {
                let old = order.removeFirst()
                parts[old] = nil
                counts[old] = nil
            }
        }
        parts[frame.set, default: [:]][frame.index] = frame.data
        guard let got = parts[frame.set], got.count == frame.count else { return nil }
        var whole = Data()
        for i in 0..<frame.count {
            guard let piece = got[i] else { return nil }
            whole.append(piece)
        }
        parts[frame.set] = nil
        counts[frame.set] = nil
        order.removeAll { $0 == frame.set }
        return whole
    }
}

// MARK: - Relay client (ntfy)

struct RelayMessage: Decodable, Equatable {
    var id: String
    var time: Int
    var event: String
    var topic: String?
    var message: String?
}

/// Publishes and polls text messages on an ntfy server. No account: the topic is the address.
final class RelayClient: @unchecked Sendable {
    static let defaultBaseURL = "https://ntfy.sh"

    let baseURL: URL
    let session: URLSession

    init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    /// Validates a relay address typed in Settings (https only, except localhost for testing).
    static func validatedURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), let host = url.host, !host.isEmpty else { return nil }
        if scheme == "https" { return url }
        if scheme == "http", host == "localhost" || host == "127.0.0.1" { return url }
        return nil
    }

    func publish(_ body: String, topic: String) async throws {
        var request = URLRequest(url: baseURL.appendingPathComponent(topic))
        request.httpMethod = "POST"
        request.httpBody = Data(body.utf8)
        request.timeoutInterval = 20
        request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        // Not forwarded to Firebase (ntfy.sh's Android push); nothing here is a notification.
        request.setValue("no", forHTTPHeaderField: "Firebase")
        let (_, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw SyncError.relayHTTP(code) }
    }

    /// Messages on `topic` after `since` (an ntfy message id, a unix time, or "all").
    func poll(topic: String, since: String) async throws -> [RelayMessage] {
        guard var comps = URLComponents(url: baseURL.appendingPathComponent(topic).appendingPathComponent("json"),
                                        resolvingAgainstBaseURL: false) else { throw SyncError.relayBadURL }
        comps.queryItems = [URLQueryItem(name: "poll", value: "1"), URLQueryItem(name: "since", value: since)]
        guard let url = comps.url else { throw SyncError.relayBadURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw SyncError.relayHTTP(code) }
        return Self.parseStream(data)
    }

    /// ntfy's JSON stream: one JSON object per line; only "message" events carry data.
    static func parseStream(_ data: Data) -> [RelayMessage] {
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let m = try? decoder.decode(RelayMessage.self, from: Data(line.utf8)), m.event == "message" else { return nil }
            return m
        }
    }
}

// MARK: - Pairing with the 6-digit code

/// Pairing with the code runs over the local (same Wi-Fi) link only, as a small
/// password-authenticated key exchange in the style of EKE:
///
/// 1. Pyllot sends a fresh nonce and its ephemeral X25519 public key masked with a pad
///    derived from the code (HKDF-SHA256). Pylls answers with its own masked public key.
///    The top bit of each key is randomized before masking, so every guess at the code
///    unmasks to an equally plausible key: a recorded exchange can't be tested against
///    the 1,000,000 possible codes offline.
/// 2. Both derive a session key from the X25519 shared secret and the transcript.
///    Pyllot proves it with an HMAC; Pylls checks it and only then sends the pairing's
///    topic + key, sealed with AES-GCM under the session key.
/// 3. Someone guessing gets one try per exchange; Pylls makes a new code after 3 wrong
///    tries and only answers while Grown-ups → Pyllot is open.
enum CodePairing {
    static func normalized(_ code: String) -> String? {
        let digits = code.filter(\.isNumber)
        return digits.count == 6 ? digits : nil
    }

    static func pad(code: String, role: SyncRole, nonce: Data) -> Data {
        let ikm = SymmetricKey(data: Data(("playpod-code|" + code).utf8))
        var info = Data(("playpod-pair-pad-v1|" + role.rawValue + "|").utf8)
        info.append(nonce)
        let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: Data("playpod-pair-v1".utf8), info: info, outputByteCount: 32)
        return key.withUnsafeBytes { Data($0) }
    }

    static func mask(_ publicKey: Data, code: String, role: SyncRole, nonce: Data) -> Data {
        var bytes = [UInt8](publicKey)
        guard bytes.count == 32 else { return publicKey }
        if Bool.random() { bytes[31] |= 0x80 } else { bytes[31] &= 0x7f }
        let p = [UInt8](pad(code: code, role: role, nonce: nonce))
        return Data(zip(bytes, p).map { $0 ^ $1 })
    }

    static func unmask(_ masked: Data, code: String, role: SyncRole, nonce: Data) -> Data {
        let p = [UInt8](pad(code: code, role: role, nonce: nonce))
        var bytes = zip([UInt8](masked), p).map { $0 ^ $1 }
        if bytes.count == 32 { bytes[31] &= 0x7f }
        return Data(bytes)
    }

    static func transcript(nonce: Data, parentMasked: Data, kidMasked: Data) -> Data {
        var t = Data("playpod-pair-transcript-v1".utf8)
        t.append(nonce)
        t.append(parentMasked)
        t.append(kidMasked)
        return t
    }

    static func sessionKey(privateKey: Curve25519.KeyAgreement.PrivateKey, peerPublicKey: Data, transcript: Data) throws -> SymmetricKey {
        let peer = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peerPublicKey)
        let shared = try privateKey.sharedSecretFromKeyAgreement(with: peer)
        return shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: transcript,
                                              sharedInfo: Data("playpod-pair-session-v1".utf8), outputByteCount: 32)
    }

    static func confirmation(key: SymmetricKey, role: SyncRole, transcript: Data) -> Data {
        var message = Data(("confirm|" + role.rawValue + "|").utf8)
        message.append(transcript)
        return Data(HMAC<SHA256>.authenticationCode(for: message, using: key))
    }

    static func verify(_ mac: Data, key: SymmetricKey, role: SyncRole, transcript: Data) -> Bool {
        var message = Data(("confirm|" + role.rawValue + "|").utf8)
        message.append(transcript)
        return HMAC<SHA256>.isValidAuthenticationCode(mac, authenticating: message, using: key)
    }

    static func sealGrant(_ invite: PairingInvite, key: SymmetricKey) throws -> Data {
        let json = try JSONEncoder().encode(invite)
        guard let combined = try AES.GCM.seal(json, using: key, authenticating: Data("playpod-pair-grant-v1".utf8)).combined else {
            throw SyncError.crypto
        }
        return combined
    }

    static func openGrant(_ sealed: Data, key: SymmetricKey) throws -> PairingInvite {
        do {
            let box = try AES.GCM.SealedBox(combined: sealed)
            let json = try AES.GCM.open(box, using: key, authenticating: Data("playpod-pair-grant-v1".utf8))
            return try JSONDecoder().decode(PairingInvite.self, from: json)
        } catch {
            throw SyncError.crypto
        }
    }
}

/// Frames sent over the local (Multipeer) link.
enum LocalFrame: Codable, Equatable {
    /// Pyllot → Pylls, code pairing step 1.
    case pairHello(nonce: Data, masked: Data)
    /// Pylls → Pyllot, code pairing step 1 answer.
    case pairReply(masked: Data)
    /// Pyllot → Pylls, proof it knows the code.
    case pairConfirm(mac: Data)
    /// Pylls → Pyllot, the pairing invite (topic + key) sealed under the session key.
    case pairGrant(sealed: Data)
    /// Pylls → Pyllot, wrong code (or not in pairing mode).
    case pairRejected
    /// A sealed `SyncEnvelope` for the pairing whose `SyncSecret.localTag` is `tag`.
    case sealed(tag: String, data: Data)
}
