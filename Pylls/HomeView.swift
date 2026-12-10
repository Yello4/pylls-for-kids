import SwiftUI
#if os(iOS)
import SafariServices
#endif

/// Opens shortcuts and books: Pylls' own links (Search), websites (in-app on iOS,
/// default browser on Mac), and app links (URL schemes).
@MainActor
final class LinkOpener: ObservableObject {
    @Published var websiteDestination: BrowserDestination?
    @Published var showingSearch = false
    @Published var alertMessage: String?

    func open(_ urlString: String, name: String) {
        if PyllsLink.isSearch(urlString) {
            showingSearch = true
            return
        }

        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            alertMessage = "The link for \(name) isn’t valid. Ask a grown-up to check it in the Grown-ups area."
            return
        }

#if os(iOS)
        if URLLauncher.isWebsite(url) {
            websiteDestination = BrowserDestination(url: url)
            return
        }
#endif

        // On macOS, websites open in the default browser through the same call.
        URLLauncher.openAppLink(url) { [weak self] success in
            if !success {
                self?.alertMessage = "Check that \(name) is installed and that its app link is correct. Apps only open links they support."
            }
        }
    }
}

struct BrowserDestination: Identifiable {
    let id = UUID()
    let url: URL
}

struct HomeView: View {
    @EnvironmentObject private var library: LauncherStore
    @EnvironmentObject private var model: AppModel
    @StateObject private var opener = LinkOpener()
    @AppStorage(PyllsSettingsKeys.childName) private var childName = PyllsSettingsKeys.defaultChildName
    @State private var showingGrownUps = false
    @State private var showingAsk = false

    private let columns = [GridItem(.flexible(), spacing: 24), GridItem(.flexible(), spacing: 24)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    header
                    greeting

                    if library.shortcuts.isEmpty {
                        emptyState
                    } else {
                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(library.shortcuts) { shortcut in
                                Button {
                                    opener.open(shortcut.urlString, name: shortcut.name)
                                } label: {
                                    HomeTile(shortcut: shortcut)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(shortcut.name)
                            }
                        }
                        .frame(maxWidth: 520)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .background(PyllsTheme.cream.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                AskPyllBar { showingAsk = true }
            }
#if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
#endif
            .navigationDestination(isPresented: $opener.showingSearch) {
                SearchView(opener: opener) { showingAsk = true }
            }
        }
#if os(iOS)
        .sheet(item: $opener.websiteDestination) { destination in
            InAppBrowserView(url: destination.url)
                .ignoresSafeArea()
        }
#endif
        .sheet(isPresented: $showingAsk) {
            AskPyllSheet()
        }
        .sheet(isPresented: $showingGrownUps) {
            GrownUpsSheet()
                .environmentObject(model)
                .environmentObject(library)
        }
        .onAppear(perform: applyDebugStartScreen)
        .alert("Can’t open this", isPresented: Binding(
            get: { opener.alertMessage != nil },
            set: { if !$0 { opener.alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) { opener.alertMessage = nil }
        } message: {
            Text(opener.alertMessage ?? "")
        }
    }

    private func applyDebugStartScreen() {
        switch DebugLaunch.startScreen {
        case "search": opener.showingSearch = true
        case "ask": showingAsk = true
        case "grownups": showingGrownUps = true
        default: break
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            PyllLogo()
                .frame(width: 64, height: 38)
            Text("PYLLS")
                .font(.system(size: 34, weight: .light))
                .tracking(1)
                .foregroundStyle(PyllsTheme.ink)
            Spacer()
            Button {
                showingGrownUps = true
            } label: {
                Image(systemName: "lock.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 84, height: 84)
                    .background(PyllsTheme.lockBlue, in: Circle())
                    .shadow(color: Color(red: 0.55, green: 0.40, blue: 0.95).opacity(0.35), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Grown-ups")
            .accessibilityHint("Opens parent settings, protected by a PIN")
        }
    }

    private var greeting: some View {
        TimelineView(.everyMinute) { context in
            Text(Self.greeting(for: context.date, name: childName))
                .font(PyllsTheme.heavy(40))
                .foregroundStyle(PyllsTheme.ink)
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity)
        }
    }

    static func greeting(for date: Date, name: String) -> String {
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

    private var emptyState: some View {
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

private struct HomeTile: View {
    let shortcut: KidAppShortcut

    var body: some View {
        VStack(spacing: 10) {
            ShortcutIconView(shortcut: shortcut)
                .frame(maxWidth: 150)
            Text(shortcut.name.uppercased())
                .font(PyllsTheme.heavy(17))
                .foregroundStyle(PyllsTheme.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(minHeight: 44, alignment: .top)
        }
        .contentShape(Rectangle())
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
