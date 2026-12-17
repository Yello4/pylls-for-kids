import SwiftUI
import WebKit

// MARK: - Data (stored on this device only, in UserDefaults)

/// Per age group: daily screen-time limit and bedtime (quiet hours).
struct GroupRules: Codable, Equatable {
    /// 0 = no limit.
    var dailyLimitMinutes: Int = 0
    var bedtimeEnabled: Bool = false
    /// Minutes after midnight.
    var bedtimeStart: Int = 20 * 60
    var bedtimeEnd: Int = 7 * 60
}

struct ActivityEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var group: String
    var start: Date
    var seconds: Int? = nil
}

struct KidRequest: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var group: String
    var date: Date
}

struct KidRulesData: Codable, Equatable {
    var rules: [String: GroupRules] = [:]
    var usageDay: String = ""
    var usedSeconds: [String: Int] = [:]
    var extraMinutes: [String: Int] = [:]

    // Tweens
    var homeworkEnabled = false
    var homeworkStart = 15 * 60 + 30
    var homeworkEnd = 18 * 60
    var homeworkWeekdaysOnly = true
    var approvedSitesEnabled = false
    var approvedDomains: [String] = KidRulesData.defaultDomains

    // Kids
    var stars = 0
    var starGoal = 10
    var rewardName = "A special treat"
    var readingDays: [String] = []

    var activity: [ActivityEntry] = []
    var requests: [KidRequest] = []

    static let defaultDomains = ["pbskids.org", "kids.nationalgeographic.com", "sesamestreet.org",
                                 "khanacademy.org", "wikipedia.org", "britannica.com", "apps.apple.com"]
}

enum MinuteOfDay {
    static func now(_ date: Date = Date()) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// True when `minute` is inside start..<end, which may wrap past midnight.
    static func inWindow(_ minute: Int, start: Int, end: Int) -> Bool {
        if start == end { return false }
        return start < end ? (minute >= start && minute < end) : (minute >= start || minute < end)
    }

    static func label(_ minutes: Int) -> String {
        var c = DateComponents()
        c.hour = minutes / 60
        c.minute = minutes % 60
        let date = Calendar.current.date(from: c) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func binding(_ source: Binding<Int>) -> Binding<Date> {
        Binding<Date>(
            get: {
                Calendar.current.date(bySettingHour: source.wrappedValue / 60, minute: source.wrappedValue % 60,
                                      second: 0, of: Date()) ?? Date()
            },
            set: { source.wrappedValue = now($0) }
        )
    }
}

@MainActor
final class KidRulesStore: ObservableObject {
    static let shared = KidRulesStore()

    @Published private(set) var data = KidRulesData()
    private let key = "pylls.kid-rules.v1"
    private var current: (id: UUID, start: Date)?

    private init() {
        if let saved = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode(KidRulesData.self, from: saved) {
            data = decoded
        }
    }

    private func update(_ change: (inout KidRulesData) -> Void) {
        var copy = data
        change(&copy)
        guard copy != data else { return }
        data = copy
        if let encoded = try? JSONEncoder().encode(copy) {
            UserDefaults.standard.set(encoded, forKey: key)
        }
    }

