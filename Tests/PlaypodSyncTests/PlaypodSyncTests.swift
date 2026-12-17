import XCTest
import CryptoKit

// Unit tests for the shared sync core (Shared/PlaypodSync/SyncCore.swift).
// Nothing here touches the network: the relay tests run RelayClient against
// MockRelayProtocol, an in-memory stand-in for an ntfy server.

private let fixedDate = Date(timeIntervalSince1970: 1_766_000_000)

private func sampleSnapshot(activityCount: Int = 3) -> KidSnapshot {
    var snap = KidSnapshot(deviceID: "kid-device-1", kidName: "Maya", ageGroup: "kids")
    snap.dailyLimitMinutes = 90
    snap.usedMinutesToday = 42
    snap.requests = [LinkedRequest(text: "10 more minutes please", group: "kids", date: fixedDate)]
    snap.wishes = [LinkedWish(text: "Art set with markers")]
    snap.tiles = [LinkedTile(name: "PBS KIDS Video", urlString: "pbskidsvideo://", kind: "app")]
    snap.activity = (0..<activityCount).map { i in
        // Random names keep zlib from shrinking a big snapshot into one frame.
        LinkedActivity(name: "Activity \(i) " + SyncRandom.hex(24), start: fixedDate.addingTimeInterval(Double(-60 * i)), seconds: i * 7)
    }
    snap.updated = fixedDate
    return snap
}

private func envelope(_ payload: SyncPayload, sender: String = "kid-device-1", role: SyncRole = .kid) -> SyncEnvelope {
    SyncEnvelope(id: UUID(), sender: sender, role: role, sent: fixedDate, payload: payload)
}

final class SyncCryptoTests: XCTestCase {
    func testSecretIsRandomAndValid() {
        let a = SyncSecret.generate()
        let b = SyncSecret.generate()
        XCTAssertTrue(a.isValid)
        XCTAssertNotEqual(a.topic, b.topic)
        XCTAssertNotEqual(a.key, b.key)
        XCTAssertEqual(Base64URL.decode(a.topic)?.count, 24, "topic carries 192 random bits")
        XCTAssertEqual(Base64URL.decode(a.key)?.count, 32, "key is 256 bits")
        XCTAssertNotEqual(a.relayTopic(from: .kid), a.relayTopic(from: .parent))
    }

    func testEnvelopeRoundTrip() throws {
        let secret = SyncSecret.generate()
        let env = envelope(SyncPayload(snapshot: sampleSnapshot(), acks: [UUID(), UUID()]))
        let sealed = try SyncCodec.seal(env, secret: secret)
        XCTAssertNil(sealed.range(of: Data("Maya".utf8)), "ciphertext must not contain the kid's name")
        XCTAssertNil(sealed.range(of: Data("10 more minutes".utf8)))
        let opened = try SyncCodec.open(sealed, secret: secret, from: .kid)
        XCTAssertEqual(opened, env)
    }

    func testCommandRoundTrip() throws {
        let secret = SyncSecret.generate()
        let command = ParentCommand(deviceID: "kid-device-1", parentID: "parent-1", parentName: "Mom",
                                    action: .setDailyLimit(group: "kids", minutes: 60), sent: fixedDate)
        let env = envelope(SyncPayload(commands: [command]), sender: "parent-1", role: .parent)
        let opened = try SyncCodec.open(try SyncCodec.seal(env, secret: secret), secret: secret, from: .parent)
        XCTAssertEqual(opened.payload.commands, [command])
    }

    func testWrongKeyFails() throws {
        let sealed = try SyncCodec.seal(envelope(SyncPayload(snapshot: sampleSnapshot())), secret: SyncSecret.generate())
        XCTAssertThrowsError(try SyncCodec.open(sealed, secret: SyncSecret.generate(), from: .kid))
    }

    func testTamperedCiphertextFails() throws {
        let secret = SyncSecret.generate()
        var sealed = try SyncCodec.seal(envelope(SyncPayload(snapshot: sampleSnapshot())), secret: secret)
        sealed[sealed.count / 2] ^= 0x01
        XCTAssertThrowsError(try SyncCodec.open(sealed, secret: secret, from: .kid))
    }

    func testMessageIsBoundToItsDirection() throws {
        // A kid → parent message can't be replayed to the kid as if the parent sent it.
        let secret = SyncSecret.generate()
        let sealed = try SyncCodec.seal(envelope(SyncPayload(snapshot: sampleSnapshot())), secret: secret)
        XCTAssertThrowsError(try SyncCodec.open(sealed, secret: secret, from: .parent))
    }

