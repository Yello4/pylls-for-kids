import SwiftUI
import AVFoundation
#if os(iOS)
import PencilKit
#else
import AppKit
#endif

// MARK: - Kid fun features (Pylls 1.4)
//
// Sticker Book + daily streak, Pyll avatar maker, Doodle pad + gallery, Daily Boredom
// Buster, Wind-down (generated calm sounds + breathing), and the parent features that land
// on the kid's device: chores, downtime schedule lock, pause, pings, and Customize.
// All art here is drawn in code (original shapes); all sounds are generated noise.

struct AvatarConfig: Codable, Equatable {
    var color: Int = 0
    var hat: Int = 0
    var glasses: Int = 0
    var accessory: Int = 0

    /// Index 0 is Pyll's original blue (the default).
    static let colors: [Color] = [
        PyllsTheme.pyllTop,
        Color(red: 0.98, green: 0.55, blue: 0.30), Color(red: 0.36, green: 0.62, blue: 0.98),
        Color(red: 0.40, green: 0.80, blue: 0.48), Color(red: 0.75, green: 0.48, blue: 0.95),
        Color(red: 0.98, green: 0.42, blue: 0.62), Color(red: 0.98, green: 0.80, blue: 0.25),
    ]
    static let hats = ["None", "Party hat", "Beanie", "Crown"]
    static let glassesNames = ["None", "Round", "Cool shades"]
    static let accessories = ["None", "Bow", "Scarf", "Headphones"]
}

struct FunData: Codable, Equatable {
    /// "yyyy-MM-dd" → sticker index (0..<24).
    var stickerDays: [String: Int] = [:]
    var avatar = AvatarConfig()
    var boredomDoneDay: String = ""
    var chores: [LinkedChore] = []
    var schedule: [DowntimeSlot] = DowntimeSlot.defaults()
    var pausedUntil: Date? = nil
    var ping: FunPing? = nil
    var customization: KidCustomization? = nil
    var requestEvents: [RequestEvent] = []
}

struct FunPing: Codable, Equatable {
    var kind: String
    var message: String
    var from: String
}

struct RequestEvent: Codable, Equatable {
    var date: Date
    var approved: Bool
}

@MainActor
final class KidFunStore: ObservableObject {
    static let shared = KidFunStore()
    private static let key = "pylls.fun.v1"
    static let stickerCount = 24

    @Published private(set) var data = FunData()
    @Published var now = Date()
    private var ticker: Timer?

    private init() {
        if let raw = UserDefaults.standard.data(forKey: Self.key), let saved = try? JSONDecoder().decode(FunData.self, from: raw) {
            data = saved
        }
#if DEBUG
        if UserDefaults.standard.bool(forKey: "PyllsFunSample") { loadSample() }
#endif
        ticker = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { _ in
            Task { @MainActor in KidFunStore.shared.now = Date() }
        }
    }

    private func update(_ change: (inout FunData) -> Void) {
        change(&data)
        if let raw = try? JSONEncoder().encode(data) { UserDefaults.standard.set(raw, forKey: Self.key) }
    }