    static func dayString(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: Rules

    func rules(for group: AgeGroup) -> GroupRules { data.rules[group.rawValue] ?? GroupRules() }

    func setRules(_ rules: GroupRules, for group: AgeGroup) {
        update { $0.rules[group.rawValue] = rules }
    }

    func rulesBinding(for group: AgeGroup) -> Binding<GroupRules> {
        Binding(get: { self.rules(for: group) }, set: { self.setRules($0, for: group) })
    }

    func binding<T>(_ path: WritableKeyPath<KidRulesData, T>) -> Binding<T> {
        Binding(get: { self.data[keyPath: path] }, set: { value in self.update { $0[keyPath: path] = value } })
    }

    // MARK: Screen time

    private func rollDayIfNeeded(_ d: inout KidRulesData) {
        let today = Self.dayString()
        if d.usageDay != today {
            d.usageDay = today
            d.usedSeconds = [:]
            d.extraMinutes = [:]
        }
    }

    func addUsage(seconds: Int, for group: AgeGroup) {
        guard rules(for: group).dailyLimitMinutes > 0 else { return }
        update { d in
            rollDayIfNeeded(&d)
            d.usedSeconds[group.rawValue, default: 0] += seconds
        }
    }

    /// Seconds left today, or nil when the group has no limit.
    func remainingSeconds(for group: AgeGroup) -> Int? {
        let limit = rules(for: group).dailyLimitMinutes
        guard limit > 0 else { return nil }
        let today = Self.dayString()
        let used = data.usageDay == today ? (data.usedSeconds[group.rawValue] ?? 0) : 0
        let extra = data.usageDay == today ? (data.extraMinutes[group.rawValue] ?? 0) : 0
        return max(0, (limit + extra) * 60 - used)
    }

    func extend(minutes: Int, for group: AgeGroup) {
        update { d in
            rollDayIfNeeded(&d)
            d.extraMinutes[group.rawValue, default: 0] += minutes
        }
    }

    func resetToday(for group: AgeGroup) {
        update { d in
            rollDayIfNeeded(&d)
            d.usedSeconds[group.rawValue] = 0
            d.extraMinutes[group.rawValue] = 0
        }
    }

    func isBedtime(for group: AgeGroup, at date: Date = Date()) -> Bool {
        let r = rules(for: group)
        return r.bedtimeEnabled && MinuteOfDay.inWindow(MinuteOfDay.now(date), start: r.bedtimeStart, end: r.bedtimeEnd)
    }

    // MARK: Tweens

    func isHomeworkTime(at date: Date = Date()) -> Bool {
        guard data.homeworkEnabled else { return false }
        if data.homeworkWeekdaysOnly {
            let weekday = Calendar.current.component(.weekday, from: date)
            if weekday == 1 || weekday == 7 { return false }
        }
        return MinuteOfDay.inWindow(MinuteOfDay.now(date), start: data.homeworkStart, end: data.homeworkEnd)
    }

    /// Approved domains for the in-app web view, or nil when any site may load.
    func allowedDomains(for group: AgeGroup) -> [String]? {
        guard group == .tweens && data.approvedSitesEnabled else { return nil }
        // Holiday games (e.g. NORAD Tracks Santa) stay reachable while the theme is on.
        return HolidayTheme.isActiveNow ? data.approvedDomains + GameCatalog.holidayDomains : data.approvedDomains
    }

    nonisolated static func isAllowed(host: String?, domains: [String]) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return domains.contains { raw in
            let d = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ./"))
            return !d.isEmpty && (host == d || host.hasSuffix("." + d))
        }
    }

    func addDomain(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let url = URL(string: text.contains("://") ? text : "https://" + text), let host = url.host {
            text = host
        }
        if text.hasPrefix("www.") { text.removeFirst(4) }
        guard text.contains("."), !data.approvedDomains.contains(text) else { return }
        update { $0.approvedDomains.append(text) }
    }

    func removeDomains(at offsets: IndexSet) {
        update { $0.approvedDomains.remove(atOffsets: offsets) }
    }

    // MARK: Kids: stars and reading

    func awardStar() { update { $0.stars += 1 } }
    func removeStar() { update { $0.stars = max(0, $0.stars - 1) } }
    func resetStars() { update { $0.stars = 0 } }

    func recordReading(_ date: Date = Date()) {
        let day = Self.dayString(date)
        guard !data.readingDays.contains(day) else { return }
        update { d in
            d.readingDays.append(day)
            if d.readingDays.count > 400 { d.readingDays.removeFirst(d.readingDays.count - 400) }
        }
    }

    /// Consecutive days with a book opened, ending today (or yesterday, so a streak
    /// isn't shown as broken before today's reading).
    var readingStreak: Int {
        let days = Set(data.readingDays)
        var date = Date()
        if !days.contains(Self.dayString(date)) {
            date = Calendar.current.date(byAdding: .day, value: -1, to: date) ?? date
        }
        var count = 0
        while days.contains(Self.dayString(date)) {
            count += 1
            date = Calendar.current.date(byAdding: .day, value: -1, to: date) ?? date
        }
        return count
    }

    // MARK: Activity log

    func logOpen(_ name: String, group: AgeGroup) {
        endActivity()
        let entry = ActivityEntry(name: name, group: group.rawValue, start: Date())
        current = (entry.id, entry.start)
        update { d in
            d.activity.insert(entry, at: 0)
            if d.activity.count > 300 { d.activity.removeLast(d.activity.count - 300) }
        }
    }

    /// Closes the open entry (called when its web view / reader closes or Pylls comes back).
    func endActivity() {
        guard let current else { return }
        self.current = nil
        let seconds = max(1, Int(Date().timeIntervalSince(current.start)))
        update { d in
            if let i = d.activity.firstIndex(where: { $0.id == current.id }) { d.activity[i].seconds = seconds }
        }
    }

