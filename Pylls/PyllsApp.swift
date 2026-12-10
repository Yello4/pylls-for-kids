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
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Home", systemImage: "house.fill") }

            AIView()
                .tabItem { Label("Ask Pyll", systemImage: "sparkles") }

            ParentGateView()
                .tabItem { Label("Grown-ups", systemImage: "lock.fill") }
        }
        .tint(.blue)
    }
}