    func testQRInviteCarriesTopicAndKey() {
        let secret = SyncSecret.generate()
        let invite = PairingInvite(deviceID: "kid-device-1", kidName: "Maya", code: "123456", created: fixedDate, secret: secret)
        let parsed = PairingInvite.parse(invite.url.absoluteString)
        XCTAssertEqual(parsed?.deviceID, "kid-device-1")
        XCTAssertEqual(parsed?.code, "123456")
        XCTAssertEqual(parsed?.secret, secret)
        // Older links without a secret still parse, without one.
        XCTAssertNil(PairingInvite.parse("playpod://pair?d=abc&c=123456&n=Leo")?.secret)
        XCTAssertNotNil(PairingInvite.parse("playpod://pair?d=abc&c=123456&n=Leo"))
    }
}

final class DedupeTests: XCTestCase {
    func testSecondDeliveryIsDropped() {
        var d = MessageDeduper(capacity: 10)
        let id = UUID()
        XCTAssertTrue(d.insert(id))
        XCTAssertFalse(d.insert(id))
        XCTAssertTrue(d.contains(id))
    }

    func testOldIdsAgeOut() {
        var d = MessageDeduper(capacity: 3)
        let ids = (0..<5).map { _ in UUID() }
        ids.forEach { d.insert($0) }
        XCTAssertEqual(d.count, 3)
        XCTAssertFalse(d.contains(ids[0]))
        XCTAssertTrue(d.contains(ids[4]))
    }

    func testSurvivesPersistence() throws {
        var d = MessageDeduper(capacity: 50)
        let id = UUID()
        d.insert(id)
        var restored = try JSONDecoder().decode(MessageDeduper.self, from: JSONEncoder().encode(d))
        XCTAssertFalse(restored.insert(id))
    }
}

final class FramingTests: XCTestCase {
    func testLargeBlobSplitsAndReassemblesOutOfOrder() throws {
        let blob = SyncRandom.bytes(9_000)
        let frames = try RelayFraming.frames(for: blob)
        XCTAssertEqual(frames.count, 4)
        for f in frames { XCTAssertLessThanOrEqual(f.utf8.count, 4_096, "ntfy keeps messages up to 4,096 bytes") }
        var r = RelayReassembler()
        XCTAssertNil(r.add(frames[2]))
        XCTAssertNil(r.add(frames[0]))
        XCTAssertNil(r.add(frames[0]), "a repeated frame doesn't complete a set")
        XCTAssertNil(r.add(frames[3]))
        XCTAssertEqual(r.add(frames[1]), blob)
    }

    func testSmallBlobIsOneFrame() throws {
        let blob = SyncRandom.bytes(100)
        let frames = try RelayFraming.frames(for: blob)
        XCTAssertEqual(frames.count, 1)
        var r = RelayReassembler()
        XCTAssertEqual(r.add(frames[0]), blob)
    }

    func testJunkIsIgnored() {
        var r = RelayReassembler()
        XCTAssertNil(r.add("hello"))
        XCTAssertNil(r.add("pp1.x.5.2.AAAA"))
    }
}

final class CodePairingTests: XCTestCase {
    private func exchange(parentCode: String, kidCode: String) throws -> (parentKey: SymmetricKey, kidKey: SymmetricKey, transcript: Data, mac: Data) {
        let nonce = SyncRandom.bytes(16)
        let parent = Curve25519.KeyAgreement.PrivateKey()
        let kid = Curve25519.KeyAgreement.PrivateKey()
        let parentMasked = CodePairing.mask(parent.publicKey.rawRepresentation, code: parentCode, role: .parent, nonce: nonce)
        let kidMasked = CodePairing.mask(kid.publicKey.rawRepresentation, code: kidCode, role: .kid, nonce: nonce)
        let transcript = CodePairing.transcript(nonce: nonce, parentMasked: parentMasked, kidMasked: kidMasked)
        let kidKey = try CodePairing.sessionKey(privateKey: kid,
                                                peerPublicKey: CodePairing.unmask(parentMasked, code: kidCode, role: .parent, nonce: nonce),
                                                transcript: transcript)
        let parentKey = try CodePairing.sessionKey(privateKey: parent,
                                                   peerPublicKey: CodePairing.unmask(kidMasked, code: parentCode, role: .kid, nonce: nonce),
                                                   transcript: transcript)
        let mac = CodePairing.confirmation(key: parentKey, role: .parent, transcript: transcript)
        return (parentKey, kidKey, transcript, mac)
    }