    static func day(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    // MARK: Features on/off (Pyllot → Customize)

    var stickersOn: Bool { data.customization?.stickers ?? true }
    var doodleOn: Bool { data.customization?.doodle ?? true }
    var boredomOn: Bool { data.customization?.boredom ?? true }
    var windDownOn: Bool { data.customization?.windDown ?? true }
    var welcome: String { data.customization?.welcomeMessage ?? "" }
    var themeColor: Color { PlaypodThemeColor.color(data.customization?.themeColor ?? "blue") }

    // MARK: Stickers + streak

    /// Earns today's sticker (once a day): opening a learning item or finishing a challenge.
    func earnToday() {
        guard stickersOn else { return }
        let today = Self.day()
        guard data.stickerDays[today] == nil else { return }
        let index = data.stickerDays.count % Self.stickerCount
        update { $0.stickerDays[today] = index }
    }

    var earnedToday: Bool { data.stickerDays[Self.day()] != nil }

    /// Days in a row with a sticker, ending today (or yesterday, if today isn't earned yet).
    var streak: Int {
        var count = 0
        var date = Date()
        if data.stickerDays[Self.day(date)] == nil {
            date = Calendar.current.date(byAdding: .day, value: -1, to: date) ?? date
        }
        while data.stickerDays[Self.day(date)] != nil {
            count += 1
            date = Calendar.current.date(byAdding: .day, value: -1, to: date) ?? date
        }
        return count
    }

    var earnedStickers: Set<Int> { Set(data.stickerDays.values) }

    // MARK: Avatar

    func setAvatar(_ a: AvatarConfig) { update { $0.avatar = a } }

    // MARK: Boredom Buster

    var todaysChallenge: String {
        let dayNumber = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        // A fixed shuffle so neighbouring days aren't neighbouring prompts.
        return BoredomBuster.prompts[(dayNumber * 37) % BoredomBuster.prompts.count]
    }

    var challengeDone: Bool { data.boredomDoneDay == Self.day() }

    func finishChallenge() {
        update { $0.boredomDoneDay = Self.day() }
        earnToday()
    }

    // MARK: Chores

    func markChoreDone(_ id: UUID) {
        update { d in
            if let i = d.chores.firstIndex(where: { $0.id == id }), d.chores[i].state == "todo" {
                d.chores[i].state = "done"
                d.chores[i].doneAt = Date()
            }
        }
        PyllotLinkAgent.shared.sync()
    }

    // MARK: Lock (downtime schedule, pause)

    var isPaused: Bool {
        guard let until = data.pausedUntil else { return false }
        return until > now
    }

    var inDowntime: Bool { DowntimeSlot.isActive(data.schedule, at: now) }

    var isLocked: Bool { isPaused || inDowntime }

    func dismissPing() { update { $0.ping = nil } }

    // MARK: Parent actions (from PyllotLinkAgent.apply)

    func apply(_ action: ParentAction, from parentName: String, rules: KidRulesStore, launcher: LauncherStore?) {
        switch action {
        case .setSchedule(let slots):
            update { $0.schedule = slots }
        case .addChore(let chore):
            update { d in if !d.chores.contains(where: { $0.id == chore.id }) { d.chores.append(chore) } }
        case .removeChore(let id):
            update { $0.chores.removeAll { $0.id == id } }
        case .approveChore(let id):
            guard let chore = data.chores.first(where: { $0.id == id }), chore.state != "approved" else { return }
            update { d in if let i = d.chores.firstIndex(where: { $0.id == id }) { d.chores[i].state = "approved" } }
            let group = AgeGroup(rawValue: UserDefaults.standard.string(forKey: AgeGroup.storageKey) ?? "") ?? .default
            rules.extend(minutes: chore.minutes, for: group)
        case .declineChore(let id):
            update { d in if let i = d.chores.firstIndex(where: { $0.id == id }) { d.chores[i].state = "declined" } }
        case .ping(let kind, let message):
            update { $0.ping = FunPing(kind: kind, message: message, from: parentName) }
        case .pauseNow(let minutes):
            update { $0.pausedUntil = minutes > 0 ? Date().addingTimeInterval(Double(minutes) * 60) : Date.distantFuture }
        case .resume:
            update { $0.pausedUntil = nil }
        case .customize(let c):
            update { $0.customization = c }
            applyCustomization(c, launcher: launcher)
        default:
            break
        }
        now = Date()
    }

    func recordRequest(approved: Bool) {
        update { d in
            d.requestEvents.append(RequestEvent(date: Date(), approved: approved))
            let cutoff = Date().addingTimeInterval(-14 * 86_400)
            d.requestEvents.removeAll { $0.date < cutoff }
        }
    }

    private func applyCustomization(_ c: KidCustomization, launcher: LauncherStore?) {
        let defaults = UserDefaults.standard
        let name = c.kidName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { defaults.set(name, forKey: PyllsSettingsKeys.childName) }
        if AgeGroup(rawValue: c.ageGroup) != nil { defaults.set(c.ageGroup, forKey: AgeGroup.storageKey) }
        defaults.set(c.liquidGlass, forKey: LiquidGlass.key)
        guard let launcher else { return }
        if !c.tileOrder.isEmpty { launcher.setShortcutOrder(c.tileOrder) }
        for s in launcher.shortcuts {
            let show = !c.hiddenTiles.contains(s.id)
            if s.showOnHome != show { launcher.setShowOnHome(show, for: s) }
        }
        let group = AgeGroup(rawValue: c.ageGroup) ?? .default
        launcher.surfaceGames(matching: c.favoriteSubjects, in: group)
    }

    // MARK: Report for Pyllot

    func extras(rules: KidRulesStore, launcher: LauncherStore?) -> KidExtras {
        var e = KidExtras()
        e.streak = streak
        e.stickersEarned = data.stickerDays.count
        e.chores = data.chores
        e.schedule = data.schedule
        e.pausedUntil = isPaused ? data.pausedUntil : nil
        e.customization = data.customization
        let weekAgo = Date().addingTimeInterval(-7 * 86_400)
        e.approvedThisWeek = data.requestEvents.filter { $0.date > weekAgo && $0.approved }.count
        e.deniedThisWeek = data.requestEvents.filter { $0.date > weekAgo && !$0.approved }.count

        let calendar = Calendar.current
        let startToday = calendar.startOfDay(for: Date())
        var days = [Int](repeating: 0, count: 7)
        var byKind: [String: Int] = [:]
        var byItem: [String: (kind: String, seconds: Int)] = [:]
        for entry in rules.data.activity {
            guard let seconds = entry.seconds, seconds > 0 else { continue }
            let dayStart = calendar.startOfDay(for: entry.start)
            let ago = calendar.dateComponents([.day], from: dayStart, to: startToday).day ?? 99
            guard ago >= 0, ago < 7 else { continue }
            days[6 - ago] += seconds
            let kind = Self.kind(of: entry.name, launcher: launcher)
            byKind[kind, default: 0] += seconds
            byItem[entry.name, default: (kind, 0)].seconds += seconds
        }
        e.weekDays = days.map { $0 / 60 }
        e.weekMinutesByKind = byKind.mapValues { $0 / 60 }
        e.topItems = byItem.sorted { $0.value.seconds > $1.value.seconds }.prefix(5)
            .map { LinkedUsage(name: $0.key, kind: $0.value.kind, minutes: $0.value.seconds / 60) }
        return e
    }

    static func kind(of name: String, launcher: LauncherStore?) -> String {
        if let launcher {
            if AgeGroup.allCases.contains(where: { g in launcher.games(for: g).contains { $0.name == name } }) { return "Games" }
            if launcher.books.contains(where: { $0.title == name }) { return "Books" }
            if let s = launcher.shortcuts.first(where: { $0.name == name }) {
                return s.urlString.lowercased().hasPrefix("http") && s.appStoreID == nil ? "Websites" : "Apps"
            }
        }
        let learning = ["ABC", "123", "Colors", "Animals", "Ornaments", "Learn", "Trivia", "Reading"]
        if learning.contains(where: { name.localizedCaseInsensitiveContains($0) }) { return "Learning" }
        return "Other"
    }

#if DEBUG
    private func loadSample() {
        var d = FunData()
        for i in 0..<9 {
            if let date = Calendar.current.date(byAdding: .day, value: -i, to: Date()) { d.stickerDays[Self.day(date)] = 8 - i }
        }
        d.avatar = AvatarConfig(color: 3, hat: 1, glasses: 1, accessory: 2)
        d.chores = [LinkedChore(title: "Feed the cat", minutes: 10),
                    LinkedChore(title: "Make your bed", minutes: 5, state: "done", doneAt: Date())]
        if let mode = UserDefaults.standard.string(forKey: "PyllsFunSampleWelcome") {
            d.customization = KidCustomization(kidName: "Jon", ageGroup: "kids", themeColor: "purple", tileOrder: [], hiddenTiles: [],
                                               favoriteSubjects: ["Space"], readingLevel: "Early reader", welcomeMessage: mode,
                                               liquidGlass: false, stickers: true, doodle: true, boredom: true, windDown: true)
        }
        data = d
    }
#endif
}

// MARK: - Boredom Buster prompts (original)

enum BoredomBuster {
    static let prompts: [String] = [
        "Build a blanket fort and name it.", "Draw a map of a pretend island.", "Make up a new dance move and teach it to someone.",
        "Find 5 things that are blue.", "Build the tallest tower you can from cups or blocks.", "Write a tiny comic with 3 boxes.",
        "Make a paper airplane and see how far it flies.", "Do 10 jumping jacks, then 10 frog hops.", "Invent a new sandwich (ask a grown-up first!).",
        "Make a hand-shadow animal on the wall.", "Hide a toy and give clues to find it.", "Sing a song in your silliest voice.",
        "Draw your family as superheroes.", "Count how many windows are in your home.", "Make a card for someone you love.",
        "Build a marble run from paper tubes.", "Have a 5-minute dance party.", "Make a nature collection: a leaf, a stone, a stick.",
        "Tell a story that starts with “Once upon a sock…”.", "Play “I spy” with someone nearby.", "Make a puppet from a paper bag or sock.",
        "Draw what you think lives on the moon.", "Practice a magic trick.", "Line up your toys from smallest to biggest.",
        "Make up a secret handshake.", "Build a car from a cardboard box.", "Do a puzzle or make one by cutting up a drawing.",
        "Balance on one foot while counting to 20.", "Make a crown out of paper.", "Write down 3 things that made you smile today.",
        "Stack pillows into a mountain and climb it (carefully!).", "Pretend the floor is lava for 3 minutes.", "Draw a robot and give it a job.",
        "Make a music band with pots and spoons.", "Count the colors in a rainbow drawing you make.", "Make up a new board game rule.",
        "Read a book to a stuffed animal.", "Create a treasure hunt with 3 clues.", "Water a plant or help with one chore.",
        "Draw your dream treehouse.", "Make animal shapes with playdough or clay.", "Play “Simon says” with someone.",
        "Build a bridge from books.", "Make a bookmark and decorate it.", "Find something that starts with every letter of your name.",
        "Do a slow-motion race across the room.", "Make up a song about breakfast.", "Draw a monster that is very friendly.",
        "Make a paper chain as long as you are tall.", "Put on a tiny puppet show.", "Do 5 yoga poses like animals.",
        "Make a time capsule note for next year.", "Draw a new flag for your room.", "Make a maze on paper for someone to solve.",
        "Clean up one corner and make it super tidy.", "Make a pretend restaurant menu.", "Design a new planet and its creatures.",
        "Go on a sound hunt: list 5 sounds you hear.", "Make a thank-you drawing for a helper.", "Build a fort for your stuffed animals.",
    ]
}

// MARK: - Drawn art (original vector shapes)

struct StarShape: Shape {
    var points = 5
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY)
        let outer = min(r.width, r.height) / 2
        let inner = outer * 0.45
        for i in 0..<(points * 2) {
            let angle = Double(i) * .pi / Double(points) - .pi / 2
            let radius = i.isMultiple(of: 2) ? outer : inner
            let pt = CGPoint(x: c.x + CGFloat(cos(angle)) * radius, y: c.y + CGFloat(sin(angle)) * radius)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

struct HeartShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        p.move(to: CGPoint(x: r.midX, y: r.maxY - h * 0.05))
        p.addCurve(to: CGPoint(x: r.minX + w * 0.02, y: r.minY + h * 0.32),
                   control1: CGPoint(x: r.minX + w * 0.2, y: r.maxY - h * 0.25), control2: CGPoint(x: r.minX, y: r.minY + h * 0.55))
        p.addArc(center: CGPoint(x: r.minX + w * 0.27, y: r.minY + h * 0.3), radius: w * 0.25, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addArc(center: CGPoint(x: r.minX + w * 0.73, y: r.minY + h * 0.3), radius: w * 0.25, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addCurve(to: CGPoint(x: r.midX, y: r.maxY - h * 0.05),
                   control1: CGPoint(x: r.maxX, y: r.minY + h * 0.55), control2: CGPoint(x: r.maxX - w * 0.2, y: r.maxY - h * 0.25))
        return p
    }
}

struct PolygonShape: Shape {
    var sides: Int
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY)
        let radius = min(r.width, r.height) / 2
        for i in 0..<sides {
            let angle = Double(i) * 2 * .pi / Double(sides) - .pi / 2
            let pt = CGPoint(x: c.x + CGFloat(cos(angle)) * radius, y: c.y + CGFloat(sin(angle)) * radius)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

struct FlameShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addCurve(to: CGPoint(x: r.midX, y: r.maxY),
                   control1: CGPoint(x: r.maxX + w * 0.15, y: r.minY + h * 0.45), control2: CGPoint(x: r.maxX, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.midX, y: r.minY),
                   control1: CGPoint(x: r.minX, y: r.maxY), control2: CGPoint(x: r.minX - w * 0.1, y: r.minY + h * 0.5))
        return p
    }
}

struct MoonShape: Shape {
    func path(in r: CGRect) -> Path {
        let radius = min(r.width, r.height) / 2
        let c = CGPoint(x: r.midX, y: r.midY)
        let top = CGPoint(x: c.x + radius * 0.5, y: c.y - radius * 0.866)
        let bottom = CGPoint(x: c.x + radius * 0.5, y: c.y + radius * 0.866)
        var p = Path()
        p.move(to: top)
        p.addArc(center: c, radius: radius, startAngle: .degrees(-60), endAngle: .degrees(60), clockwise: true)
        p.addQuadCurve(to: top, control: CGPoint(x: c.x - radius * 0.2, y: c.y))
        p.closeSubpath()
        return p
    }
}

/// 24 original stickers: 6 shapes × 4 color pairs, each with a little face.
struct StickerArt: View {
    let index: Int
    var earned = true

