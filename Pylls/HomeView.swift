import SwiftUI
import Combine
#if os(iOS)
import SafariServices
#else
import AppKit
#endif

/// Opens shortcuts and books: Pylls' own links (Search), websites (in-app on iOS,
/// default browser on Mac), and app links (URL schemes).
@MainActor
final class LinkOpener: ObservableObject {
    @Published var websiteDestination: BrowserDestination?
    @Published var pdfDestination: PDFDestination?
    @Published var showingSearch = false
    @Published var showingGames = false
    @Published var showingMovies = false
    @Published var showingLearn = false
    @Published var showingStickers = false
    /// CI screenshots only: open a holiday activity directly.
    @Published var showingTree = false
    @Published var showingWishList = false
    /// The launcher's age group (for the activity log and requests).
    var ageGroup: AgeGroup = .kids
    /// What the child last tried to open, for "Ask a grown-up".
    var lastOpenedName: String?

    private func log(_ name: String) {
        lastOpenedName = name
        KidRulesStore.shared.logOpen(name, group: ageGroup)
    }
    @Published var alertMessage: String?
    /// Set when a grown-up must enter the Parent PIN before Pylls hands off to another app.
    @Published var leaveGate: LeaveGateRequest?
    /// After a grown-up says OK, a follow-up hand-off (e.g. the App Store) doesn't ask again.
    private var leaveApprovedUntil = Date.distantPast

    /// Every hand-off to another app (iOS app links, the App Store, Mac apps) goes
    /// through here: with "Grown-up OK to leave Pylls" on, Face ID / Touch ID or the
    /// Parent PIN comes first. Websites open inside Pylls and aren't gated.
    func confirmLeaving(_ name: String, proceed: @escaping @MainActor () -> Void) {
        guard LeaveGate.isRequired, Date() > leaveApprovedUntil else { proceed(); return }
        let approve: @MainActor () -> Void = { [weak self] in
            self?.leaveApprovedUntil = Date().addingTimeInterval(8)
            proceed()
        }
        let useBiometrics = UserDefaults.standard.object(forKey: ParentBiometricPreference.key) as? Bool
            ?? ParentBiometricPreference.defaultValue
        if useBiometrics, ParentBiometricOption.available() != nil {
            ParentBiometricOption.authenticate(reason: "A grown-up needs to OK leaving Pylls for \(name)") { [weak self] result in
                if result == .success { approve() }
                else { self?.leaveGate = LeaveGateRequest(name: name, proceed: approve) }
            }
        } else {
            leaveGate = LeaveGateRequest(name: name, proceed: approve)
        }
    }

    private func openOutside(_ url: URL, completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        confirmLeaving(lastOpenedName ?? "another app") {
            URLLauncher.openAppLink(url, completion: completion)
        }
    }

    func open(_ shortcut: KidAppShortcut) {
        if PyllsLink.isGames(shortcut.urlString) {
            showingGames = true
            return
        }
        if PyllsLink.isWatch(shortcut.urlString) {
            showingMovies = true
            return
        }
        if !PyllsLink.isSearch(shortcut.urlString) { log(shortcut.name) }
#if os(macOS)
        if shortcut.isMacApp {
            openMacApp(shortcut)
            return
        }
#endif
        open(shortcut.urlString, name: shortcut.name, fallback: shortcut.fallbackURLString)
    }