    func testSameCodeAgreesAndGrantOpens() throws {
        let r = try exchange(parentCode: "482913", kidCode: "482913")
        XCTAssertTrue(CodePairing.verify(r.mac, key: r.kidKey, role: .parent, transcript: r.transcript))
        let secret = SyncSecret.generate()
        let invite = PairingInvite(deviceID: "kid-device-1", kidName: "Maya", code: "482913", created: fixedDate, secret: secret)
        let grant = try CodePairing.sealGrant(invite, key: r.kidKey)
        XCTAssertEqual(try CodePairing.openGrant(grant, key: r.parentKey).secret, secret)
    }

    func testWrongCodeIsRejected() throws {
        let r = try exchange(parentCode: "482913", kidCode: "482914")
        XCTAssertFalse(CodePairing.verify(r.mac, key: r.kidKey, role: .parent, transcript: r.transcript))
    }

    func testMaskedKeyDoesNotRevealPublicKey() {
        let nonce = SyncRandom.bytes(16)
        let pk = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation
        let masked = CodePairing.mask(pk, code: "000001", role: .parent, nonce: nonce)
        XCTAssertNotEqual(masked, pk)
        XCTAssertEqual(CodePairing.unmask(masked, code: "000001", role: .parent, nonce: nonce), pk)
    }

    func testCodeNormalization() {
        XCTAssertEqual(CodePairing.normalized("123 456"), "123456")
        XCTAssertNil(CodePairing.normalized("12345"))
    }
}

// MARK: - Relay loopback against a mock ntfy server

/// In-memory ntfy: POST /<topic> stores a message; GET /<topic>/json?poll=1&since=… replays.
final class MockRelayProtocol: URLProtocol {
    struct Stored { var id: String; var time: Int; var body: String }

    static let lock = NSLock()
    static var topics: [String: [Stored]] = [:]
    static var hosts: Set<String> = []
    static var publishHeaders: [[String: String]] = []
    static var counter = 0

    static func reset() {
        lock.lock(); defer { lock.unlock() }
        topics = [:]; hosts = []; publishHeaders = []; counter = 0
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return fail(400) }
        let parts = url.path.split(separator: "/").map(String.init)
        guard let topic = parts.first else { return fail(404) }
        Self.lock.lock()
        Self.hosts.insert(url.host ?? "")
        Self.lock.unlock()

        if request.httpMethod == "POST" {
            let body = request.httpBody ?? Self.read(request.httpBodyStream)
            guard let text = String(data: body, encoding: .utf8), body.count <= 4_096 else { return fail(413) }
            Self.lock.lock()
            Self.counter += 1
            let stored = Stored(id: "msg\(Self.counter)", time: 1_766_000_000 + Self.counter, body: text)
            Self.topics[topic, default: []].append(stored)
            Self.publishHeaders.append(request.allHTTPHeaderFields ?? [:])
            Self.lock.unlock()
            let json = try? JSONSerialization.data(withJSONObject: ["id": stored.id, "time": stored.time, "event": "message", "topic": topic, "message": text])
            return respond(200, json ?? Data())
        }

        guard parts.count == 2, parts[1] == "json" else { return fail(404) }
        let since = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "since" }?.value ?? "all"
        Self.lock.lock()
        let list = Self.topics[topic] ?? []
        Self.lock.unlock()
        let after: [Stored]
        if since == "all" {
            after = list
        } else if let i = list.firstIndex(where: { $0.id == since }) {
            after = Array(list[(i + 1)...])
        } else if let t = Int(since) {
            after = list.filter { $0.time >= t }
        } else {
            after = list
        }
        var lines: [String] = [#"{"id":"ka1","time":1766000000,"event":"keepalive","topic":"\#(topic)"}"#]
        for m in after {
            let obj: [String: Any] = ["id": m.id, "time": m.time, "event": "message", "topic": topic, "message": m.body]
            if let d = try? JSONSerialization.data(withJSONObject: obj), let s = String(data: d, encoding: .utf8) { lines.append(s) }
        }
        respond(200, Data((lines.joined(separator: "\n") + "\n").utf8))
    }

    private static func read(_ stream: InputStream?) -> Data {
        guard let stream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }

    private func respond(_ code: Int, _ body: Data) {
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func fail(_ code: Int) { respond(code, Data()) }
}