    private static let palette: [(Color, Color)] = [
        (Color(red: 1.0, green: 0.78, blue: 0.2), Color(red: 0.98, green: 0.55, blue: 0.1)),
        (Color(red: 0.98, green: 0.45, blue: 0.62), Color(red: 0.85, green: 0.2, blue: 0.45)),
        (Color(red: 0.45, green: 0.78, blue: 0.98), Color(red: 0.2, green: 0.45, blue: 0.9)),
        (Color(red: 0.55, green: 0.88, blue: 0.5), Color(red: 0.2, green: 0.62, blue: 0.3)),
    ]

    var body: some View {
        let colors = Self.palette[(index / 6) % 4]
        let fill = LinearGradient(colors: earned ? [colors.0, colors.1] : [Color(white: 0.88), Color(white: 0.8)],
                                  startPoint: .top, endPoint: .bottom)
        ZStack {
            shape.fill(fill)
            shape.stroke(Color.white, lineWidth: 4)
            if earned {
                HStack(spacing: 8) {
                    Circle().fill(Color.black.opacity(0.75)).frame(width: 7, height: 7)
                    Circle().fill(Color.black.opacity(0.75)).frame(width: 7, height: 7)
                }
                .offset(y: -2)
                Capsule().fill(Color.black.opacity(0.7)).frame(width: 12, height: 3).offset(y: 8)
            } else {
                Text("?").font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(Color.white)
            }
        }
        .shadow(color: .black.opacity(earned ? 0.15 : 0), radius: 3, y: 2)
        .aspectRatio(1, contentMode: .fit)
    }