    func clearActivity() { update { $0.activity = [] } }

    // MARK: Requests

    func addRequest(_ text: String, group: AgeGroup) {
        // One pending request per thing is enough.
        guard !data.requests.contains(where: { $0.text == text && $0.group == group.rawValue }) else { return }
        update { $0.requests.insert(KidRequest(text: text, group: group.rawValue, date: Date()), at: 0) }
    }

    func removeRequest(_ request: KidRequest) {
        update { $0.requests.removeAll { $0.id == request.id } }
    }

    func clearRequests() { update { $0.requests = [] } }
}

// MARK: - Kid-facing overlays

/// "12 MIN LEFT" at the top of a launcher when a daily limit is set.
struct TimeLeftChip: View {
    let seconds: Int

    var body: some View {
        let minutes = Int((Double(seconds) / 60).rounded(.up))
        HStack(spacing: 6) {
            Image(systemName: "hourglass")
            Text(minutes <= 1 ? "1 MIN LEFT" : "\(minutes) MIN LEFT")
        }
        .font(.system(size: 14, weight: .heavy, design: .rounded))
        .foregroundStyle(Color.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(minutes <= 5 ? Color.orange : PyllsTheme.band, in: Capsule())
        .padding(.top, 4)
        .accessibilityLabel("\(minutes) minutes of screen time left")
    }
}

struct TimesUpView: View {
    let group: AgeGroup
    @ObservedObject private var rules = KidRulesStore.shared
    @State private var asked = false
    @State private var showingGate = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 1.0, green: 0.78, blue: 0.45), PyllsTheme.cream],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 22) {
                Spacer()
                PyllAnimatedView(mood: .alert)
                    .frame(width: 150, height: 150)
                Text("TIME’S UP!")
                    .font(PyllsTheme.heavy(48))
                    .foregroundStyle(PyllsTheme.ink)
                Text("That’s all the screen time for today.\nAsk a grown-up if you need more.")
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color(white: 0.25))
                    .multilineTextAlignment(.center)
                Button {
                    rules.addRequest("More screen time", group: group)
                    asked = true
                } label: {
                    Label(asked ? "A grown-up has been asked" : "Ask a grown-up",
                          systemImage: asked ? "checkmark.circle.fill" : "hand.raised.fill")
                        .font(PyllsTheme.heavy(20))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 16)
                        .background(asked ? Color.green : PyllsTheme.band, in: Capsule())
                }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    showingGate = true
                } label: {
                    Label("Grown-ups: add time", systemImage: "lock.fill")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(PyllsTheme.lockBlue)
                }
                .buttonStyle(.plain)
                .padding(.bottom, 24)
            }
            .padding(24)
        }
        .sheet(isPresented: $showingGate) {
            AddTimeGateSheet(group: group)
        }
    }
}

/// The parent gate (PIN / Face ID / Touch ID), then a choice of extra minutes.
struct AddTimeGateSheet: View {
    let group: AgeGroup
    @Environment(\.dismiss) private var dismiss
    @State private var unlocked = false

    var body: some View {
        NavigationStack {
            Group {
                if unlocked {
                    List {
                        Section {
                            ForEach([15, 30, 60], id: \.self) { minutes in
                                Button("Add \(minutes) minutes") {
                                    KidRulesStore.shared.extend(minutes: minutes, for: group)
                                    KidRulesStore.shared.removeMatchingRequests("More screen time", group: group)
                                    dismiss()
                                }
                            }
                        } header: {
                            Text("More time for \(group.title) today")
                        }
                    }
                } else {
                    ParentPINView(title: "Add screen time") { unlocked = true }
                }
            }
            .navigationTitle("Grown-ups")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
#if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
#endif
    }
}

extension KidRulesStore {
    func removeMatchingRequests(_ text: String, group: AgeGroup) {
        for request in data.requests where request.text == text && request.group == group.rawValue {
            removeRequest(request)
        }
    }
}

struct BedtimeView: View {
    let group: AgeGroup
    let onGrownUps: () -> Void
    @ObservedObject private var rules = KidRulesStore.shared

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.12, blue: 0.32), Color(red: 0.22, green: 0.20, blue: 0.48)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 20) {
                Spacer()
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 96))
                    .foregroundStyle(Color(red: 1.0, green: 0.88, blue: 0.55))
                Text("SLEEPY TIME")
                    .font(PyllsTheme.heavy(40))
                    .foregroundStyle(Color.white)
                Text("Pylls is resting until \(MinuteOfDay.label(rules.rules(for: group).bedtimeEnd)).\nSweet dreams!")
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                Spacer()
                Button(action: onGrownUps) {
                    Label("Grown-ups", systemImage: "lock.fill")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.75))
                }
                .buttonStyle(.plain)
                .padding(.bottom, 24)
            }
            .padding(24)
        }
    }
}