    /// Games: web games open in Pylls' in-app web view. App games launch through their
    /// URL scheme; if the app isn't installed (or can't be left, e.g. Guided Access,
    /// Kid Lock, or on Mac), the game's fallback (App Store page or website) opens
    /// inside Pylls' in-app web view.
    func openGame(_ game: KidAppShortcut) {
        log("Game: \(game.name)")
        let trimmed = game.urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = game.fallbackURLString
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : URL(string: $0) }
        guard let primary = URL(string: trimmed) else {
            showGameFallback(fallback, name: game.name)
            return
        }
        if URLLauncher.isWebsite(primary) {
            if primary.host?.lowercased() == "apps.apple.com" {
                showGameFallback(primary, name: game.name)
            } else {
                websiteDestination = BrowserDestination(url: primary)
            }
            return
        }
#if os(macOS)
        showGameFallback(fallback, name: game.name)
#else
        if KidLock.blocksLeavingApp {
            showGameFallback(fallback, name: game.name)
            return
        }
        let name = game.name
        openOutside(primary) { [weak self] success in
            guard !success else { return }
            self?.showGameFallback(fallback, name: name)
        }
#endif
    }

    private func showGameFallback(_ fallback: URL?, name: String) {
        if let fallback, fallback.host?.lowercased() == "apps.apple.com" {
            // App Store pages redirect to the App Store app, so they can't load in-app.
            if KidLock.blocksLeavingApp {
                alertMessage = "\(name) isn’t on this device. Ask a grown-up to get it from the App Store."
                return
            }
            openOutside(fallback) { [weak self] success in
                if !success { self?.alertMessage = "\(name) isn’t on this device. Ask a grown-up to check it in the Grown-ups area." }
            }
        } else if let fallback, URLLauncher.isWebsite(fallback) {
            websiteDestination = BrowserDestination(url: fallback)
        } else {
            alertMessage = "\(name) isn’t on this device. Ask a grown-up to check it in the Grown-ups area."
        }
    }

    /// PDF books open in Pylls' own reader; link books open their link.
    func open(_ book: KidBook) {
        log("Book: \(book.title)")
        KidRulesStore.shared.recordReading()
        HolidayStore.shared.recordWinterBook(book.title)
        if let file = book.localFileName {
            guard let url = PDFBookStore.url(for: file), FileManager.default.fileExists(atPath: url.path) else {
                alertMessage = "This book’s file is missing. Ask a grown-up to add it again."
                return
            }
            pdfDestination = PDFDestination(url: url, title: book.title, fileName: file)
            return
        }
        open(book.urlString, name: book.title)
    }

#if os(macOS)
    private func openMacApp(_ shortcut: KidAppShortcut) {
        if KidLock.blocksLeavingApp {
            alertMessage = "\(shortcut.name) is another app. Ask a grown-up to open it for you."
            return
        }
        var appURL: URL?
        if let path = shortcut.macAppPath, FileManager.default.fileExists(atPath: path) {
            appURL = URL(fileURLWithPath: path)
        } else if let bundleID = shortcut.macBundleID {
            appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        }
        guard let appURL else {
            alertMessage = "\(shortcut.name) isn’t on this Mac anymore. Ask a grown-up to check it in the Grown-ups area."
            return
        }
        confirmLeaving(shortcut.name) {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if error != nil {
                    Task { @MainActor [weak self] in
                        self?.alertMessage = "Pylls couldn’t open \(shortcut.name)."
                    }
                }
            }
        }
    }
#endif

    /// Opens `urlString`; if it can't be opened (e.g. the app isn't installed),
    /// opens `fallback` instead. On Mac, a fallback is opened directly.
    func open(_ urlString: String, name: String, fallback: String? = nil) {
        if PyllsLink.isSearch(urlString) {
            showingSearch = true
            return
        }

        let fallbackURL = fallback
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : URL(string: $0) }

#if os(macOS)
        if let fallbackURL, let primary = URL(string: urlString), !URLLauncher.isWebsite(primary) {
            openDirect(fallbackURL, name: name)
            return
        }
#endif

        // Guided Access (iOS) or Kid Lock (Mac): stay inside Pylls.
        if KidLock.blocksLeavingApp {
            openInsidePylls(urlString, name: name, fallback: fallbackURL)
            return
        }

        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            if let fallbackURL {
                openDirect(fallbackURL, name: name)
            } else {
                alertMessage = "The link for \(name) isn’t valid. Ask a grown-up to check it in the Grown-ups area."
            }
            return
        }

        // Websites open inside Pylls (Safari view on iOS, web view on Mac); App Store
        // pages go to the App Store app.
        if URLLauncher.isWebsite(url), url.host?.lowercased() != "apps.apple.com" {
            websiteDestination = BrowserDestination(url: url)
            return
        }

        openOutside(url) { [weak self] success in
            guard !success else { return }
            if let fallbackURL {
                self?.openDirect(fallbackURL, name: name)
            } else {
                self?.alertMessage = "Check that \(name) is installed and that its app link is correct. Apps only open links they support."
            }
        }
    }

    private func openInsidePylls(_ urlString: String, name: String, fallback: URL?) {
        if let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)), URLLauncher.isWebsite(url) {
            websiteDestination = BrowserDestination(url: url)
        } else if let fallback, URLLauncher.isWebsite(fallback), fallback.host?.lowercased() != "apps.apple.com" {
            // An App Store page is a hand-off to another app, so it isn't a useful backup here.
            websiteDestination = BrowserDestination(url: fallback)
        } else {
            alertMessage = "\(name) is another app. Ask a grown-up to open it for you."
        }
    }

    private func openDirect(_ url: URL, name: String) {
        if KidLock.blocksLeavingApp {
            openInsidePylls(url.absoluteString, name: name, fallback: nil)
            return
        }
        // App Store pages open in the App Store app; other websites open inside Pylls.
        if URLLauncher.isWebsite(url), url.host?.lowercased() != "apps.apple.com" {
            websiteDestination = BrowserDestination(url: url)
            return
        }
        openOutside(url) { [weak self] success in
            if !success {
                self?.alertMessage = "Pylls couldn’t open \(name). Ask a grown-up to check its links in the Grown-ups area."
            }
        }
    }
}

