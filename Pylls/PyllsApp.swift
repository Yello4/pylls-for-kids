import SwiftUI

@main
struct PyllsApp: App {
#if os(macOS)
    @NSApplicationDelegateAdaptor(PyllsMacAppDelegate.self) private var appDelegate
    @StateObject private var kidLock = MacKidLock.shared
#endif
    @StateObject private var appModel = AppModel()
    @StateObject private var launcher = LauncherStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
#if DEBUG
        // CI screenshots: `-PyllsAgeGroup little|kids|tweens` picks the Home layout.
        if let group = DebugLaunch.ageGroup {
            UserDefaults.standard.set(group.rawValue, forKey: AgeGroup.storageKey)
        }
#endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appModel)
                .environmentObject(launcher)
                .onAppear { PyllotLinkAgent.shared.start(launcher: launcher) }
                .onChange(of: scenePhase) { phase in
                    // Poll the relay as soon as Pylls comes back to the foreground.
                    if phase == .active { PyllotLinkAgent.shared.sync() }
                }
#if os(macOS)
                .frame(minWidth: 520, minHeight: 760)
                .sheet(isPresented: $kidLock.quitGatePresented) {
                    MacQuitGateView()
                        .interactiveDismissDisabled()
                }
                .onAppear { MacKidLock.shared.apply() }
#endif
        }
    }
}

/// Pylls has no tab bar: Home is the root; Search is pushed from its tile,
/// Ask Pyll opens from the bottom bar, and Grown-ups opens from the lock button.
struct RootView: View {
    @State private var showStartup = StartupAnimation.shouldPlay

    var body: some View {
        ZStack {
            HomeView()
                .tint(PyllsTheme.band)
            if showStartup {
                StartupAnimationView { showStartup = false }
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
    }
}

/// Debug-only launch options used by CI screenshots, e.g. `-PyllsStartScreen search`.
enum DebugLaunch {
    /// `-PyllsSearchQuery harry` pre-fills Search (CI screenshots).
    static var searchQuery: String? {
#if DEBUG
        UserDefaults.standard.string(forKey: "PyllsSearchQuery")
#else
        nil
#endif
    }

    /// `-PyllsAgeGroup little|kids|tweens` (CI screenshots).
    static var ageGroup: AgeGroup? {
#if DEBUG
        AgeGroup(rawValue: UserDefaults.standard.string(forKey: "PyllsAgeGroup") ?? "")
#else
        nil
#endif
    }

    /// `-PyllsScreenshotAppSearch lingokids` opens Grown-ups → Add App with that search.
    static var appSearch: String? {
#if DEBUG
        UserDefaults.standard.string(forKey: "PyllsScreenshotAppSearch")
#else
        nil
#endif
    }

    /// `-PyllsForceDual YES` shows two launchers side by side on any screen.
    static var forceDual: Bool {
#if DEBUG
        UserDefaults.standard.bool(forKey: "PyllsForceDual")
#else
        false
#endif
    }

    /// `-PyllsScreenshotGift YES` shows Gift mode's present (CI screenshots); it never turns Gift mode off.
    static var screenshotGift: Bool {
#if DEBUG
        UserDefaults.standard.bool(forKey: "PyllsScreenshotGift")
#else
        false
#endif
    }

    /// `-PyllsScreenshotGiftOpened YES` starts Gift mode already unwrapped (confetti).
    static var screenshotGiftOpened: Bool {
#if DEBUG
        UserDefaults.standard.bool(forKey: "PyllsScreenshotGiftOpened")
#else
        false
#endif
    }

    /// `-PyllsScreenshotHolidaySample YES` fills the tree, wish list, and Santa letter with sample entries.
    static var holidaySample: Bool {
#if DEBUG
        UserDefaults.standard.bool(forKey: "PyllsScreenshotHolidaySample")
#else
        false
#endif
    }

    /// `-PyllsScreenshotGrownUpsHoliday YES` scrolls Grown-ups to its Christmas sections.
    static var grownUpsHoliday: Bool {
#if DEBUG
        UserDefaults.standard.bool(forKey: "PyllsScreenshotGrownUpsHoliday")
#else
        false
#endif
    }

    /// `-PyllsScreenshotGrownUpsPyllot YES` scrolls Grown-ups to its Pyllot (sync) section.
    static var grownUpsPyllot: Bool {
#if DEBUG
        UserDefaults.standard.bool(forKey: "PyllsScreenshotGrownUpsPyllot")
#else
        false
#endif
    }

    /// `-PyllsScreenshotRecorder YES` opens My Voice from Ask Pyll (CI screenshots).
    static var screenshotRecorder: Bool {
#if DEBUG
        UserDefaults.standard.bool(forKey: "PyllsScreenshotRecorder")
#else
        false
#endif
    }

    static var startScreen: String? {
#if DEBUG
        UserDefaults.standard.string(forKey: "PyllsStartScreen")
#else
        nil
#endif
    }
}

#if DEBUG
extension DebugLaunch {
    /// `-PyllsScreenshotUnlocked YES` skips the parent gate so CI can screenshot the
    /// Grown-ups area. Compiled into Debug builds only; Release has no such switch.
    static var screenshotUnlocked: Bool {
        UserDefaults.standard.bool(forKey: "PyllsScreenshotUnlocked")
    }

    /// `-PyllsScreenshotGame lingokids` simulates tapping that game on the Games screen.
    static var screenshotGame: String? {
        UserDefaults.standard.string(forKey: "PyllsScreenshotGame")
    }

    /// `-PyllsScreenshotGamesManager little` opens Grown-ups → Games for that group.
    static var screenshotGamesManager: AgeGroup? {
        AgeGroup(rawValue: UserDefaults.standard.string(forKey: "PyllsScreenshotGamesManager") ?? "")
    }

    /// `-PyllsScreenshotTimesUp YES` shows the "Time's up!" screen.
    static var screenshotTimesUp: Bool {
        UserDefaults.standard.bool(forKey: "PyllsScreenshotTimesUp")
    }
}
#endif