// MARK: - Kids: sticker chart

struct StickerChartView: View {
    @ObservedObject private var rules = KidRulesStore.shared
    @Environment(\.dismiss) private var dismiss

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 5)

    var body: some View {
        let goal = max(1, rules.data.starGoal)
        let stars = rules.data.stars
        ScrollView {
            VStack(spacing: 20) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(PyllsTheme.band)
                            .frame(width: 44, height: 44)
                            .background(Color.white, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to Home")
                    Spacer()
                }
                OutlinedText("My Stars", size: 44)
                Text("\(min(stars, goal)) of \(goal) stars")
                    .font(PyllsTheme.heavy(22))
                    .foregroundStyle(PyllsTheme.ink)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(0..<goal, id: \.self) { index in
                        Image(systemName: index < stars ? "star.fill" : "star")
                            .font(.system(size: 38, weight: .bold))
                            .foregroundStyle(index < stars ? Color.yellow : Color(white: 0.75))
                            .shadow(color: index < stars ? Color.orange.opacity(0.4) : .clear, radius: 4, y: 2)
                            .frame(maxWidth: .infinity, minHeight: 56)
                    }
                }
                .padding(16)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                if HolidayTheme.isActiveNow {
                    HolidayStickerPack(stars: stars)
                }
                VStack(spacing: 6) {
                    Text(stars >= goal ? "YOU DID IT!" : "WORKING TOWARD")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(PyllsTheme.lockBlue)
                    Text(rules.data.rewardName)
                        .font(PyllsTheme.heavy(24))
                        .foregroundStyle(PyllsTheme.ink)
                        .multilineTextAlignment(.center)
                }
                HStack(spacing: 10) {
                    Image(systemName: "book.fill").foregroundStyle(Color.orange)
                    Text("\(rules.readingStreak)-day reading streak")
                        .font(PyllsTheme.heavy(18))
                        .foregroundStyle(PyllsTheme.ink)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(Color.white, in: Capsule())
                Text("A grown-up gives stars in the Grown-ups area.")
                    .font(.footnote)
                    .foregroundStyle(Color(white: 0.4))
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 8)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(PyllsTheme.cream.ignoresSafeArea())
#if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
#endif
    }
}

/// The wide "My Stars" tile on the Kids Home.
struct StarsTile: View {
    @ObservedObject private var rules = KidRulesStore.shared
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 14) {
                Image(systemName: "star.fill")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Color.yellow)
                    .frame(width: 60, height: 60)
                    .background(PyllsTheme.band, in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("MY STARS: \(rules.data.stars)/\(max(1, rules.data.starGoal))")
                        .font(PyllsTheme.heavy(18))
                        .foregroundStyle(PyllsTheme.ink)
                    Text("Reading streak: \(rules.readingStreak) day\(rules.readingStreak == 1 ? "" : "s")")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(white: 0.35))
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(PyllsTheme.lockBlue)
            }
            .padding(14)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 5, y: 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 520)
        .accessibilityLabel("My stars")
    }
}

// MARK: - Tweens: approved-websites web view

/// The in-app web view used when the approved-websites list is on: top-level
/// navigation to a domain that isn't listed is blocked.
struct FilteredBrowserView: View {
    let url: URL
    let allowedDomains: [String]
    let group: AgeGroup
    @Environment(\.dismiss) private var dismiss
    @State private var blockedHost: String?
    @State private var asked = false

