import SwiftUI

// Pylls 1.2 holiday extras. Everything here is stored on this device only, and the
// kid-facing pieces show only while the holiday theme is active.

enum HolidayKeys {
    static let giftMode = "pylls.gift-mode.v1"
    static let tourSeen = "pylls.parent-tour-seen.v1"
    static let readingGoal = "pylls.winter-reading-goal.v1"
}

// MARK: - Store

struct TreeDecoration: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: String      // "ornament", "star", "lights"
    var colorIndex: Int
    var x: Double         // 0...1 across the tree area
    var y: Double         // 0...1 down the tree area
}

struct SantaLetter: Codable, Equatable {
    var name = ""
    var goodAt = ""
    var wish = ""
    var isEmpty: Bool {
        name.trimmingCharacters(in: .whitespaces).isEmpty
            && goodAt.trimmingCharacters(in: .whitespaces).isEmpty
            && wish.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

struct WishItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    /// Optional link the tween adds (e.g. a toy's page). Opens inside Pylls.
    var link: String? = nil

    var linkURL: URL? {
        guard var raw = link?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if !raw.lowercased().hasPrefix("http://") && !raw.lowercased().hasPrefix("https://") { raw = "https://" + raw }
        guard let url = URL(string: raw), url.host?.contains(".") == true else { return nil }
        return url
    }
}

struct HolidayData: Codable, Equatable {
    var decorations: [TreeDecoration] = []
    var letter = SantaLetter()
    var wishes: [WishItem] = []
    var winterBooks: [String] = []
    var bestTrivia = 0
    /// A grown-up's own trivia (edited by hand or made with ChatGPT). nil = built-in questions.
    var customTrivia: [TriviaQuestion]? = nil

    var triviaQuestions: [TriviaQuestion] {
        let custom = (customTrivia ?? []).filter { !$0.question.isEmpty && $0.answers.count >= 2 }
        return custom.isEmpty ? HolidayTrivia.questions : custom
    }
}

@MainActor
final class HolidayStore: ObservableObject {
    static let shared = HolidayStore()
    private static let key = "pylls.holiday-data.v1"

    @Published var data: HolidayData {
        didSet { save() }
    }

    private init() {
        if let raw = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(HolidayData.self, from: raw) {
            data = decoded
        } else {
            data = HolidayData()
        }
        if DebugLaunch.holidaySample {
            data.decorations = [
                TreeDecoration(kind: "star", colorIndex: 2, x: 0.50, y: 0.08),
                TreeDecoration(kind: "ornament", colorIndex: 0, x: 0.42, y: 0.35),
                TreeDecoration(kind: "ornament", colorIndex: 1, x: 0.60, y: 0.48),
                TreeDecoration(kind: "lights", colorIndex: 3, x: 0.35, y: 0.62),
                TreeDecoration(kind: "ornament", colorIndex: 4, x: 0.66, y: 0.74),
                TreeDecoration(kind: "ornament", colorIndex: 2, x: 0.30, y: 0.82)
            ]
            data.wishes = [WishItem(text: "Art set with markers"), WishItem(text: "Soccer ball"), WishItem(text: "A book about space")]
            data.letter = SantaLetter(name: "Maya", goodAt: "helping my little brother", wish: "a puppy plushie")
        }
    }

    private func save() {
        if let raw = try? JSONEncoder().encode(data) {
            UserDefaults.standard.set(raw, forKey: Self.key)
        }
    }

    /// Winter Reading Challenge: each different book opened while the theme is on counts once.
    func recordWinterBook(_ title: String) {
        guard HolidayTheme.isActiveNow else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !data.winterBooks.contains(trimmed) else { return }
        data.winterBooks.append(trimmed)
    }
}

// MARK: - Countdown chip

enum ChristmasCountdown {
    /// Sleeps (nights) until Christmas on Dec 1–24, using the device's calendar; nil otherwise.
    static func sleeps(from date: Date = Date(), calendar: Calendar = .current) -> Int? {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        guard c.month == 12, let day = c.day, day >= 1, day <= 24, let year = c.year else { return nil }
        let today = calendar.startOfDay(for: date)
        guard let christmas = calendar.date(from: DateComponents(year: year, month: 12, day: 25)) else { return nil }
        return calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: christmas)).day
    }

    static func text(_ sleeps: Int) -> String {
        sleeps == 1 ? "1 SLEEP TILL CHRISTMAS" : "\(sleeps) SLEEPS TILL CHRISTMAS"
    }
}

struct HolidayCountdownChip: View {
    @AppStorage(HolidayTheme.modeKey) private var mode = "auto"