    private var shape: AnyShape {
        switch index % 6 {
        case 0: return AnyShape(StarShape())
        case 1: return AnyShape(HeartShape())
        case 2: return AnyShape(Circle())
        case 3: return AnyShape(PolygonShape(sides: 6))
        case 4: return AnyShape(StarShape(points: 8))
        default: return AnyShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

/// Pyll as a customizable round friend (color, hat, glasses, accessory).
struct PyllAvatarView: View {
    let config: AvatarConfig

    // Pyll is always the original blue pill with its two eyes; the avatar maker
    // only adds accessories (and an optional color, "Original" first).
    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            let pw = s * 0.9, ph = s * 0.52
            let left = (s - pw) / 2
            let cy = s * 0.6
            let eyeW = ph * 0.16, eyeGap = ph * 0.22
            let e1 = left + ph * 0.5 + eyeW / 2
            let e2 = e1 + eyeW + eyeGap
            let eyeY = cy + ph * 0.06
            ZStack(alignment: .topLeading) {
                pill(pw: pw, ph: ph)
                    .position(x: s / 2, y: cy)
                Capsule().fill(Color.black).frame(width: eyeW, height: ph * 0.34).position(x: e1, y: eyeY)
                Capsule().fill(Color.black).frame(width: eyeW, height: ph * 0.34).position(x: e2, y: eyeY)
                glasses(ph).position(x: (e1 + e2) / 2, y: eyeY)
                accessory(s, ph: ph, pw: pw, cy: cy).frame(width: s, height: s)
                hat(ph).position(x: (e1 + e2) / 2, y: cy - ph * 0.62)
            }
            .frame(width: s, height: s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("Pyll avatar")
    }

    @ViewBuilder private func pill(pw: CGFloat, ph: CGFloat) -> some View {
        if config.color == 0 {
            Capsule()
                .fill(LinearGradient(colors: [PyllsTheme.pyllTop, PyllsTheme.pyllBottom], startPoint: .top, endPoint: .bottom))
                .pyllTint()
                .frame(width: pw, height: ph)
        } else {
            let c = AvatarConfig.colors[config.color % AvatarConfig.colors.count]
            Capsule()
                .fill(LinearGradient(colors: [c.opacity(0.85), c], startPoint: .top, endPoint: .bottom))
                .frame(width: pw, height: ph)
        }
    }

    @ViewBuilder private func glasses(_ h: CGFloat) -> some View {
        switch config.glasses {
        case 1:
            HStack(spacing: h * 0.04) {
                Circle().stroke(Color.black.opacity(0.85), lineWidth: h * 0.05).frame(width: h * 0.4, height: h * 0.4)
                Circle().stroke(Color.black.opacity(0.85), lineWidth: h * 0.05).frame(width: h * 0.4, height: h * 0.4)
            }
        case 2:
            HStack(spacing: h * 0.02) {
                RoundedRectangle(cornerRadius: h * 0.08).fill(Color.black.opacity(0.9)).frame(width: h * 0.42, height: h * 0.26)
                RoundedRectangle(cornerRadius: h * 0.08).fill(Color.black.opacity(0.9)).frame(width: h * 0.42, height: h * 0.26)
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder private func hat(_ h: CGFloat) -> some View {
        switch config.hat {
        case 1:
            PolygonShape(sides: 3)
                .fill(LinearGradient(colors: [.pink, .orange], startPoint: .top, endPoint: .bottom))
                .frame(width: h * 0.7, height: h * 0.7)
                .overlay(Circle().fill(Color.yellow).frame(width: h * 0.16).offset(y: -h * 0.35))
        case 2:
            Capsule()
                .fill(Color(red: 0.2, green: 0.5, blue: 0.85))
                .frame(width: h * 1.0, height: h * 0.42)
                .overlay(Circle().fill(Color.white).frame(width: h * 0.2).offset(y: -h * 0.22))
                .offset(y: h * 0.14)
        case 3:
            StarShape(points: 5)
                .fill(Color(red: 1, green: 0.8, blue: 0.15))
                .frame(width: h * 0.7, height: h * 0.62)
        default:
            EmptyView()
        }
    }

    @ViewBuilder private func accessory(_ s: CGFloat, ph: CGFloat, pw: CGFloat, cy: CGFloat) -> some View {
        let right = (s + pw) / 2
        switch config.accessory {
        case 1:
            HStack(spacing: 0) {
                PolygonShape(sides: 3).rotation(.degrees(90)).fill(Color.pink).frame(width: ph * 0.3, height: ph * 0.3)
                Circle().fill(Color.pink).frame(width: ph * 0.13)
                PolygonShape(sides: 3).rotation(.degrees(-90)).fill(Color.pink).frame(width: ph * 0.3, height: ph * 0.3)
            }
            .position(x: right - ph * 0.55, y: cy - ph * 0.42)
        case 2:
            Capsule()
                .fill(Color.red.opacity(0.9))
                .frame(width: pw * 0.5, height: ph * 0.2)
                .position(x: s / 2, y: cy + ph * 0.44)
        case 3:
            ZStack {
                Path { p in
                    p.addArc(center: CGPoint(x: s / 2, y: cy), radius: pw * 0.5, startAngle: .degrees(195), endAngle: .degrees(345), clockwise: false)
                }
                .stroke(Color(white: 0.25), lineWidth: ph * 0.1)
                Capsule().fill(Color(white: 0.25)).frame(width: ph * 0.2, height: ph * 0.5).position(x: (s - pw) / 2 + ph * 0.06, y: cy)
                Capsule().fill(Color(white: 0.25)).frame(width: ph * 0.2, height: ph * 0.5).position(x: right - ph * 0.06, y: cy)
            }
        default:
            EmptyView()
        }
    }
}

/// Mockup tile icon (drawn, not SF Symbols) for a fun feature.
struct FunIcon: View {
    let kind: String
    let color: Color

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [color.opacity(0.75), color], startPoint: .top, endPoint: .bottom))
            Circle().stroke(Color.white, lineWidth: 4)
            glyph.padding(14)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    @ViewBuilder private var glyph: some View {
        switch kind {
        case "stickers": StarShape().fill(Color.white)
        case "avatar": PyllAvatarView(config: KidFunStore.shared.data.avatar)
        case "doodle":
            Path { p in
                p.move(to: CGPoint(x: 2, y: 30))
                p.addCurve(to: CGPoint(x: 40, y: 12), control1: CGPoint(x: 14, y: -6), control2: CGPoint(x: 24, y: 46))
            }
            .stroke(Color.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            .frame(width: 42, height: 42)
        case "boredom":
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color.white)
                VStack(spacing: 6) {
                    HStack(spacing: 10) { dot; dot }
                    dot
                    HStack(spacing: 10) { dot; dot }
                }
            }
        case "winddown": MoonShape().fill(Color.white)
        default:
            // chores: a check mark
            Path { p in
                p.move(to: CGPoint(x: 4, y: 22)); p.addLine(to: CGPoint(x: 16, y: 34)); p.addLine(to: CGPoint(x: 38, y: 8))
            }
            .stroke(Color.white, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            .frame(width: 42, height: 42)
        }
    }

    private var dot: some View { Circle().fill(color).frame(width: 7, height: 7) }
}

// MARK: - Home pieces

/// Streak flame chip for Home.
struct StreakFlameChip: View {
    @ObservedObject private var fun = KidFunStore.shared

    var body: some View {
        HStack(spacing: 6) {
            FlameShape()
                .fill(LinearGradient(colors: [Color.yellow, Color.orange, Color.red], startPoint: .top, endPoint: .bottom))
                .frame(width: 18, height: 24)
            Text("\(fun.streak)")
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .foregroundStyle(PyllsTheme.ink)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.white, in: Capsule())
        .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
        .accessibilityLabel("\(fun.streak)-day sticker streak")
    }
}

/// The Fun row on Home plus every sheet it opens.
struct KidFunRow: View {
    @ObservedObject private var fun = KidFunStore.shared
    @State private var sheet: String?

    private var items: [(id: String, title: String, color: Color)] {
        var list: [(String, String, Color)] = []
        if fun.stickersOn { list.append(("stickers", "Stickers", Color(red: 0.98, green: 0.6, blue: 0.15))) }
        list.append(("avatar", "My Pyll", Color(red: 0.55, green: 0.4, blue: 0.95)))
        if fun.doodleOn { list.append(("doodle", "Doodle", Color(red: 0.2, green: 0.7, blue: 0.5))) }
        if fun.boredomOn { list.append(("boredom", "Bored?", Color(red: 0.95, green: 0.35, blue: 0.5))) }
        if !fun.data.chores.filter({ $0.state == "todo" || $0.state == "done" }).isEmpty {
            list.append(("chores", "Chores", Color(red: 0.2, green: 0.55, blue: 0.9)))
        }
        if fun.windDownOn { list.append(("winddown", "Wind down", Color(red: 0.25, green: 0.3, blue: 0.6))) }
        return list.map { (id: $0.0, title: $0.1, color: $0.2) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !fun.welcome.isEmpty {
                Text(fun.welcome)
                    .font(PyllsTheme.heavy(18))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(fun.themeColor, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(items, id: \.id) { item in
                        Button { sheet = item.id } label: {
                            VStack(spacing: 6) {
                                FunIcon(kind: item.id, color: item.color).frame(width: 72, height: 72)
                                Text(item.title.uppercased())
                                    .font(PyllsTheme.heavy(12))
                                    .foregroundStyle(PyllsTheme.ink)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.title)
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: 520)
        .sheet(item: Binding(get: { sheet.map(FunSheetID.init) }, set: { sheet = $0?.id })) { item in
            FunSheet(id: item.id)
        }
        .onAppear {
            switch DebugLaunch.startScreen {
            case "stickerbook", "avatar", "doodle", "boredom", "winddown", "chores": sheet = DebugLaunch.startScreen
            default: break
            }
        }
    }
}

struct FunSheetID: Identifiable {
    let id: String
}

struct FunSheet: View {
    let id: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch id {
                case "stickers", "stickerbook": StickerBookView()
                case "avatar": AvatarMakerView()
                case "doodle": DoodleView()
                case "boredom": BoredomBusterView()
                case "chores": KidChoresView()
                default: WindDownView(mode: .chosen)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
#if os(macOS)
        .frame(minWidth: 520, minHeight: 640)
#endif
    }
}

// MARK: - Sticker Book

struct StickerBookView: View {
    @ObservedObject private var fun = KidFunStore.shared
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 4)

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack(spacing: 12) {
                    FlameShape()
                        .fill(LinearGradient(colors: [.yellow, .orange, .red], startPoint: .top, endPoint: .bottom))
                        .frame(width: 34, height: 46)
                    VStack(alignment: .leading) {
                        Text("\(fun.streak)-DAY STREAK").font(PyllsTheme.heavy(24)).foregroundStyle(PyllsTheme.ink)
                        Text(fun.earnedToday ? "You got today’s sticker!" : "Open Learn or finish today’s Boredom Buster to get today’s sticker.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Text("\(fun.earnedStickers.count) OF \(KidFunStore.stickerCount) STICKERS")
                    .font(PyllsTheme.heavy(15)).foregroundStyle(PyllsTheme.band)
                    .frame(maxWidth: .infinity, alignment: .leading)
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(0..<KidFunStore.stickerCount, id: \.self) { i in
                        StickerArt(index: i, earned: fun.earnedStickers.contains(i))
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(PyllsTheme.cream.ignoresSafeArea())
        .navigationTitle("Sticker Book")
    }
}

// MARK: - Avatar maker

struct AvatarMakerView: View {
    @ObservedObject private var fun = KidFunStore.shared

    var body: some View {
        let a = fun.data.avatar
        ScrollView {
            VStack(spacing: 18) {
                PyllAvatarView(config: a).frame(width: 200, height: 200)
                Text("MAKE YOUR PYLL").font(PyllsTheme.heavy(22)).foregroundStyle(PyllsTheme.ink)
                HStack(spacing: 12) {
                    ForEach(AvatarConfig.colors.indices, id: \.self) { i in
                        Button { var c = a; c.color = i; fun.setAvatar(c) } label: {
                            Circle().fill(AvatarConfig.colors[i]).frame(width: 40, height: 40)
                                .overlay(Circle().stroke(Color.white, lineWidth: a.color == i ? 4 : 0))
                                .shadow(color: .black.opacity(0.15), radius: 2)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(i == 0 ? "Original blue" : "Color \(i + 1)")
                    }
                }
                picker("Hat", AvatarConfig.hats, a.hat) { var c = a; c.hat = $0; fun.setAvatar(c) }
                picker("Glasses", AvatarConfig.glassesNames, a.glasses) { var c = a; c.glasses = $0; fun.setAvatar(c) }
                picker("Extra", AvatarConfig.accessories, a.accessory) { var c = a; c.accessory = $0; fun.setAvatar(c) }
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(PyllsTheme.cream.ignoresSafeArea())
        .navigationTitle("My Pyll")
    }

    private func picker(_ title: String, _ names: [String], _ value: Int, set: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(PyllsTheme.heavy(14)).foregroundStyle(PyllsTheme.band)
            Picker(title, selection: Binding(get: { value }, set: set)) {
                ForEach(names.indices, id: \.self) { Text(names[$0]).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}

// MARK: - Doodle pad + gallery

enum DoodleGallery {
    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let url = base.appendingPathComponent("Doodles", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func save(_ png: Data) {
        let name = "doodle-\(Int(Date().timeIntervalSince1970)).png"
        try? png.write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    static func all() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "png" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}

struct DoodleView: View {
    @State private var color: Color = .blue
    @State private var saved = DoodleGallery.all()
    @State private var message: String?
#if os(iOS)
    @State private var canvas = PKCanvasView()
#else
    @State private var strokes: [DoodleStroke] = []
#endif
    private let colors: [Color] = [.black, .red, .orange, .yellow, .green, .blue, .purple, .pink]

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                ForEach(colors.indices, id: \.self) { i in
                    Button { color = colors[i] } label: {
                        Circle().fill(colors[i]).frame(width: 30, height: 30)
                            .overlay(Circle().stroke(Color.white, lineWidth: 3))
                            .shadow(color: .black.opacity(color == colors[i] ? 0.5 : 0.1), radius: 3)
                    }
                    .buttonStyle(.plain)
                }
            }
            pad
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(PyllsTheme.band.opacity(0.3), lineWidth: 2))
                .frame(maxHeight: 420)
            HStack {
                Button("Clear") { clear() }
                Spacer()
                Button("Save to my gallery") { save() }.buttonStyle(.borderedProminent)
            }
            if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            if !saved.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(saved, id: \.self) { url in
                            if let img = PlatformImage(contentsOfFile: url.path) {
                                platformImage(img).resizable().scaledToFit().frame(height: 80)
                                    .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(PyllsTheme.cream.ignoresSafeArea())
        .navigationTitle("Doodle")
    }

    private func platformImage(_ img: PlatformImage) -> Image {
#if os(iOS)
        Image(uiImage: img)
#else
        Image(nsImage: img)
#endif
    }

#if os(iOS)
    private var pad: some View {
        PencilCanvas(canvas: canvas, color: UIColor(color))
    }

    private func clear() { canvas.drawing = PKDrawing() }

    private func save() {
        let bounds = canvas.bounds
        let image = UIGraphicsImageRenderer(bounds: bounds).image { ctx in
            UIColor.white.setFill()
            ctx.fill(bounds)
            canvas.drawing.image(from: bounds, scale: 1).draw(in: bounds)
        }
        if let png = image.pngData() { DoodleGallery.save(png) }
        saved = DoodleGallery.all()
        message = "Saved!"
    }
#else
    private var pad: some View {
        DoodleStrokeCanvas(strokes: $strokes, color: color)
    }

    private func clear() { strokes = [] }

    @MainActor private func save() {
        let renderer = ImageRenderer(content: DoodleStrokeDrawing(strokes: strokes).frame(width: 600, height: 420).background(Color.white))
        if let cg = renderer.cgImage {
            let rep = NSBitmapImageRep(cgImage: cg)
            if let png = rep.representation(using: .png, properties: [:]) { DoodleGallery.save(png) }
        }
        saved = DoodleGallery.all()
        message = "Saved!"
    }
#endif
}

#if os(iOS)
struct PencilCanvas: UIViewRepresentable {
    let canvas: PKCanvasView
    let color: UIColor

    func makeUIView(context: Context) -> PKCanvasView {
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .white
        canvas.tool = PKInkingTool(.marker, color: color, width: 12)
        return canvas
    }

    func updateUIView(_ view: PKCanvasView, context: Context) {
        view.tool = PKInkingTool(.marker, color: color, width: 12)
    }
}
#else
struct DoodleStroke: Identifiable {
    let id = UUID()
    var points: [CGPoint]
    var color: Color
}

struct DoodleStrokeDrawing: View {
    let strokes: [DoodleStroke]
    var body: some View {
        Canvas { ctx, _ in
            for s in strokes {
                var p = Path()
                p.addLines(s.points)
                ctx.stroke(p, with: .color(s.color), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct DoodleStrokeCanvas: View {
    @Binding var strokes: [DoodleStroke]
    let color: Color

    var body: some View {
        DoodleStrokeDrawing(strokes: strokes)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                if v.translation == .zero || strokes.isEmpty || strokes[strokes.count - 1].points.isEmpty {
                    strokes.append(DoodleStroke(points: [v.location], color: color))
                } else {
                    strokes[strokes.count - 1].points.append(v.location)
                }
            }.onEnded { _ in
                strokes.append(DoodleStroke(points: [], color: color))
            })
    }
}
#endif

// MARK: - Boredom Buster

struct BoredomBusterView: View {
    @ObservedObject private var fun = KidFunStore.shared

    var body: some View {
        VStack(spacing: 22) {
            FunIcon(kind: "boredom", color: Color(red: 0.95, green: 0.35, blue: 0.5)).frame(width: 110, height: 110)
            Text("TODAY’S BOREDOM BUSTER").font(PyllsTheme.heavy(18)).foregroundStyle(PyllsTheme.band)
            Text(fun.todaysChallenge)
                .font(PyllsTheme.heavy(28))
                .foregroundStyle(PyllsTheme.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            Button(fun.challengeDone ? "Done today! ⭐" : "I did it!") { fun.finishChallenge() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(fun.challengeDone)
            Text("A new one comes tomorrow. No screen needed!").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PyllsTheme.cream.ignoresSafeArea())
        .navigationTitle("Boredom Buster")
    }
}

// MARK: - Chores (kid side)

struct KidChoresView: View {
    @ObservedObject private var fun = KidFunStore.shared

    var body: some View {
        List {
            ForEach(fun.data.chores) { chore in
                HStack {
                    VStack(alignment: .leading) {
                        Text(chore.title).font(.headline)
                        Text("+\(chore.minutes) min").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    switch chore.state {
                    case "todo": Button("I did it!") { fun.markChoreDone(chore.id) }.buttonStyle(.borderedProminent)
                    case "done": Text("Waiting for a grown-up").font(.caption).foregroundStyle(.orange)
                    case "approved": Text("Minutes added!").font(.caption).foregroundStyle(.green)
                    default: Text("Not this time").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Chores")
    }
}

// MARK: - Wind-down (generated calm sounds + breathing)

final class CalmSound {
    static let shared = CalmSound()
    private var engine: AVAudioEngine?
    private(set) var current = "off"

    func play(_ kind: String) {
        stop()
        current = kind
        guard kind == "rain" || kind == "waves" else { return }
        let engine = AVAudioEngine()
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate > 0 ? engine.outputNode.outputFormat(forBus: 0).sampleRate : 44_100
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }
        let noise = NoiseState(waves: kind == "waves", sampleRate: rate)
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, bufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            for frame in 0..<Int(frameCount) {
                let v = noise.next()
                for b in buffers { b.mData?.assumingMemoryBound(to: Float.self)[frame] = v }
            }
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.6
#if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
#endif
        do {
            try engine.start()
            self.engine = engine
        } catch {
            current = "off"
        }
    }

    func stop() {
        engine?.stop()
        engine = nil
        current = "off"
    }
}

/// Filtered noise: "rain" is softened white noise; "waves" is deeper noise swelling every ~8 s.
final class NoiseState {
    private var seed: UInt32 = 0x1234_5678
    private var low: Float = 0
    private var low2: Float = 0
    private var t: Double = 0
    private let waves: Bool
    private let dt: Double

    init(waves: Bool, sampleRate: Double) {
        self.waves = waves
        dt = 1 / sampleRate
    }

    func next() -> Float {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        let white = Float(seed >> 8) / Float(1 << 24) * 2 - 1
        if waves {
            low += 0.02 * (white - low)
            low2 += 0.05 * (low - low2)
            t += dt
            let swell = Float(0.25 + 0.75 * pow(sin(.pi * t / 8), 2))
            return low2 * 6 * swell * 0.5
        } else {
            low += 0.35 * (white - low)
            return (low * 0.5 + white * 0.08) * 0.5
        }
    }
}

struct WindDownView: View {
    enum Mode { case chosen, downtime, paused }
    let mode: Mode
    var onGrownUps: (() -> Void)? = nil
    @State private var breatheIn = false
    @State private var sound = "off"

    private var title: String {
        switch mode {
        case .chosen: return "WIND DOWN"
        case .downtime: return "TIME TO REST"
        case .paused: return "TAKING A BREAK"
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.12, green: 0.14, blue: 0.32), Color(red: 0.28, green: 0.22, blue: 0.48)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 26) {
                MoonShape().fill(Color(red: 1, green: 0.93, blue: 0.7)).frame(width: 60, height: 60)
                Text(title).font(PyllsTheme.heavy(30)).foregroundStyle(Color.white)
                if mode == .paused {
                    Text("A grown-up paused Pylls for now.").foregroundStyle(Color.white.opacity(0.8))
                } else if mode == .downtime {
                    Text("Pylls is resting until downtime ends.").foregroundStyle(Color.white.opacity(0.8))
                }
                ZStack {
                    Circle().fill(Color.white.opacity(0.12)).frame(width: 230, height: 230)
                    Circle()
                        .fill(RadialGradient(colors: [Color(red: 0.6, green: 0.75, blue: 1), Color(red: 0.45, green: 0.4, blue: 0.9)],
                                             center: .center, startRadius: 4, endRadius: 120))
                        .frame(width: 200, height: 200)
                        .scaleEffect(breatheIn ? 1.0 : 0.55)
                    Text(breatheIn ? "Breathe in…" : "Breathe out…")
                        .font(PyllsTheme.heavy(20))
                        .foregroundStyle(Color.white)
                }
                .onAppear {
                    withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) { breatheIn = true }
                }
                Picker("Sound", selection: $sound) {
                    Text("Quiet").tag("off")
                    Text("Rain").tag("rain")
                    Text("Waves").tag("waves")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                .onChange(of: sound) { CalmSound.shared.play($0) }
                if let onGrownUps {
                    Button("Grown-ups") { onGrownUps() }
                        .foregroundStyle(Color.white.opacity(0.7))
                        .font(.footnote)
                }
            }
            .padding(24)
        }
        .onDisappear { CalmSound.shared.stop() }
        .navigationTitle(mode == .chosen ? "Wind down" : "")
    }
}

/// Full-screen friendly alert from a grown-up ("Time's up" / "Come to dinner").
struct PingOverlay: View {
    let ping: FunPing
    let onOK: () -> Void

    var body: some View {
        ZStack {
            (ping.kind == "dinner" ? Color(red: 0.98, green: 0.6, blue: 0.2) : Color(red: 0.3, green: 0.45, blue: 0.95))
                .ignoresSafeArea()
            VStack(spacing: 22) {
                PyllAvatarView(config: KidFunStore.shared.data.avatar).frame(width: 150, height: 150)
                Text(ping.kind == "dinner" ? "COME TO DINNER!" : "TIME’S UP!")
                    .font(PyllsTheme.heavy(40)).foregroundStyle(Color.white)
                Text(ping.message.isEmpty ? "\(ping.from) is calling you." : ping.message)
                    .font(PyllsTheme.heavy(22)).foregroundStyle(Color.white.opacity(0.95))
                    .multilineTextAlignment(.center)
                Button { onOK() } label: {
                    Text("OK, COMING!").font(PyllsTheme.heavy(22)).padding(.horizontal, 30).padding(.vertical, 14)
                        .background(Color.white, in: Capsule())
                        .foregroundStyle(PyllsTheme.ink)
                }
                .buttonStyle(.plain)
            }
            .padding(30)
        }
    }
}

/// Wind-down lock (downtime schedule or pause) and pings, over every Home layout.
struct KidFunOverlay: View {
    @ObservedObject private var fun = KidFunStore.shared
    let onGrownUps: () -> Void

    var body: some View {
        ZStack {
            if fun.isLocked || DebugLaunch.startScreen == "winddown-lock" {
                WindDownView(mode: fun.isPaused ? .paused : .downtime, onGrownUps: onGrownUps)
                    .transition(.opacity)
            }
            if let ping = fun.data.ping {
                PingOverlay(ping: ping) { fun.dismissPing() }
                    .transition(.opacity)
            }
        }
    }
}