struct LeaveGateRequest: Identifiable {
    let id = UUID()
    let name: String
    let proceed: @MainActor () -> Void
}

/// "Grown-up OK to leave Pylls": on by default once a Parent PIN exists.
enum LeaveGate {
    static let key = "pylls.leave-gate.v1"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    @MainActor
    static var isRequired: Bool {
        isEnabled && ParentUnlock.isConfigured
    }
}

/// Shown when Face ID / Touch ID isn't used or didn't work: the Parent PIN to leave Pylls.
struct LeaveGateSheet: View {
    let request: LeaveGateRequest
    let onDone: () -> Void
    @State private var useSibling = false

    var body: some View {
        NavigationStack {
            Group {
                if useSibling {
                    SiblingPINView(title: "Leave Pylls for \(request.name)?") {
                        onDone()
                        request.proceed()
                    }
                } else {
                    ParentPINView(title: "Leave Pylls for \(request.name)?", autoBiometrics: false) {
                        onDone()
                        request.proceed()
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if SiblingSettings.canApproveLeave {
                    Button(useSibling ? "Use the Parent PIN" : "\(SiblingSettings.name) PIN instead") { useSibling.toggle() }
                        .padding(.bottom, 12)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Stay in Pylls", action: onDone)
                }
            }
        }
    }
}

struct BrowserDestination: Identifiable {
    let id = UUID()
    let url: URL
}

enum DualScreenSettings {
    static let enabledKey = "pylls.dual.enabled.v1"
    static let leftKey = "pylls.dual.left.v1"
    static let rightKey = "pylls.dual.right.v1"
    static let leftNameKey = "pylls.dual.left-name.v1"
    static let rightNameKey = "pylls.dual.right-name.v1"
    /// Width (points) at which two launchers fit side by side, e.g. a foldable iPhone
    /// unfolded, an iPad, or a wide Mac window.
    static let minimumWidth: CGFloat = 700
}

/// Home. One launcher normally; on a wide screen (an unfolded foldable iPhone, an iPad,
/// or a wide Mac window) two independent launchers side by side, one per age group.
struct HomeView: View {
    @EnvironmentObject private var library: LauncherStore
    @EnvironmentObject private var model: AppModel
    @AppStorage(PyllsSettingsKeys.childName) private var childName = PyllsSettingsKeys.defaultChildName
    @AppStorage(AgeGroup.storageKey) private var ageGroupRaw = AgeGroup.default.rawValue
    @AppStorage(DualScreenSettings.enabledKey) private var dualEnabled = true
    @AppStorage(DualScreenSettings.leftKey) private var dualLeftRaw = AgeGroup.little.rawValue
    @AppStorage(DualScreenSettings.rightKey) private var dualRightRaw = AgeGroup.tweens.rawValue
    @AppStorage(DualScreenSettings.leftNameKey) private var dualLeftName = ""
    @AppStorage(DualScreenSettings.rightNameKey) private var dualRightName = ""
    @State private var showingGrownUps = false
    /// Gift mode is read once at launch, so turning it on shows the present next launch.
    /// It only plays while the holiday theme is on.
    @State private var showingGift = DebugLaunch.screenshotGift
        || (UserDefaults.standard.bool(forKey: HolidayKeys.giftMode) && HolidayTheme.isActiveNow)

    private var ageGroup: AgeGroup { AgeGroup(rawValue: ageGroupRaw) ?? .default }

    var body: some View {
        GeometryReader { geo in
            if DebugLaunch.forceDual || (dualEnabled && geo.size.width >= DualScreenSettings.minimumWidth) {
                HStack(spacing: 0) {
                    LauncherPane(ageGroup: AgeGroup(rawValue: dualLeftRaw) ?? .little,
                                 childName: name(dualLeftName), isPrimary: true,
                                 onGrownUps: { showingGrownUps = true })
                    Rectangle()
                        .fill(PyllsTheme.ink.opacity(0.18))
                        .frame(width: 2)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                    LauncherPane(ageGroup: AgeGroup(rawValue: dualRightRaw) ?? .tweens,
                                 childName: name(dualRightName), isPrimary: false,
                                 onGrownUps: { showingGrownUps = true })
                }
            } else {
                LauncherPane(ageGroup: ageGroup, childName: childName, isPrimary: true,
                             onGrownUps: { showingGrownUps = true })
            }
        }
        .sheet(isPresented: $showingGrownUps) {
            GrownUpsSheet()
                .environmentObject(model)
                .environmentObject(library)
        }
        .overlay {
            // Downtime / pause lock to Wind-down, and grown-up pings (from Pyllot).
            KidFunOverlay(onGrownUps: { showingGrownUps = true })
        }
        .overlay {
            if showingGift {
                GiftModeView(childName: childName) { showingGift = false }
            }
        }
        .onAppear {
            if DebugLaunch.startScreen == "grownups" { showingGrownUps = true }
            // Gift mode plays once, then turns itself off.
            if showingGift && !DebugLaunch.screenshotGift { UserDefaults.standard.set(false, forKey: HolidayKeys.giftMode) }
        }
    }

    private func name(_ sideName: String) -> String {
        let trimmed = sideName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? childName : trimmed
    }

    static func greeting(for date: Date, name: String) -> String {
        if HolidayTheme.isChristmas(date) {
            return HolidayTheme.christmasGreeting(name: name).uppercased()
        }
        let hour = Calendar.current.component(.hour, from: date)
        let part: String
        switch hour {
        case 0..<12: part = "Good morning"
        case 12..<17: part = "Good afternoon"
        default: part = "Good evening"
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.isEmpty ? "\(part)." : "\(part), \(trimmed).").uppercased()
    }
}

/// One complete launcher for one age group: its own Home, Search, books, Ask Pyll,
/// and in-app browser / reader. Two can run side by side.
struct LauncherPane: View {
    let ageGroup: AgeGroup
    let childName: String
    /// Applies debug start screens (CI screenshots) to this pane.
    let isPrimary: Bool
    let onGrownUps: () -> Void

    @StateObject private var opener = LinkOpener()
    @ObservedObject private var rules = KidRulesStore.shared
    @AppStorage(AgeGroup.littleLabelsKey) private var littleLabels = true
    @State private var showingAsk = false
    @State private var now = Date()
    @Environment(\.scenePhase) private var scenePhase

    private static let tick: TimeInterval = 15
    private let timer = Timer.publish(every: LauncherPane.tick, on: .main, in: .common).autoconnect()

    private var remaining: Int? {
#if DEBUG
        if DebugLaunch.screenshotTimesUp && isPrimary { return 0 }
#endif
        return rules.remainingSeconds(for: ageGroup)
    }

    private var isBedtime: Bool { rules.isBedtime(for: ageGroup, at: now) }
    private var isTimesUp: Bool { remaining == 0 }

    var body: some View {
        NavigationStack {
            Group {
                switch ageGroup {
                case .little:
                    LittleKidsHome(opener: opener, childName: childName, showLabels: littleLabels,
                                   onGrownUps: onGrownUps, onAsk: { showingAsk = true })
                case .kids:
                    KidsHome(opener: opener, childName: childName,
                             onGrownUps: onGrownUps, onAsk: { showingAsk = true })
                case .tweens:
                    TweensHome(opener: opener, childName: childName,
                               onGrownUps: onGrownUps, onAsk: { showingAsk = true })
                }
            }
#if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
#endif
            .navigationDestination(isPresented: $opener.showingSearch) {
                SearchView(opener: opener, ageGroup: ageGroup) { showingAsk = true }
            }
            .navigationDestination(isPresented: $opener.showingGames) {
                GamesView(opener: opener, ageGroup: ageGroup)
            }
            .navigationDestination(isPresented: $opener.showingMovies) {
                MoviesView(opener: opener, ageGroup: ageGroup)
            }
            .navigationDestination(isPresented: $opener.showingLearn) {
                LearnView()
            }
            .navigationDestination(isPresented: $opener.showingStickers) {
                StickerChartView()
            }
            .navigationDestination(isPresented: $opener.showingTree) {
                DecorateTreeView()
            }
            .navigationDestination(isPresented: $opener.showingWishList) {
                WishListView()
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if let remaining, remaining > 0 {
                        TimeLeftChip(seconds: remaining)
                    }
                    HolidayCountdownChip()
                }
            }
        }
        .overlay { HolidaySnowOverlay() }
        .sheet(item: $opener.websiteDestination) { destination in
            if let domains = rules.allowedDomains(for: ageGroup) {
                FilteredBrowserView(url: destination.url, allowedDomains: domains, group: ageGroup)
            } else {
                PyllsBrowserSheet(url: destination.url)
            }
        }
#if os(iOS)
        .fullScreenCover(item: $opener.pdfDestination) { destination in
            PDFReaderView(destination: destination)
        }
#else
        .sheet(item: $opener.pdfDestination) { destination in
            PDFReaderView(destination: destination)
        }
#endif
        .sheet(isPresented: $showingAsk) {
            AskPyllSheet(simple: ageGroup == .little, group: ageGroup)
        }
        .sheet(item: $opener.leaveGate) { request in
            LeaveGateSheet(request: request) { opener.leaveGate = nil }
        }
        .overlay {
            if isBedtime {
                BedtimeView(group: ageGroup, onGrownUps: onGrownUps)
            } else if isTimesUp {
                TimesUpView(group: ageGroup)
            }
        }
        .onAppear {
            opener.ageGroup = ageGroup
            applyDebugStartScreen()
        }
        .onChange(of: ageGroup) { opener.ageGroup = $0 }
        .onReceive(timer) { date in
            now = date
            if isBedtime || isTimesUp {
                if opener.websiteDestination != nil || opener.pdfDestination != nil { closeEverything() }
                return
            }
            guard scenePhase == .active else { return }
            rules.addUsage(seconds: Int(Self.tick), for: ageGroup)
            if isTimesUp { closeEverything() }
        }
        .onChange(of: opener.websiteDestination?.id) { id in
            if id == nil { rules.endActivity() }
        }
        .onChange(of: opener.pdfDestination?.id) { id in
            if id == nil { rules.endActivity() }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active, opener.websiteDestination == nil, opener.pdfDestination == nil {
                rules.endActivity()
            }
        }
        .alert("Can’t open this", isPresented: Binding(
            get: { opener.alertMessage != nil },
            set: { if !$0 { opener.alertMessage = nil } }
        )) {
            Button("Ask a grown-up") {
                rules.addRequest("Open \(opener.lastOpenedName ?? "an app")", group: ageGroup)
                opener.alertMessage = nil
            }
            Button("OK", role: .cancel) { opener.alertMessage = nil }
        } message: {
            Text(opener.alertMessage ?? "")
        }
    }

    private func closeEverything() {
        opener.websiteDestination = nil
        opener.pdfDestination = nil
        opener.showingSearch = false
        opener.showingGames = false
        opener.showingMovies = false
        opener.showingLearn = false
        opener.showingStickers = false
        opener.showingTree = false
        opener.showingWishList = false
        showingAsk = false
        rules.endActivity()
    }

    private func applyDebugStartScreen() {
        guard isPrimary else { return }
        switch DebugLaunch.startScreen {
        case "search": opener.showingSearch = true
        case "ask": showingAsk = true
        case "games": opener.showingGames = true
        case "watch": opener.showingMovies = true
        case "learn": opener.showingLearn = true
        case "stars": opener.showingStickers = true
#if DEBUG
        case "tree": opener.showingTree = true
        case "wishlist": opener.showingWishList = true
        case "reader":
            if let url = DebugSamplePDF.make() {
                opener.pdfDestination = PDFDestination(url: url, title: "Sample", fileName: "debug-sample.pdf")
            }
#endif
        default: break
        }
    }
}

/// The lock button that opens the Grown-ups area (PIN / Face ID / Touch ID).
private struct GrownUpsLockButton: View {
    var size: CGFloat = 84
    let action: () -> Void
    @ObservedObject private var rules = KidRulesStore.shared
    @AppStorage(LiquidGlass.key) private var glass = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "lock.fill")
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: size, height: size)
                .background(glass ? PyllsTheme.lockBlue.opacity(0.6) : PyllsTheme.lockBlue, in: Circle())
                .playpodGlass(glass, in: Circle(), interactive: true)
                .shadow(color: Color(red: 0.55, green: 0.40, blue: 0.95).opacity(0.35), radius: size * 0.12, y: 4)
                .overlay(alignment: .topTrailing) {
                    if !rules.data.requests.isEmpty {
                        Text("\(rules.data.requests.count)")
                            .font(.system(size: max(12, size * 0.2), weight: .heavy, design: .rounded))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 6)
                            .frame(minWidth: size * 0.32, minHeight: size * 0.32)
                            .background(Color.red, in: Capsule())
                            .accessibilityLabel("\(rules.data.requests.count) requests for a grown-up")
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Grown-ups")
        .accessibilityHint("Opens parent settings, protected by a PIN")
    }
}