    var body: some View {
        TimelineView(.everyMinute) { context in
            if HolidayTheme.isActive(mode: mode), let sleeps = ChristmasCountdown.sleeps(from: context.date) {
                HStack(spacing: 6) {
                    Image(systemName: "moon.stars.fill")
                    Text(ChristmasCountdown.text(sleeps))
                }
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color(red: 0.78, green: 0.12, blue: 0.16), in: Capsule())
                .padding(.top, 4)
                .accessibilityLabel("\(sleeps) sleeps till Christmas")
            }
        }
    }
}

// MARK: - Shared screen frame

struct HolidayScreen<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(PyllsTheme.band)
                            .frame(width: 52, height: 52)
                            .background(Color.white, in: Circle())
                            .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                    Spacer()
                }
                OutlinedText(title, size: 36)
                content()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .background(HolidayTheme.festiveGradient.ignoresSafeArea())
#if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
#endif
    }
}

/// A big festive button used for the holiday activities on Home.
struct HolidayActivityButton: View {
    let title: String
    let symbol: String
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .bold))
            Text(title.uppercased())
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: color.opacity(0.3), radius: 5, y: 3)
        .contentShape(Rectangle())
    }
}

private let festiveColors: [Color] = [
    Color(red: 0.86, green: 0.14, blue: 0.18), Color(red: 0.98, green: 0.76, blue: 0.10),
    Color(red: 0.18, green: 0.55, blue: 0.88), Color(red: 0.62, green: 0.32, blue: 0.86),
    Color(red: 0.96, green: 0.45, blue: 0.20), Color(red: 0.95, green: 0.40, blue: 0.65)
]

private func festiveColor(_ index: Int) -> Color { festiveColors[abs(index) % festiveColors.count] }

/// A simple tree drawn with shapes.
struct ChristmasTreeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height
        let tiers: [(top: CGFloat, bottom: CGFloat, half: CGFloat)] = [(0.04, 0.38, 0.22), (0.22, 0.62, 0.34), (0.44, 0.86, 0.46)]
        for t in tiers {
            p.move(to: CGPoint(x: rect.minX + w * 0.5, y: rect.minY + h * t.top))
            p.addLine(to: CGPoint(x: rect.minX + w * (0.5 + t.half), y: rect.minY + h * t.bottom))
            p.addLine(to: CGPoint(x: rect.minX + w * (0.5 - t.half), y: rect.minY + h * t.bottom))
            p.closeSubpath()
        }
        return p
    }
}

struct ChristmasTreeView: View {
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Rectangle()
                    .fill(Color(red: 0.45, green: 0.28, blue: 0.15))
                    .frame(width: geo.size.width * 0.14, height: geo.size.height * 0.14)
                    .position(x: geo.size.width * 0.5, y: geo.size.height * 0.92)
                ChristmasTreeShape()
                    .fill(LinearGradient(colors: [Color(red: 0.16, green: 0.60, blue: 0.30), Color(red: 0.06, green: 0.40, blue: 0.20)],
                                         startPoint: .top, endPoint: .bottom))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Little Kids: Ornaments counting (shown in Learn while the theme is on)

struct OrnamentsCountingView: View {
    @State private var lit: [Int] = []
    private static let spots: [CGPoint] = [
        CGPoint(x: 0.50, y: 0.20), CGPoint(x: 0.40, y: 0.32), CGPoint(x: 0.60, y: 0.33),
        CGPoint(x: 0.32, y: 0.52), CGPoint(x: 0.50, y: 0.48), CGPoint(x: 0.68, y: 0.53),
        CGPoint(x: 0.22, y: 0.78), CGPoint(x: 0.40, y: 0.72), CGPoint(x: 0.60, y: 0.73), CGPoint(x: 0.78, y: 0.79)
    ]

    var body: some View {
        HolidayScreen(title: "Ornaments") {
            Text(lit.count == 10 ? "10! GREAT COUNTING!" : "COUNT: \(lit.count)")
                .font(PyllsTheme.heavy(28))
                .foregroundStyle(PyllsTheme.ink)
            GeometryReader { geo in
                ZStack {
                    ChristmasTreeView()
                    ForEach(0..<10, id: \.self) { index in
                        let isLit = lit.contains(index)
                        Button {
                            tap(index)
                        } label: {
                            Circle()
                                .fill(isLit ? festiveColor(index) : Color.white.opacity(0.85))
                                .overlay(Circle().stroke(Color.white, lineWidth: 3))
                                .overlay {
                                    if let n = lit.firstIndex(of: index) {
                                        Text("\(n + 1)")
                                            .font(.system(size: 20, weight: .black, design: .rounded))
                                            .foregroundStyle(Color.white)
                                    }
                                }
                                .frame(width: 50, height: 50)
                                .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
                        }
                        .buttonStyle(.plain)
                        .position(x: geo.size.width * Self.spots[index].x, y: geo.size.height * Self.spots[index].y)
                        .accessibilityLabel(isLit ? "Ornament counted" : "Ornament")
                    }
                }
            }
            .frame(height: 440)
            Button("START OVER") { lit = [] }
                .font(PyllsTheme.heavy(18))
                .foregroundStyle(PyllsTheme.band)
                .padding(.horizontal, 20).padding(.vertical, 10)
                .background(Color.white, in: Capsule())
                .buttonStyle(.plain)
        }
    }

