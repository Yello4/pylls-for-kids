import SwiftUI

@main
struct PyllsApp: App {
#if os(macOS)
    @NSApplicationDelegateAdaptor(PyllsMacAppDelegate.self) private var appDelegate
    @StateObject private var kidLock = MacKidLock.shared
#endif
    @StateObject private var appModel = AppModel()
    @StateObject private var launcher = LauncherStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appModel)
                .environmentObject(launcher)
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
    var body: some View {
        HomeView()
            .tint(PyllsTheme.band)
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

    static var startScreen: String? {
#if DEBUG
        UserDefaults.standard.string(forKey: "PyllsStartScreen")
#else
        nil
#endif
    }
}
