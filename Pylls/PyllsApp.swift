import SwiftUI

@main
struct PyllsApp: App {
    @StateObject private var appModel = AppModel()
    @StateObject private var launcher = LauncherStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appModel)
                .environmentObject(launcher)
#if os(macOS)
                .frame(minWidth: 520, minHeight: 620)
#endif
        }
    }
}

struct RootView: View {
    @State private var selection = DebugLaunch.startScreen ?? "home"

    var body: some View {
        TabView(selection: $selection) {
            HomeView()
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag("home")

            AIView()
                .tabItem { Label("Ask Pyll", systemImage: "sparkles") }
                .tag("ask")

            ParentGateView()
                .tabItem { Label("Grown-ups", systemImage: "lock.fill") }
                .tag("grownups")
        }
        .tint(.blue)
    }
}

/// Debug-only launch options used by CI screenshots, e.g. `-PyllsStartScreen search`.
enum DebugLaunch {
    static var startScreen: String? {
#if DEBUG
        UserDefaults.standard.string(forKey: "PyllsStartScreen")
#else
        nil
#endif
    }
}