    private func tap(_ index: Int) {
        guard !lit.contains(index) else { return }
        lit.append(index)
        let count = lit.count
        LearnSpeaker.shared.say(count == 10 ? "10! Great counting!" : "\(count)")
    }
}

// MARK: - Kids: Decorate the Tree

struct DecorateTreeView: View {
    @ObservedObject private var store = HolidayStore.shared
    @State private var nextColor = 0

    var body: some View {
        HolidayScreen(title: "Decorate the Tree") {
            Text("Tap a decoration to add it, then drag it onto the tree.")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(PyllsTheme.ink)
                .multilineTextAlignment(.center)
            HStack(spacing: 14) {
                paletteButton(kind: "ornament", symbol: "circle.fill", label: "Ornament")
                paletteButton(kind: "star", symbol: "star.fill", label: "Star")
                paletteButton(kind: "lights", symbol: "sparkles", label: "Lights")
                Button {
                    store.data.decorations.removeAll()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(PyllsTheme.band)
                        .frame(width: 58, height: 58)
                        .background(Color.white, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Take everything off the tree")
            }
            GeometryReader { geo in
                ZStack {
                    ChristmasTreeView()
                    ForEach(store.data.decorations) { item in
                        DecorationView(item: item)
                            .gesture(
                                DragGesture(coordinateSpace: .named("tree"))
                                    .onChanged { value in move(item.id, to: value.location, in: geo.size) }
                            )
                            .position(x: geo.size.width * item.x, y: geo.size.height * item.y)
                    }
                }
            }
            .frame(height: 460)
            .coordinateSpace(name: "tree")
        }
    }

    private func paletteButton(kind: String, symbol: String, label: String) -> some View {
        Button {
            let color = nextColor
            nextColor += 1
            let x = 0.3 + Double((color * 37) % 40) / 100.0
            store.data.decorations.append(TreeDecoration(kind: kind, colorIndex: color,
                                                         x: kind == "star" ? 0.5 : x,
                                                         y: kind == "star" ? 0.05 : 0.55))
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(kind == "star" ? Color.yellow : festiveColor(nextColor))
                .frame(width: 58, height: 58)
                .background(Color.white, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add \(label)")
    }

    private func move(_ id: UUID, to location: CGPoint, in size: CGSize) {
        guard size.width > 0, size.height > 0,
              let index = store.data.decorations.firstIndex(where: { $0.id == id }) else { return }
        store.data.decorations[index].x = min(max(Double(location.x / size.width), 0.02), 0.98)
        store.data.decorations[index].y = min(max(Double(location.y / size.height), 0.02), 0.98)
    }
}

private struct DecorationView: View {
    let item: TreeDecoration

    var body: some View {
        switch item.kind {
        case "star":
            Image(systemName: "star.fill")
                .font(.system(size: 46, weight: .bold))
                .foregroundStyle(Color.yellow)
                .shadow(color: .orange.opacity(0.6), radius: 4)
                .frame(width: 60, height: 60)
                .contentShape(Rectangle())
        case "lights":
            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { i in
                    Circle().fill(festiveColor(item.colorIndex + i)).frame(width: 10, height: 10)
                }
            }
            .padding(8)
            .contentShape(Rectangle())
        default:
            Circle()
                .fill(festiveColor(item.colorIndex))
                .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 2))
                .frame(width: 34, height: 34)
                .padding(6)
                .contentShape(Rectangle())
        }
    }
}

// MARK: - Kids: Holiday sticker pack (on My Stars)

struct HolidayStickerPack: View {
    let stars: Int
    private static let stickers: [(emoji: String, name: String, needs: Int)] = [
        ("⛄️", "Snowman", 2), ("🍪", "Gingerbread", 4), ("🦌", "Reindeer", 6), ("🎁", "Present", 8)
    ]