final class RelayLoopbackTests: XCTestCase {
    private var client: RelayClient!

    override func setUp() {
        super.setUp()
        MockRelayProtocol.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockRelayProtocol.self]
        client = RelayClient(baseURL: URL(string: "https://relay.invalid")!, session: URLSession(configuration: config))
    }

    private func publish(_ env: SyncEnvelope, secret: SyncSecret) async throws -> Int {
        let frames = try RelayFraming.frames(for: try SyncCodec.seal(env, secret: secret))
        for f in frames { try await client.publish(f, topic: secret.relayTopic(from: env.role)) }
        return frames.count
    }

    /// Polls a topic and returns every envelope that reassembles and opens.
    private func receive(_ secret: SyncSecret, from role: SyncRole, since: String = "all") async throws -> (envelopes: [SyncEnvelope], lastID: String?) {
        let messages = try await client.poll(topic: secret.relayTopic(from: role), since: since)
        var r = RelayReassembler()
        var out: [SyncEnvelope] = []
        for m in messages {
            if let blob = r.add(m.message ?? "") { out.append(try SyncCodec.open(blob, secret: secret, from: role)) }
        }
        return (out, messages.last?.id)
    }

    func testSnapshotAndCommandsLoopBackThroughRelay() async throws {
        let secret = SyncSecret.generate()

        // Kid → parent: a snapshot big enough to need several frames.
        let snap = sampleSnapshot(activityCount: 120)
        let kidEnv = envelope(SyncPayload(snapshot: snap))
        let frameCount = try await publish(kidEnv, secret: secret)
        XCTAssertGreaterThan(frameCount, 1, "test should exercise chunking")

        // The relay only ever held ciphertext.
        let stored = MockRelayProtocol.topics[secret.relayTopic(from: .kid)] ?? []
        XCTAssertEqual(stored.count, frameCount)
        for m in stored {
            XCTAssertFalse(m.body.contains("Art set with markers"))
            XCTAssertFalse(m.body.contains("10 more minutes please"))
            XCTAssertLessThanOrEqual(m.body.utf8.count, 4_096)
        }
        XCTAssertEqual(MockRelayProtocol.hosts, ["relay.invalid"], "no request left the mock")
        XCTAssertTrue(MockRelayProtocol.publishHeaders.allSatisfy { $0["Firebase"] == "no" })

        var parentDedupe = MessageDeduper()
        let first = try await receive(secret, from: .kid)
        XCTAssertEqual(first.envelopes.count, 1)
        XCTAssertEqual(first.envelopes.first?.payload.snapshot, snap)
        XCTAssertTrue(parentDedupe.insert(first.envelopes[0].id))

        // A replay (poll from the start again) is dropped by the deduper.
        let replay = try await receive(secret, from: .kid)
        XCTAssertEqual(replay.envelopes.count, 1)
        XCTAssertFalse(parentDedupe.insert(replay.envelopes[0].id))

        // Polling after the last id returns nothing new.
        let none = try await receive(secret, from: .kid, since: first.lastID ?? "all")
        XCTAssertTrue(none.envelopes.isEmpty)

        // Parent → kid on the other topic: a command, sent twice (a resend), applied once.
        let command = ParentCommand(deviceID: snap.deviceID, parentID: "parent-1", parentName: "Mom",
                                    action: .addTime(group: "kids", minutes: 15), sent: fixedDate)
        _ = try await publish(envelope(SyncPayload(commands: [command]), sender: "parent-1", role: .parent), secret: secret)
        _ = try await publish(envelope(SyncPayload(commands: [command]), sender: "parent-1", role: .parent), secret: secret)
        let kidSide = try await receive(secret, from: .parent)
        XCTAssertEqual(kidSide.envelopes.count, 2)
        var applied = MessageDeduper()
        let appliedCount = kidSide.envelopes.flatMap { $0.payload.commands ?? [] }.filter { applied.insert($0.id) }.count
        XCTAssertEqual(appliedCount, 1)

        // The kid's own topic doesn't contain the parent's messages and vice versa.
        let kidTopicAgain = try await receive(secret, from: .kid)
        XCTAssertEqual(kidTopicAgain.envelopes.count, 1)
    }

    func testOtherPairingCantReadTheTopic() async throws {
        let secret = SyncSecret.generate()
        _ = try await publish(envelope(SyncPayload(snapshot: sampleSnapshot())), secret: secret)
        var wrong = SyncSecret.generate()
        wrong.topic = secret.topic  // knows the topic, not the key
        do {
            _ = try await receive(wrong, from: .kid)
            XCTFail("opening with the wrong key should fail")
        } catch {
            XCTAssertEqual(error as? SyncError, .crypto)
        }
    }

    func testRelayErrorsSurface() async throws {
        let bad = RelayClient(baseURL: URL(string: "https://relay.invalid")!, session: {
            let c = URLSessionConfiguration.ephemeral
            c.protocolClasses = [MockRelayProtocol.self]
            return URLSession(configuration: c)
        }())
        do {
            try await bad.publish(String(repeating: "x", count: 5_000), topic: "t")
            XCTFail("an oversize body should be refused by the mock")
        } catch {
            XCTAssertEqual(error as? SyncError, .relayHTTP(413))
        }
    }

    func testRelayURLValidation() {
        XCTAssertNotNil(RelayClient.validatedURL("https://ntfy.sh"))
        XCTAssertNotNil(RelayClient.validatedURL("https://ntfy.example.org/"))
        XCTAssertNil(RelayClient.validatedURL("http://ntfy.example.org"))
        XCTAssertNil(RelayClient.validatedURL("not a url"))
    }
}

