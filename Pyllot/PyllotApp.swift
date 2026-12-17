import SwiftUI

@main
struct PyllotApp: App {
    @StateObject private var store = PyllotStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            PyllotRootView()
                .environmentObject(store)
                .tint(PyllotTheme.band)
                .onAppear {
                    store.start()
                    if !PyllotDebug.sample && !PlaypodSyncSettings.debugLocalOff { PyllotStore.requestNotificationPermission() }
                }
                .onChange(of: scenePhase) { phase in
                    // Check for news from Pylls as soon as Pyllot comes to the foreground.
                    if phase == .active { store.sync() }
                }
#if os(macOS)
                .frame(minWidth: 520, minHeight: 720)
#endif
        }
    }
}

enum PyllotRoute: Hashable {
    case kid(String)
    case pair
    case settings
    case report(String)
    case chores(String)
    case schedule(String)
    case customize(String)
}

struct PyllotRootView: View {
    @EnvironmentObject private var store: PyllotStore
    @State private var path: [PyllotRoute] = PyllotRootView.debugPath()

    var body: some View {
        NavigationStack(path: $path) {
            PyllotHomeView(path: $path)
                .navigationDestination(for: PyllotRoute.self) { route in
                    switch route {
                    case .kid(let id): KidDetailView(deviceID: id, path: $path)
                    case .pair: PairKidView(path: $path)
                    case .settings: PyllotSettingsView()
                    case .report(let id): WeeklyReportView(deviceID: id)
                    case .chores(let id): ChoresView(deviceID: id)
                    case .schedule(let id): DowntimeScheduleView(deviceID: id)
                    case .customize(let id): CustomizeKidView(deviceID: id)
                    }
                }
        }
    }

    @MainActor static func debugPath() -> [PyllotRoute] {
        guard let screen = PyllotDebug.screen else { return [] }
        let kids = PyllotStore.shared.kids
        let index = min(max(0, PyllotDebug.kidIndex), max(0, kids.count - 1))
        switch screen {
        case "kid", "requests", "kid-settings":
            return kids.isEmpty ? [] : [.kid(kids[index].deviceID)]
        case "report": return kids.isEmpty ? [] : [.kid(kids[index].deviceID), .report(kids[index].deviceID)]
        case "chores": return kids.isEmpty ? [] : [.kid(kids[index].deviceID), .chores(kids[index].deviceID)]
        case "schedule": return kids.isEmpty ? [] : [.kid(kids[index].deviceID), .schedule(kids[index].deviceID)]
        case "customize": return kids.isEmpty ? [] : [.kid(kids[index].deviceID), .customize(kids[index].deviceID)]
        case "pair": return [.pair]
        case "settings": return [.settings]
        default: return []
        }
    }
}