    var body: some View {
        VStack(spacing: 10) {
            Text("HOLIDAY STICKERS")
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(red: 0.78, green: 0.12, blue: 0.16))
            HStack(spacing: 10) {
                ForEach(0..<Self.stickers.count, id: \.self) { i in
                    let sticker = Self.stickers[i]
                    let earned = stars >= sticker.needs
                    VStack(spacing: 4) {
                        Text(sticker.emoji)
                            .font(.system(size: 40))
                            .opacity(earned ? 1 : 0.25)
                        Text(earned ? sticker.name.uppercased() : "\(sticker.needs) ★")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(PyllsTheme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(earned ? "\(sticker.name) sticker earned" : "\(sticker.name) sticker at \(sticker.needs) stars")
                }
            }
        }
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Kids: Letter to Santa

struct LetterToSantaView: View {
    @ObservedObject private var store = HolidayStore.shared

    var body: some View {
        HolidayScreen(title: "Letter to Santa") {
            VStack(alignment: .leading, spacing: 14) {
                Text("Dear Santa,")
                    .font(PyllsTheme.heavy(26))
                    .foregroundStyle(PyllsTheme.ink)
                line("My name is", text: $store.data.letter.name, placeholder: "your name")
                line("This year I was good at", text: $store.data.letter.goodAt, placeholder: "something you did")
                line("I’d love", text: $store.data.letter.wish, placeholder: "a wish")
                Text("Love, \(store.data.letter.name.isEmpty ? "me" : store.data.letter.name)")
                    .font(PyllsTheme.heavy(20))
                    .foregroundStyle(PyllsTheme.ink)
                Text("Saved on this device. A grown-up can read it in the Grown-ups area.")
                    .font(.footnote)
                    .foregroundStyle(Color(white: 0.4))
            }
            .padding(18)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private func line(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(PyllsTheme.ink)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 18, weight: .medium, design: .rounded))
                .autocorrectionDisabled()
        }
    }
}

// MARK: - Tweens: Wish List

struct WishListView: View {
    @ObservedObject private var store = HolidayStore.shared
    @ObservedObject private var rules = KidRulesStore.shared
    @State private var newItem = ""
    @State private var newLink = ""
    @State private var linkMessage: String?
    @State private var openLink: BrowserDestination?

    private var canAdd: Bool { !newItem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HolidayScreen(title: "Wish List") {
            VStack(spacing: 8) {
                TextField("Add something you’d love", text: $newItem)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                if canAdd {
                    TextField("Add a link (optional)", text: $newLink)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
#if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
#endif
                        .onSubmit(add)
                }
                if let linkMessage {
                    Text(linkMessage).font(.footnote).foregroundStyle(.red)
                }
                Button("Add", action: add)
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .disabled(!canAdd)
            }
            VStack(spacing: 8) {
                ForEach(store.data.wishes) { wish in
                    HStack {
                        Image(systemName: "gift.fill").foregroundStyle(Color(red: 0.78, green: 0.12, blue: 0.16))
                        Text(wish.text)
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(PyllsTheme.ink)
                        Spacer()
                        if let url = wish.linkURL {
                            Button {
                                openLink = BrowserDestination(url: url)
                            } label: {
                                Image(systemName: "link.circle.fill")
                                    .font(.system(size: 22))
                                    .foregroundStyle(PyllsTheme.lockBlue)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Open the link for \(wish.text)")
                        }
                        Button {
                            store.data.wishes.removeAll { $0.id == wish.id }
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Color(white: 0.6))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(wish.text)")
                    }
                    .padding(12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
        .sheet(item: $openLink) { destination in
            if let domains = rules.allowedDomains(for: .tweens) {
                FilteredBrowserView(url: destination.url, allowedDomains: domains, group: .tweens)
            } else {
                PyllsBrowserSheet(url: destination.url)
            }
        }
    }

    private func add() {
        let text = newItem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let rawLink = newLink.trimmingCharacters(in: .whitespacesAndNewlines)
        var item = WishItem(text: String(text.prefix(80)), link: rawLink.isEmpty ? nil : String(rawLink.prefix(500)))
        if !rawLink.isEmpty && item.linkURL == nil {
            linkMessage = "That link doesn’t look right. Check it, or leave it empty."
            return
        }
        if rawLink.isEmpty { item.link = nil }
        linkMessage = nil
        store.data.wishes.append(item)
        newItem = ""
        newLink = ""
    }
}

// MARK: - Tweens: Winter Reading Challenge

struct WinterReadingCard: View {
    @ObservedObject private var store = HolidayStore.shared
    @ObservedObject private var rules = KidRulesStore.shared
    @AppStorage(HolidayKeys.readingGoal) private var goal = 5

    var body: some View {
        let count = store.data.winterBooks.count
        let target = max(1, goal)
        HStack(spacing: 12) {
            Image(systemName: "snowflake")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(count >= target ? Color(red: 0.25, green: 0.65, blue: 0.95) : Color(white: 0.7))
                .frame(width: 48, height: 48)
                .background(Color.white, in: Circle())
                .overlay(Circle().stroke(count >= target ? Color(red: 0.25, green: 0.65, blue: 0.95) : .clear, lineWidth: 3))
            VStack(alignment: .leading, spacing: 3) {
                Text("WINTER READING CHALLENGE")
                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                    .foregroundStyle(PyllsTheme.lockBlue)
                Text(count >= target ? "Snowflake badge earned! \(count) books" : "\(min(count, target)) of \(target) books by Jan 1")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(PyllsTheme.ink)
                Text("Reading streak: \(rules.readingStreak) day\(rules.readingStreak == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(Color(white: 0.4))
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Tweens: Holiday trivia (bundled, offline)

struct TriviaQuestion: Codable, Identifiable, Equatable {
    var id = UUID()
    var question: String
    var answers: [String]
    var correct: Int
}

enum HolidayTrivia {
    static let questions: [TriviaQuestion] = [
        .init(question: "Which reindeer has a red, glowing nose?", answers: ["Dasher", "Rudolph", "Comet", "Blitzen"], correct: 1),
        .init(question: "In the song, what did my true love give me on the first day of Christmas?", answers: ["Two turtle doves", "A partridge in a pear tree", "Five gold rings", "Three French hens"], correct: 1),
        .init(question: "What are the three colors most linked with Christmas?", answers: ["Red, green, gold", "Blue, pink, orange", "Purple, black, white", "Brown, gray, yellow"], correct: 0),
        .init(question: "Which country first gave the tradition of the Christmas tree to much of the world?", answers: ["Germany", "Brazil", "Japan", "Egypt"], correct: 0),
        .init(question: "Where does Santa live, in most stories?", answers: ["The South Pole", "The North Pole", "The Moon", "Hawaii"], correct: 1),
        .init(question: "What is the snowman's name in Disney's Frozen?", answers: ["Sven", "Olaf", "Kristoff", "Frosty"], correct: 1),
        .init(question: "How many points does a typical snowflake have?", answers: ["4", "5", "6", "8"], correct: 2),
        .init(question: "Who wrote 'A Christmas Carol'?", answers: ["Charles Dickens", "Roald Dahl", "Dr. Seuss", "Mark Twain"], correct: 0),
        .init(question: "In 'A Christmas Carol', what is the grumpy main character's name?", answers: ["Ebenezer Scrooge", "Tiny Tim", "Jacob Marley", "Bob Cratchit"], correct: 0),
        .init(question: "Which green character tried to steal Christmas?", answers: ["Shrek", "The Grinch", "Kermit", "Yoda"], correct: 1),
        .init(question: "What do people traditionally hang by the fireplace for Santa to fill?", answers: ["Hats", "Stockings", "Mittens", "Scarves"], correct: 1),
        .init(question: "Hanukkah is celebrated for how many nights?", answers: ["Three", "Five", "Eight", "Twelve"], correct: 2),
        .init(question: "What is the name of the candle holder used during Hanukkah?", answers: ["Menorah", "Kinara", "Lantern", "Chalice"], correct: 0),
        .init(question: "Kwanzaa lasts for how many days?", answers: ["Two", "Five", "Seven", "Ten"], correct: 2),
        .init(question: "What is the shortest day of the year in the Northern Hemisphere called?", answers: ["Summer solstice", "Winter solstice", "Spring equinox", "Leap day"], correct: 1),
        .init(question: "Gingerbread gets its spicy flavor mostly from which spice?", answers: ["Ginger", "Pepper", "Cumin", "Saffron"], correct: 0),
        .init(question: "Which plant has red and green leaves and is popular in December?", answers: ["Cactus", "Poinsettia", "Sunflower", "Tulip"], correct: 1),
        .init(question: "In the poem 'Twas the Night Before Christmas', how many reindeer pull the sleigh?", answers: ["Six", "Eight", "Ten", "Twelve"], correct: 1),
        .init(question: "What is frozen rain that falls as little ice pellets called?", answers: ["Sleet", "Fog", "Dew", "Mist"], correct: 0),
        .init(question: "New Year's Day is on which date?", answers: ["December 31", "January 1", "January 6", "February 1"], correct: 1)
    ]
}

struct HolidayTriviaView: View {
    @ObservedObject private var store = HolidayStore.shared
    @State private var index = 0
    @State private var score = 0
    @State private var picked: Int?

    private var questions: [TriviaQuestion] { store.data.triviaQuestions }

    var body: some View {
        HolidayScreen(title: "Holiday Trivia") {
            if index >= questions.count {
                VStack(spacing: 12) {
                    Text("You got \(score) of \(questions.count)!")
                        .font(PyllsTheme.heavy(28))
                        .foregroundStyle(PyllsTheme.ink)
                    Text("Best score: \(max(store.data.bestTrivia, score))")
                        .font(.headline)
                        .foregroundStyle(PyllsTheme.lockBlue)
                    Button("Play again") {
                        index = 0; score = 0; picked = nil
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                let q = questions[index]
                Text("Question \(index + 1) of \(questions.count) · Score \(score)")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(PyllsTheme.lockBlue)
                Text(q.question)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(PyllsTheme.ink)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                VStack(spacing: 10) {
                    ForEach(0..<q.answers.count, id: \.self) { i in
                        Button {
                            choose(i, correct: q.correct)
                        } label: {
                            Text(q.answers[i])
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .foregroundStyle(picked == nil ? PyllsTheme.ink : Color.white)
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .background(answerColor(i, correct: q.correct), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(picked != nil)
                    }
                }
                if picked != nil {
                    Button(index + 1 < questions.count ? "Next question" : "See my score") {
                        picked = nil
                        index += 1
                        if index >= questions.count, score > store.data.bestTrivia {
                            store.data.bestTrivia = score
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func choose(_ i: Int, correct: Int) {
        picked = i
        if i == correct { score += 1 }
    }

    private func answerColor(_ i: Int, correct: Int) -> Color {
        guard let picked else { return Color.white }
        if i == correct { return Color(red: 0.25, green: 0.65, blue: 0.35) }
        if i == picked { return Color(red: 0.86, green: 0.25, blue: 0.25) }
        return Color(white: 0.75)
    }
}

// MARK: - Holiday rows on Home

struct KidsHolidayRow: View {
    var body: some View {
        HStack(spacing: 12) {
            NavigationLink { DecorateTreeView() } label: {
                HolidayActivityButton(title: "Decorate the Tree", symbol: "tree.fill", color: Color(red: 0.10, green: 0.50, blue: 0.25))
            }
            .buttonStyle(.plain)
            NavigationLink { LetterToSantaView() } label: {
                HolidayActivityButton(title: "Letter to Santa", symbol: "envelope.fill", color: Color(red: 0.78, green: 0.12, blue: 0.16))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: 520)
    }
}

struct TweensHolidaySection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("HOLIDAY")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Color(red: 0.78, green: 0.12, blue: 0.16))
            HStack(spacing: 10) {
                NavigationLink { WishListView() } label: {
                    HolidayActivityButton(title: "Wish List", symbol: "gift.fill", color: Color(red: 0.78, green: 0.12, blue: 0.16))
                }
                .buttonStyle(.plain)
                NavigationLink { HolidayTriviaView() } label: {
                    HolidayActivityButton(title: "Trivia", symbol: "questionmark.circle.fill", color: Color(red: 0.10, green: 0.50, blue: 0.25))
                }
                .buttonStyle(.plain)
            }
            WinterReadingCard()
        }
    }
}

// MARK: - Gift mode (Christmas morning)

struct GiftModeView: View {
    let childName: String
    let onFinish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var opened = DebugLaunch.screenshotGiftOpened
    @State private var wiggle = false

    var body: some View {
        ZStack {
            HolidayTheme.festiveGradient.ignoresSafeArea()
            if opened {
                if !reduceMotion {
                    ConfettiView().ignoresSafeArea().allowsHitTesting(false)
                }
                VStack(spacing: 22) {
                    PyllLogo().frame(width: 150, height: 90)
                    Text("This is your new Pylls!")
                        .font(PyllsTheme.heavy(34))
                        .foregroundStyle(PyllsTheme.ink)
                        .multilineTextAlignment(.center)
                    let name = childName.trimmingCharacters(in: .whitespacesAndNewlines)
                    Text(name.isEmpty ? "Merry Christmas!" : "Merry Christmas, \(name)!")
                        .font(PyllsTheme.heavy(26))
                        .foregroundStyle(Color(red: 0.78, green: 0.12, blue: 0.16))
                        .multilineTextAlignment(.center)
                    Button(action: onFinish) {
                        Text("LET’S GO!")
                            .font(PyllsTheme.heavy(24))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 36).padding(.vertical, 16)
                            .background(PyllsTheme.band, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(24)
                .transition(.scale.combined(with: .opacity))
            } else {
                VStack(spacing: 26) {
                    Text("A present for you!")
                        .font(PyllsTheme.heavy(34))
                        .foregroundStyle(PyllsTheme.ink)
                    Button(action: unwrap) {
                        PresentView()
                            .frame(width: 220, height: 220)
                            .rotationEffect(.degrees(wiggle ? 4 : -4))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Wrapped present")
                    .accessibilityHint("Tap to unwrap")
                    Text("TAP TO UNWRAP")
                        .font(PyllsTheme.heavy(20))
                        .foregroundStyle(PyllsTheme.band)
                }
                .transition(.opacity)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { wiggle = true }
        }
    }

    private func unwrap() {
        LearnSpeaker.shared.say("Merry Christmas!")
        if reduceMotion {
            opened = true
        } else {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { opened = true }
        }
    }
}

private struct PresentView: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color(red: 0.86, green: 0.14, blue: 0.18))
                    .frame(width: w * 0.86, height: h * 0.62)
                    .position(x: w * 0.5, y: h * 0.62)
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(red: 0.72, green: 0.06, blue: 0.10))
                    .frame(width: w * 0.96, height: h * 0.18)
                    .position(x: w * 0.5, y: h * 0.32)
                Rectangle()
                    .fill(Color(red: 0.98, green: 0.80, blue: 0.20))
                    .frame(width: w * 0.14, height: h * 0.80)
                    .position(x: w * 0.5, y: h * 0.53)
                Circle()
                    .fill(Color(red: 0.98, green: 0.80, blue: 0.20))
                    .frame(width: w * 0.2, height: w * 0.2)
                    .position(x: w * 0.4, y: h * 0.17)
                Circle()
                    .fill(Color(red: 0.98, green: 0.80, blue: 0.20))
                    .frame(width: w * 0.2, height: w * 0.2)
                    .position(x: w * 0.6, y: h * 0.17)
            }
            .shadow(color: .black.opacity(0.2), radius: 8, y: 5)
        }
    }
}

/// Falling confetti drawn with Canvas (only used when Reduce Motion is off).
struct ConfettiView: View {
    @State private var start = Date()
    private static let count = 70

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSince(start)
                for i in 0..<Self.count {
                    let seed = Double(i)
                    let r1 = fract(sin(seed * 12.9898) * 43758.5453)
                    let r2 = fract(sin(seed * 78.233) * 12345.6789)
                    let speed = 90.0 + r2 * 140.0
                    let y = -20 + t * speed - r1 * 200
                    guard y < Double(size.height) + 20 else { continue }
                    let x = r1 * Double(size.width) + sin(t * 2 + seed) * 18
                    let rect = CGRect(x: x, y: y, width: 8, height: 12)
                    context.fill(Path(rect), with: .color(festiveColor(i)))
                }
            }
        }
    }

    private func fract(_ value: Double) -> Double { value - floor(value) }
}

// MARK: - First-run parent tour (after the Parent PIN is created)

struct ParentTourView: View {
    let onDone: () -> Void
    @State private var page = 0

    private static let cards: [(symbol: String, title: String, text: String)] = [
        ("lock.fill", "The Grown-ups lock", "The blue lock button on Home opens this area. Only your Parent PIN (or Face ID / Touch ID) gets in."),
        ("plus.app.fill", "Add apps, books, and games", "In Grown-ups, use Add to put apps, PDF books, websites, and games on each age group’s Home."),
        ("hourglass", "Time limits and bedtime", "Set a daily screen-time limit and quiet hours for each age group. Pylls shows a countdown and a sleep screen.")
    ]

    var body: some View {
        let card = Self.cards[page]
        VStack(spacing: 22) {
            HStack {
                Spacer()
                Button("Skip", action: onDone)
            }
            Spacer()
            Image(systemName: card.symbol)
                .font(.system(size: 64, weight: .bold))
                .foregroundStyle(PyllsTheme.band)
            Text(card.title)
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text(card.text)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                ForEach(0..<Self.cards.count, id: \.self) { i in
                    Circle()
                        .fill(i == page ? PyllsTheme.band : Color.gray.opacity(0.35))
                        .frame(width: 8, height: 8)
                }
            }
            Spacer()
            Button {
                if page + 1 < Self.cards.count { page += 1 } else { onDone() }
            } label: {
                Text(page + 1 < Self.cards.count ? "Next" : "Get started")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(24)
        .frame(maxWidth: 520)
    }
}

// MARK: - Grown-ups sections

struct GrownUpsHolidaySections: View {
    @ObservedObject private var store = HolidayStore.shared
    @AppStorage(HolidayKeys.giftMode) private var giftMode = false
    @AppStorage(HolidayKeys.readingGoal) private var readingGoal = 5
    @AppStorage(HolidayTheme.modeKey) private var holidayMode = "auto"

    var body: some View {
        // Gift mode, the wish list, and the Santa letter show only while the holiday theme is on.
        if HolidayTheme.isActive(mode: holidayMode) {
            sections
        }
    }

    @ViewBuilder
    private var sections: some View {
        Section {
            NavigationLink("Edit trivia questions") { TriviaEditorView() }
        } header: {
            Text("Holiday Trivia (Tweens)")
        } footer: {
            Text(store.data.customTrivia == nil ? "Using Pylls’ 20 built-in questions." : "Using your \(store.data.triviaQuestions.count) questions.")
        }

        Section {
            Toggle("Gift mode", isOn: $giftMode)
            Stepper("Winter reading goal: \(readingGoal) book\(readingGoal == 1 ? "" : "s")", value: $readingGoal, in: 1...30)
        } header: {
            Text("Christmas")
        } footer: {
            Text("Gift mode: the next time Pylls opens, your child unwraps a present and sees “This is your new Pylls!” It plays once, then turns itself off. The winter reading goal is for Tweens: different books opened while the holiday theme is on count toward it (\(store.data.winterBooks.count) so far).")
        }
        .id("pylls-christmas")

        if !store.data.wishes.isEmpty {
            Section {
                ForEach(store.data.wishes) { wish in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Label(wish.text, systemImage: "gift.fill")
                            if let url = wish.linkURL {
                                Link(url.host ?? url.absoluteString, destination: url)
                                    .font(.caption)
                            }
                        }
                        Spacer()
                        Button("Remove") { store.data.wishes.removeAll { $0.id == wish.id } }
                            .buttonStyle(.bordered)
                    }
                }
            } header: {
                Text("Holiday wish list (\(store.data.wishes.count))")
            } footer: {
                Text("Added by your tween on this device. Links open in your browser; nothing is bought from Pylls.")
            }
        }

        if !store.data.letter.isEmpty {
            Section("Letter to Santa") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Dear Santa,")
                    Text("My name is \(store.data.letter.name).")
                    Text("This year I was good at \(store.data.letter.goodAt).")
                    Text("I’d love \(store.data.letter.wish).")
                }
                .font(.body)
                Button("Clear letter", role: .destructive) { store.data.letter = SantaLetter() }
            }
        }
    }
}


// MARK: - Grown-ups: trivia editor

struct TriviaEditorView: View {
    @ObservedObject private var store = HolidayStore.shared
    @State private var topic = "winter holidays"
    @State private var generating = false
    @State private var message: String?

    private var questions: Binding<[TriviaQuestion]> {
        Binding(
            get: { store.data.customTrivia ?? HolidayTrivia.questions },
            set: { store.data.customTrivia = $0 }
        )
    }

    var body: some View {
        Form {
            Section {
                ForEach(questions) { $item in
                    NavigationLink {
                        TriviaQuestionEditor(item: $item)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.question.isEmpty ? "New question" : item.question).lineLimit(2)
                            if item.answers.indices.contains(item.correct) {
                                Text("Answer: \(item.answers[item.correct])").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    var list = questions.wrappedValue
                    list.remove(atOffsets: offsets)
                    store.data.customTrivia = list
                }
                Button("Add a question") {
                    var list = questions.wrappedValue
                    list.append(TriviaQuestion(question: "", answers: ["", "", "", ""], correct: 0))
                    store.data.customTrivia = list
                }
            } header: {
                Text("Questions (\(questions.wrappedValue.count))")
            } footer: {
                Text("Tap a question to change it or its answers. Swipe to delete.")
            }

            Section {
                if PyllAISettings.isActive {
                    TextField("Topic, e.g. space, dinosaurs, Hanukkah", text: $topic)
                    Button {
                        Task { await generate() }
                    } label: {
                        Label(generating ? "Making questions…" : "Make 10 new questions with ChatGPT", systemImage: "sparkles")
                    }
                    .disabled(generating || topic.trimmingCharacters(in: .whitespaces).isEmpty)
                } else {
                    Text("Turn on Pyll AI with your own OpenAI key (Grown-ups → Pyll AI) to make questions with ChatGPT.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("ChatGPT")
            } footer: {
                Text("New questions replace the list. Check them before your child plays; you can edit any of them.")
            }

            Section {
                Button("Go back to the built-in questions", role: .destructive) {
                    store.data.customTrivia = nil
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Trivia Questions")
    }

    private func generate() async {
        generating = true
        message = nil
        defer { generating = false }
        do {
            let made = try await PyllAI.makeTrivia(topic: topic, count: 10)
            store.data.customTrivia = made
            message = "Made \(made.count) questions about \(topic)."
        } catch PyllAIError.unsafe {
            message = "ChatGPT’s questions didn’t pass the safety check. Try another topic."
        } catch PyllAIError.badKey {
            message = "OpenAI didn’t accept the saved key. Check it in Pyll AI."
        } catch {
            message = "Couldn’t make questions right now. Check the internet connection and try again."
        }
    }
}

private struct TriviaQuestionEditor: View {
    @Binding var item: TriviaQuestion

    var body: some View {
        Form {
            Section("Question") {
                TextField("Question", text: $item.question, axis: .vertical)
            }
            Section {
                ForEach(item.answers.indices, id: \.self) { index in
                    HStack {
                        Button {
                            item.correct = index
                        } label: {
                            Image(systemName: item.correct == index ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(item.correct == index ? Color.green : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Make answer \(index + 1) the right one")
                        TextField("Answer \(index + 1)", text: $item.answers[index])
                    }
                }
            } header: {
                Text("Answers")
            } footer: {
                Text("Tap the circle next to the right answer.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Edit Question")
    }
}