private struct HomeEmptyState: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.grid.2x2.fill")
                .font(.system(size: 48, weight: .medium))
                .foregroundStyle(PyllsTheme.band)
            Text("YOUR APPS WILL SHOW UP HERE")
                .font(PyllsTheme.heavy(18))
                .foregroundStyle(PyllsTheme.ink)
            Text("A grown-up can add shortcuts with the lock button.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(white: 0.35))
        }
        .padding(.vertical, 40)
    }
}

// MARK: - Kids (5–8): the mockup layout

private struct KidsHome: View {
    @EnvironmentObject private var library: LauncherStore
    @ObservedObject var opener: LinkOpener
    let childName: String
    let onGrownUps: () -> Void
    let onAsk: () -> Void
    @AppStorage(KidFeatureKeys.starsTile) private var starsTile = true
    @AppStorage(HolidayTheme.modeKey) private var holidayMode = "auto"
    @AppStorage(LiquidGlass.key) private var glass = false
    @ObservedObject private var fun = KidFunStore.shared

    private let columns = [GridItem(.flexible(), spacing: 24), GridItem(.flexible(), spacing: 24)]

    var body: some View {
        let tiles = library.homeShortcuts(for: .kids)
        ScrollView {
            VStack(spacing: 22) {
                header
                greeting

                if tiles.isEmpty {
                    HomeEmptyState()
                } else {
                    PlaypodGlassContainer(enabled: glass, spacing: 24) {
                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(tiles) { shortcut in
                                Button {
                                    opener.open(shortcut)
                                } label: {
                                    HomeTile(shortcut: shortcut)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(shortcut.name)
                            }
                        }
                    }
                    .frame(maxWidth: 520)
                }

                KidFunRow()

                if starsTile {
                    StarsTile { opener.showingStickers = true }
                }

                if HolidayTheme.isActive(mode: holidayMode) {
                    KidsHolidayRow()
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .background(FestiveBackground(normal: PyllsTheme.cream.ignoresSafeArea()))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            AskPyllBar(onTap: onAsk)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            // The kid's own Pyll (My Pyll avatar maker).
            PyllAvatarView(config: fun.data.avatar)
                .frame(width: 52, height: 52)
            Text("PYLLS")
                .font(.system(size: 34, weight: .light))
                .tracking(1)
                .foregroundStyle(PyllsTheme.ink)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            Spacer()
            if KidFunStore.shared.stickersOn { StreakFlameChip() }
            KidOptionsButton(size: 60, group: .kids)
            GrownUpsLockButton(action: onGrownUps)
        }
        .padding(glass ? 10 : 0)
        .playpodGlass(glass, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    private var greeting: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 12) {
                ProfileAvatar(size: 56)
                Text(HomeView.greeting(for: context.date, name: childName))
                    .font(PyllsTheme.heavy(40))
                    .foregroundStyle(PyllsTheme.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

private struct HomeTile: View {
    let shortcut: KidAppShortcut
    @AppStorage(LiquidGlass.key) private var glass = false

    var body: some View {
        VStack(spacing: 10) {
            ShortcutIconView(shortcut: shortcut, santaHat: true)
                .frame(maxWidth: 150)
            Text(shortcut.name.uppercased())
                .font(PyllsTheme.heavy(17))
                .foregroundStyle(PyllsTheme.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(minHeight: 44, alignment: .top)
        }
        .padding(glass ? 10 : 0)
        .playpodGlass(glass, in: RoundedRectangle(cornerRadius: 30, style: .continuous), interactive: true)
        .contentShape(Rectangle())
    }
}

// MARK: - Little Kids (2–4)

private struct LittleKidsHome: View {
    @EnvironmentObject private var library: LauncherStore
    @ObservedObject var opener: LinkOpener
    let childName: String
    let showLabels: Bool
    let onGrownUps: () -> Void
    let onAsk: () -> Void

    @AppStorage(KidFeatureKeys.learnTile) private var learnTile = true

    private let columns = [GridItem(.flexible(), spacing: 26), GridItem(.flexible(), spacing: 26)]

    /// At most 4 tiles; no Search (no typing for this age).
    private var tiles: [KidAppShortcut] {
        Array(library.homeShortcuts(for: .little).filter { !PyllsLink.isSearch($0.urlString) }.prefix(4))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                HStack(alignment: .center, spacing: 8) {
                    PyllLogo()
                        .frame(width: 58, height: 34)
                    Spacer()
                    KidOptionsButton(size: 50, group: .little)
                    GrownUpsLockButton(size: 64, action: onGrownUps)
                }

                HStack(spacing: 12) {
                    ProfileAvatar(size: 60)
                    Text(greeting)
                        .font(PyllsTheme.heavy(46))
                        .foregroundStyle(PyllsTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .frame(maxWidth: .infinity)

                if tiles.isEmpty {
                    HomeEmptyState()
                } else {
                    LazyVGrid(columns: columns, spacing: 26) {
                        ForEach(tiles) { shortcut in
                            Button {
                                opener.open(shortcut)
                            } label: {
                                VStack(spacing: 10) {
                                    ShortcutIconView(shortcut: shortcut, santaHat: true)
                                        .frame(maxWidth: 176)
                                    if showLabels {
                                        Text(shortcut.name.uppercased())
                                            .font(PyllsTheme.heavy(21))
                                            .foregroundStyle(PyllsTheme.ink)
                                            .multilineTextAlignment(.center)
                                            .lineLimit(2)
                                            .minimumScaleFactor(0.7)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(shortcut.name)
                        }
                    }
                    .frame(maxWidth: 520)
                }

                if learnTile {
                    LearnTile {
                        KidRulesStore.shared.logOpen("Learn", group: .little)
                        opener.showingLearn = true
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .background(FestiveBackground(normal:
            LinearGradient(colors: [PyllsTheme.sunny, PyllsTheme.cream], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        ))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TalkToPyllButton(onTap: onAsk)
        }
    }

    private var greeting: String {
        if HolidayTheme.isChristmas() {
            return HolidayTheme.christmasGreeting(name: childName).uppercased()
        }
        let name = childName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "HI THERE!" : "HI, \(name.uppercased())!"
    }
}

/// One big round button that opens Ask Pyll with tap-to-hear questions.
private struct TalkToPyllButton: View {
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [PyllsTheme.pyllTop, PyllsTheme.pyllBottom],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay(Circle().stroke(Color.white, lineWidth: 6))
                        .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
                    Image(systemName: "mic.fill")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Color.white)
                }
                .frame(width: 104, height: 104)
                Text("TALK TO PYLL")
                    .font(PyllsTheme.heavy(26))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(PyllsTheme.band.ignoresSafeArea(edges: .bottom))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Talk to Pyll")
    }
}

// MARK: - Tweens (9–12)

private struct TweensHome: View {
    @EnvironmentObject private var library: LauncherStore
    @ObservedObject var opener: LinkOpener
    let childName: String
    let onGrownUps: () -> Void
    let onAsk: () -> Void

    @State private var query = DebugLaunch.searchQuery ?? ""
    @ObservedObject private var rules = KidRulesStore.shared
    @AppStorage(HolidayTheme.modeKey) private var holidayMode = "auto"

    private let columns = [GridItem(.adaptive(minimum: 74, maximum: 100), spacing: 14, alignment: .top)]

    private var homework: Bool { rules.isHomeworkTime() }

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var apps: [KidAppShortcut] {
        let list: [KidAppShortcut]
        if term.isEmpty {
            // The search field replaces the Search tile here.
            list = library.homeShortcuts(for: .tweens).filter { !PyllsLink.isSearch($0.urlString) }
        } else {
            list = library.shortcuts.filter { !PyllsLink.isSearch($0.urlString) && $0.name.localizedCaseInsensitiveContains(term) }
        }
        // Homework mode: only tiles a grown-up marked Learning.
        return homework ? list.filter { $0.isLearning == true } : list
    }

    private var books: [KidBook] {
        let visible = library.books(for: .tweens)
        return term.isEmpty ? visible : visible.filter { $0.title.localizedCaseInsensitiveContains(term) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 6) {
                    PyllLogo()
                        .frame(width: 44, height: 26)
                    Text("PYLLS")
                        .font(.system(size: 24, weight: .light))
                        .tracking(1)
                        .foregroundStyle(PyllsTheme.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                    Spacer()
                    KidOptionsButton(size: 42, group: .tweens)
                    GrownUpsLockButton(size: 52, action: onGrownUps)
                }

                TimelineView(.everyMinute) { context in
                    HStack(spacing: 10) {
                        ProfileAvatar(size: 40)
                        Text(Self.greeting(for: context.date, name: childName))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(PyllsTheme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }

                searchField

                if HolidayTheme.isActive(mode: holidayMode) && term.isEmpty {
                    TweensHolidaySection()
                }

                if homework {
                    Label("Homework time: learning apps only", systemImage: "graduationcap.fill")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color(red: 0.36, green: 0.65, blue: 0.30), in: Capsule())
                }

                sectionTitle(term.isEmpty ? "Apps" : "Apps matching “\(term)”")
                if apps.isEmpty {
                    Text(term.isEmpty ? "No apps on Home yet. A grown-up can add some." : "No apps match.")
                        .font(.subheadline)
                        .foregroundStyle(Color(white: 0.4))
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                        ForEach(apps) { shortcut in
                            Button {
                                opener.open(shortcut)
                            } label: {
                                VStack(spacing: 6) {
                                    ShortcutIconView(shortcut: shortcut, santaHat: true)
                                        .frame(width: 64, height: 64)
                                    Text(shortcut.name)
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .foregroundStyle(PyllsTheme.ink)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: 84)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(shortcut.name)
                        }
                    }
                }

                sectionTitle("Books")
                    .padding(.top, 6)
                if books.isEmpty {
                    Text(term.isEmpty ? "Oops! It looks like your grown-up hasn’t added any books!" : "No books match.")
                        .font(.subheadline)
                        .foregroundStyle(Color(white: 0.4))
                } else {
                    VStack(spacing: 10) {
                        ForEach(books) { book in
                            Button {
                                opener.open(book)
                            } label: {
                                HStack(spacing: 14) {
                                    BookCoverView(book: book)
                                        .frame(width: 40, height: 60)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(book.title)
                                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                                            .foregroundStyle(PyllsTheme.ink)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Text(book.isPDF ? "Read in Pylls" : "Open link")
                                            .font(.caption)
                                            .foregroundStyle(Color(white: 0.45))
                                    }
                                    Spacer()
                                    Image(systemName: book.isPDF ? "book.fill" : "arrow.up.right")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(PyllsTheme.lockBlue)
                                }
                                .padding(12)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(book.title)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(FestiveBackground(normal: PyllsTheme.cream.ignoresSafeArea()))
        .safeAreaInset(edge: .bottom, spacing: 0) {
            AskPyllBar(onTap: onAsk)
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(PyllsTheme.lockBlue)
            TextField("", text: $query, prompt: Text("Search apps and books").foregroundColor(Color(white: 0.55)))
                .textFieldStyle(.plain)
                .font(.system(size: 17, weight: .medium, design: .rounded))
                .foregroundStyle(PyllsTheme.ink)
                .autocorrectionDisabled()
                .accessibilityLabel("Search apps and books")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color(white: 0.6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .background(Color.white, in: Capsule())
        .overlay(Capsule().stroke(PyllsTheme.band.opacity(0.35), lineWidth: 1.5))
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(PyllsTheme.lockBlue)
    }

    static func greeting(for date: Date, name: String) -> String {
        if HolidayTheme.isChristmas(date) { return HolidayTheme.christmasGreeting(name: name) }
        let hour = Calendar.current.component(.hour, from: date)
        let part = hour < 12 ? "Good morning" : (hour < 17 ? "Good afternoon" : "Good evening")
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? part : "\(part), \(trimmed)"
    }
}

#if os(iOS)
struct InAppBrowserView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) { }
}
#endif
