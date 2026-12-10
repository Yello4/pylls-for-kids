import SwiftUI
#if canImport(SafariServices) && os(iOS)
import SafariServices
#endif

struct HomeView: View {
    @EnvironmentObject private var library: LauncherStore
    @State private var showingLaunchAlert = false
    @State private var launchMessage = ""
    @State private var websiteDestination: BrowserDestination?

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 16)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Welcome to Pylls")
                            .font(.largeTitle.bold())
                            .foregroundStyle(Color.pyllsInk)
                        Text("Pick something fun to open")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                    if library.shortcuts.isEmpty {
                        emptyState
                    } else {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(library.shortcuts) { shortcut in
                                Button {
                                    launch(shortcut)
                                } label: {
                                    ShortcutTile(shortcut: shortcut)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Text("Ask a grown-up if you need help.")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
                .padding()
            }
            .background(
                LinearGradient(
                    colors: [Color(red: 0.91, green: 0.96, blue: 1.0), Color(red: 0.98, green: 0.95, blue: 1.0)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
            )
            .navigationTitle("Pylls")
        }
#if os(iOS)
        .sheet(item: $websiteDestination) { destination in
            InAppBrowserView(url: destination.url)
                .ignoresSafeArea()
        }
#endif
        .alert("Can’t open this app", isPresented: $showingLaunchAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(launchMessage)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.grid.2x2.fill")
                .font(.system(size: 48, weight: .medium))
                .foregroundStyle(Color(red: 0.35, green: 0.57, blue: 0.84))
                .padding(22)
                .background(.white.opacity(0.85), in: Circle())

            Text("Your apps will show up here")
                .font(.title3.bold())
                .foregroundStyle(Color.pyllsInk)
            Text("A grown-up can add shortcuts in the Grown-ups tab.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 270)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private func launch(_ shortcut: KidAppShortcut) {
        guard let url = URL(string: shortcut.urlString) else {
            launchMessage = "The link for \(shortcut.name) isn’t valid. Ask a grown-up to check it in the Grown-ups tab."
            showingLaunchAlert = true
            return
        }

#if os(iOS)
        if URLLauncher.isWebsite(url) {
            websiteDestination = BrowserDestination(url: url)
            return
        }
#endif

        // On macOS, websites open in the default browser via the same call.
        URLLauncher.openAppLink(url) { success in
            if !success {
                launchMessage = "Check that \(shortcut.name) is installed and that its app link is correct. Apps only open links they support."
                showingLaunchAlert = true
            }
        }
    }
}

private struct BrowserDestination: Identifiable {
    let id = UUID()
    let url: URL
}

#if os(iOS)
private struct InAppBrowserView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) { }
}
#endif

struct ShortcutIconView: View {
    let shortcut: KidAppShortcut
    let size: CGFloat

    var body: some View {
        ZStack {
            LauncherPalette.color(at: shortcut.colorIndex)
            if let filename = shortcut.tileImageFilename,
               let image = ShortcutImageStore.image(named: filename) {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: shortcut.symbol)
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
        .shadow(color: LauncherPalette.color(at: shortcut.colorIndex).opacity(0.25), radius: 10, x: 0, y: 5)
    }
}

private struct ShortcutTile: View {
    let shortcut: KidAppShortcut

    var body: some View {
        VStack(spacing: 12) {
            ShortcutIconView(shortcut: shortcut, size: 76)

            Text(shortcut.name)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(Color.pyllsInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 144)
        .background(.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 25, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).stroke(.white, lineWidth: 1.5))
        .shadow(color: .black.opacity(0.06), radius: 12, x: 0, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
    }
}

extension Color {
    /// Dark navy text used on the light Home gradient.
    static let pyllsInk = Color(red: 0.12, green: 0.20, blue: 0.34)
}