final class ParentFeatureTests: XCTestCase {
    private func date(weekday: Int, hour: Int, minute: Int = 0) -> Date {
        // 2026-12-13 is a Sunday (weekday 1).
        var c = DateComponents(year: 2026, month: 12, day: 12 + weekday, hour: hour, minute: minute)
        c.calendar = Calendar(identifier: .gregorian)
        return c.date!
    }

    func testOvernightDowntime() {
        var slots = DowntimeSlot.defaults()
        slots[1].enabled = true  // Monday 20:00 → 07:00
        let cal = Calendar(identifier: .gregorian)
        XCTAssertTrue(DowntimeSlot.isActive(slots, at: date(weekday: 2, hour: 21), calendar: cal))
        XCTAssertTrue(DowntimeSlot.isActive(slots, at: date(weekday: 3, hour: 6), calendar: cal), "Monday night runs into Tuesday morning")
        XCTAssertFalse(DowntimeSlot.isActive(slots, at: date(weekday: 3, hour: 8), calendar: cal))
        XCTAssertFalse(DowntimeSlot.isActive(slots, at: date(weekday: 2, hour: 19), calendar: cal))
    }

    func testParentFeatureCommandsSurviveSealing() throws {
        let secret = SyncSecret.generate()
        let custom = KidCustomization(kidName: "Maya", ageGroup: "kids", themeColor: "purple", tileOrder: [UUID()], hiddenTiles: [],
                                      favoriteSubjects: ["Space"], readingLevel: "Early reader", welcomeMessage: "Hi!",
                                      liquidGlass: true, stickers: true, doodle: false, boredom: true, windDown: true)
        let actions: [ParentAction] = [.customize(custom), .addChore(LinkedChore(title: "Feed the cat", minutes: 10)),
                                       .ping(kind: "dinner", message: "Dinner!"), .pauseNow(minutes: 0), .resume,
                                       .setSchedule(DowntimeSlot.defaults())]
        let commands = actions.map { ParentCommand(deviceID: "kid", parentID: "p", parentName: "Mom", action: $0, sent: fixedDate) }
        let env = SyncEnvelope(id: UUID(), sender: "p", role: .parent, sent: fixedDate, payload: SyncPayload(commands: commands))
        let opened = try SyncCodec.open(try SyncCodec.seal(env, secret: secret), secret: secret, from: .parent)
        XCTAssertEqual(opened.payload.commands?.map(\.action), actions)
    }

    func testSnapshotExtrasRoundTripAndOldSnapshotsDecode() throws {
        var snap = KidSnapshot(deviceID: "kid", kidName: "Maya", ageGroup: "kids")
        snap.updated = fixedDate
        snap.editExtras { $0.streak = 4; $0.chores = [LinkedChore(title: "Bed", minutes: 5, state: "done")] }
        let back = try JSONDecoder().decode(KidSnapshot.self, from: JSONEncoder().encode(snap))
        XCTAssertEqual(back, snap)
        // A snapshot saved before extras existed still decodes.
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(KidSnapshot(deviceID: "k", kidName: "L", ageGroup: "kids"))) as! [String: Any]
        json["extras"] = nil
        let old = try JSONDecoder().decode(KidSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.extras)
    }
}