    var body: some View {
        NavigationStack {
            ZStack {
                FilteredWebView(url: url, allowedDomains: allowedDomains) { host in
                    blockedHost = host
                    asked = false
                }
                if let blockedHost {
                    VStack(spacing: 16) {
                        Image(systemName: "hand.raised.fill")
                            .font(.system(size: 54))
                            .foregroundStyle(Color.orange)
                        Text("This website isn’t on the approved list")
                            .font(.title3.bold())
                            .multilineTextAlignment(.center)
                        Text(blockedHost).font(.subheadline).foregroundStyle(.secondary)
                        Button(asked ? "A grown-up has been asked" : "Ask a grown-up") {
                            KidRulesStore.shared.addRequest("Approve website: \(blockedHost)", group: group)
                            asked = true
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(asked)
                        Button("Go back") { self.blockedHost = nil }
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.pyllsSecondaryBackground)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
#if os(macOS)
        .frame(minWidth: 900, minHeight: 700)
#endif
    }
}

final class FilteredWebCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    let allowedDomains: [String]
    let onBlocked: (String) -> Void

    init(allowedDomains: [String], onBlocked: @escaping (String) -> Void) {
        self.allowedDomains = allowedDomains
        self.onBlocked = onBlocked
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        let scheme = url.scheme?.lowercased() ?? ""
        if !isMainFrame || scheme == "about" || scheme == "blob" || scheme == "data" {
            decisionHandler(.allow)
            return
        }
        if (scheme == "http" || scheme == "https") && KidRulesStore.isAllowed(host: url.host, domains: allowedDomains) {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
            onBlocked(url.host ?? url.absoluteString)
        }
    }

    // Links that would open a new window load in the same view (and are checked too).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url { webView.load(URLRequest(url: url)) }
        return nil
    }
}

#if os(iOS)
struct FilteredWebView: UIViewRepresentable {
    let url: URL
    let allowedDomains: [String]
    let onBlocked: (String) -> Void

    func makeCoordinator() -> FilteredWebCoordinator {
        FilteredWebCoordinator(allowedDomains: allowedDomains, onBlocked: onBlocked)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) { }
}
#else
struct FilteredWebView: NSViewRepresentable {
    let url: URL
    let allowedDomains: [String]
    let onBlocked: (String) -> Void

    func makeCoordinator() -> FilteredWebCoordinator {
        FilteredWebCoordinator(allowedDomains: allowedDomains, onBlocked: onBlocked)
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) { }
}
#endif

// MARK: - Grown-ups screens

struct ScreenTimeSettingsView: View {
    @ObservedObject private var rules = KidRulesStore.shared
    @State var group: AgeGroup

    var body: some View {
        let binding = rules.rulesBinding(for: group)
        let limit = binding.wrappedValue.dailyLimitMinutes
        let limitText: String = limit == 0 ? "Daily limit: off" : "Daily limit: \(limit) min"
        Form {
            Section {
                Picker("Age group", selection: $group) {
                    ForEach(AgeGroup.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                Stepper(limitText, value: binding.dailyLimitMinutes, in: 0...480, step: 15)
                if let left = rules.remainingSeconds(for: group) {
                    Text("Left today: \(Int((Double(left) / 60).rounded(.up))) min")
                        .foregroundStyle(.secondary)
                    Button("Add 15 minutes today") { rules.extend(minutes: 15, for: group) }
                    Button("Reset today’s time") { rules.resetToday(for: group) }
                }
            } header: {
                Text("Daily screen time")
            } footer: {
                Text("Counts time while Pylls is open on this launcher. When it runs out, \(group.title) see “Time’s up!” until a grown-up adds time.")
            }
            Section {
                Toggle("Bedtime", isOn: binding.bedtimeEnabled)
                if binding.wrappedValue.bedtimeEnabled {
                    DatePicker("Starts", selection: MinuteOfDay.binding(binding.bedtimeStart), displayedComponents: .hourAndMinute)
                    DatePicker("Ends", selection: MinuteOfDay.binding(binding.bedtimeEnd), displayedComponents: .hourAndMinute)
                }
            } header: {
                Text("Bedtime (quiet hours)")
            } footer: {
                Text("During these hours the \(group.title) launcher shows a calm sleep screen.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Screen time & bedtime")
    }
}

struct ActivityLogView: View {
    @ObservedObject private var rules = KidRulesStore.shared

    var body: some View {
        List {
            Section {
                if rules.data.activity.isEmpty {
                    Text("Nothing opened yet.").foregroundStyle(.secondary)
                }
                ForEach(rules.data.activity) { entry in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.name).font(.headline)
                        Text("\(AgeGroup(rawValue: entry.group)?.title ?? entry.group) · \(entry.start.formatted(date: .abbreviated, time: .shortened)) · \(duration(entry.seconds))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("Stored only on this device. Times are approximate: they run from opening something until Pylls is back on Home.")
            }
            if !rules.data.activity.isEmpty {
                Section {
                    Button("Clear activity log", role: .destructive) { rules.clearActivity() }
                }
            }
        }
        .navigationTitle("Activity")
    }

    private func duration(_ seconds: Int?) -> String {
        guard let seconds else { return "open now" }
        if seconds < 60 { return "under 1 min" }
        let minutes = seconds / 60
        return minutes < 60 ? "about \(minutes) min" : "about \(minutes / 60) h \(minutes % 60) min"
    }
}

struct StickerSettingsView: View {
    @ObservedObject private var rules = KidRulesStore.shared
    @AppStorage(KidFeatureKeys.starsTile) private var starsTile = true

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("Stars").font(.headline)
                    Spacer()
                    Text("\(rules.data.stars) / \(rules.data.starGoal)").monospacedDigit()
                }
                Button { rules.awardStar() } label: { Label("Award a star", systemImage: "star.fill") }
                Button { rules.removeStar() } label: { Label("Take back a star", systemImage: "star.slash") }
                    .disabled(rules.data.stars == 0)
                Button("Start a new chart", role: .destructive) { rules.resetStars() }
            } header: {
                Text("Sticker chart")
            }
            Section("Goal") {
                Stepper("Goal: \(rules.data.starGoal) stars", value: rules.binding(\.starGoal), in: 3...30)
                TextField("Reward, e.g. Park trip", text: rules.binding(\.rewardName))
            }
            Section {
                Toggle("Show “My Stars” on the Kids Home", isOn: $starsTile)
                Text("Reading streak: \(rules.readingStreak) day\(rules.readingStreak == 1 ? "" : "s"). A day counts when any book is opened in Pylls.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Stars & reading")
    }
}

struct HomeworkSettingsView: View {
    @ObservedObject private var rules = KidRulesStore.shared
    @EnvironmentObject private var store: LauncherStore

    var body: some View {
        Form {
            Section {
                Toggle("Homework mode", isOn: rules.binding(\.homeworkEnabled))
                if rules.data.homeworkEnabled {
                    DatePicker("Starts", selection: MinuteOfDay.binding(rules.binding(\.homeworkStart)), displayedComponents: .hourAndMinute)
                    DatePicker("Ends", selection: MinuteOfDay.binding(rules.binding(\.homeworkEnd)), displayedComponents: .hourAndMinute)
                    Toggle("School days only (Mon–Fri)", isOn: rules.binding(\.homeworkWeekdaysOnly))
                }
            } header: {
                Text("Tweens homework mode")
            } footer: {
                Text("During these hours the Tweens Home shows only tiles marked Learning. Books stay available.")
            }
            Section {
                ForEach(store.shortcuts.filter { !PyllsLink.isSearch($0.urlString) }) { shortcut in
                    Toggle(isOn: Binding(
                        get: { shortcut.isLearning ?? false },
                        set: { value in
                            var item = shortcut
                            item.isLearning = value
                            store.replace(item)
                        }
                    )) {
                        HStack(spacing: 10) {
                            ShortcutIconView(shortcut: shortcut).frame(width: 30, height: 30)
                            Text(shortcut.name)
                        }
                    }
                }
            } header: {
                Text("Learning tiles")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Homework mode")
    }
}

struct ApprovedSitesView: View {
    @ObservedObject private var rules = KidRulesStore.shared
    @State private var newDomain = ""

    var body: some View {
        List {
            Section {
                Toggle("Only approved websites", isOn: rules.binding(\.approvedSitesEnabled))
            } footer: {
                Text("For Tweens. When on, Pylls’ in-app web view blocks pages on any other website, and your child can ask you to approve one.")
            }
            Section("Approved websites") {
                ForEach(rules.data.approvedDomains, id: \.self) { domain in
                    Text(domain)
                }
                .onDelete { rules.removeDomains(at: $0) }
                HStack {
                    TextField("Add a website, e.g. nasa.gov", text: $newDomain)
                        .autocorrectionDisabled()
#if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
#endif
                        .onSubmit(add)
                    Button("Add", action: add)
                        .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .navigationTitle("Approved websites")
#if os(iOS)
        .toolbar { ToolbarItem(placement: .primaryAction) { EditButton() } }
#endif
    }

    private func add() {
        rules.addDomain(newDomain)
        newDomain = ""
    }
}

enum KidFeatureKeys {
    static let learnTile = "pylls.learn-tile.v1"
    static let starsTile = "pylls.stars-tile.v1"
}
