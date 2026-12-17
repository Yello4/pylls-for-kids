import SwiftUI

// MARK: - Curated games

/// A kid-safe game from an official source. Web games open in Pylls' in-app web view;
/// app games launch through their URL scheme, with their App Store page as the fallback.
/// App Store ids here were checked with the iTunes lookup API.
struct CuratedGame: Identifiable, Hashable, Sendable {
    let name: String
    let source: String
    /// A website, an app URL scheme (e.g. "lingokids://"), or an App Store page.
    let urlString: String
    let fallbackURLString: String?
    let appStoreID: Int?
    let symbol: String
    let colorIndex: Int
    var assetName: String? = nil
    let groups: [AgeGroup]

    var id: String { name }
    var isApp: Bool { appStoreID != nil }

    func makeGame() -> KidAppShortcut {
        KidAppShortcut(name: name, urlString: urlString, symbol: symbol, colorIndex: colorIndex,
                       assetName: assetName, fallbackURLString: fallbackURLString,
                       appStoreID: appStoreID)
    }
}

enum GameCatalog {
    static func appStoreURL(_ id: Int) -> String { "https://apps.apple.com/us/app/id\(id)" }

    static let all: [CuratedGame] = [
        // Lingokids (iTunes lookup: 1002043426, Monkimun Inc).
        // Not installed: the Lingokids website opens inside Pylls.
        CuratedGame(name: "Lingokids", source: "Lingokids app",
                    urlString: "lingokids://", fallbackURLString: "https://lingokids.com",
                    appStoreID: 1002043426, symbol: "star.fill", colorIndex: 4,
                    assetName: "app-lingokids", groups: [.little, .kids]),
        CuratedGame(name: "PBS KIDS Games", source: "pbskids.org/games",
                    urlString: "https://pbskids.org/games", fallbackURLString: nil,
                    appStoreID: nil, symbol: "gamecontroller.fill", colorIndex: LauncherPalette.royalBlue,
                    groups: [.little, .kids, .tweens]),
        // PBS KIDS Games app (iTunes lookup: 1050773989, PBS Kids). No public URL scheme,
        // so it opens its App Store page inside Pylls.
        CuratedGame(name: "PBS KIDS Games App", source: "PBS KIDS app",
                    urlString: appStoreURL(1050773989), fallbackURLString: nil,
                    appStoreID: 1050773989, symbol: "app.badge.fill", colorIndex: 2,
                    groups: [.little, .kids]),
        CuratedGame(name: "Sesame Street Games", source: "sesamestreet.org/games",
                    urlString: "https://www.sesamestreet.org/games", fallbackURLString: nil,
                    appStoreID: nil, symbol: "face.smiling.fill", colorIndex: 4,
                    groups: [.little, .kids]),
        CuratedGame(name: "Nat Geo Kids Games", source: "kids.nationalgeographic.com/games",
                    urlString: "https://kids.nationalgeographic.com/games", fallbackURLString: nil,
                    appStoreID: nil, symbol: "globe.americas.fill", colorIndex: 4,
                    groups: [.kids, .tweens]),
        // Toca Boca World (iTunes lookup: 1208138685, Toca Boca AB).
        CuratedGame(name: "Toca Boca World", source: "Toca Boca app",
                    urlString: "tocaworld://", fallbackURLString: appStoreURL(1208138685),
                    appStoreID: 1208138685, symbol: "house.fill", colorIndex: 5,
                    assetName: "app-tocaboca", groups: [.kids, .tweens]),
        CuratedGame(name: "ABCya", source: "abcya.com",
                    urlString: "https://www.abcya.com", fallbackURLString: nil,
                    appStoreID: nil, symbol: "textformat.abc", colorIndex: 2,
                    groups: [.little, .kids]),
        CuratedGame(name: "Coolmath Games", source: "coolmathgames.com",
                    urlString: "https://www.coolmathgames.com", fallbackURLString: nil,
                    appStoreID: nil, symbol: "function", colorIndex: 1,
                    groups: [.tweens]),
        // Toca Boca Jr (iTunes lookup: 943869618). No public URL scheme.
        CuratedGame(name: "Toca Boca Jr", source: "Toca Boca app",
                    urlString: appStoreURL(943869618), fallbackURLString: nil,
                    appStoreID: 943869618, symbol: "fork.knife", colorIndex: 1,
                    groups: [.little]),
        CuratedGame(name: "Toca Boca", source: "tocaboca.com",
                    urlString: "https://www.tocaboca.com", fallbackURLString: nil,
                    appStoreID: nil, symbol: "paintpalette.fill", colorIndex: 3,
                    groups: [.tweens])
    ]

    /// Holiday-only games. They show on every age group's Games screen while the
    /// holiday theme is on (Auto: Dec 1 – Jan 1) and disappear on their own afterwards.
    /// They are not saved to the kid's list, so grown-ups don't have to remove them.
    static let holiday: [CuratedGame] = [
        // NORAD Tracks Santa: official site, daily-unlock games in December,
        // live Santa tracking on Dec 24.
        CuratedGame(name: "NORAD Tracks Santa", source: "noradsanta.org",
                    urlString: "https://www.noradsanta.org", fallbackURLString: nil,
                    appStoreID: nil, symbol: "sparkles", colorIndex: LauncherPalette.royalBlue,
                    assetName: "game-noradsanta", groups: [.little, .kids, .tweens])
    ]

    static let holidayDomains = ["noradsanta.org"]

    /// Built once so the tiles keep stable ids between redraws.
    private static let holidayShortcuts: [(CuratedGame, KidAppShortcut)] =
        holiday.map { ($0, $0.makeGame()) }

    /// Holiday games for this age group, skipping any the kid's list already has.
    static func seasonalGames(for group: AgeGroup, existing: [KidAppShortcut]) -> [KidAppShortcut] {
        guard HolidayTheme.isActiveNow else { return [] }
        return holidayShortcuts.compactMap { curated, shortcut in
            guard curated.groups.contains(group) else { return nil }
            let duplicate = existing.contains {
                $0.urlString == shortcut.urlString || $0.name.caseInsensitiveCompare(shortcut.name) == .orderedSame
            }
            return duplicate ? nil : shortcut
        }
    }

    /// First-run Games screens, one list per age group.
    static func defaultGames() -> [String: [KidAppShortcut]] {
        var result: [String: [KidAppShortcut]] = [:]
        for group in AgeGroup.allCases {
            result[group.rawValue] = all.filter { $0.groups.contains(group) }.map { $0.makeGame() }
        }
        return result
    }
}

// MARK: - Kid Games screen

struct GamesView: View {
    @EnvironmentObject private var library: LauncherStore
    @ObservedObject var opener: LinkOpener
    let ageGroup: AgeGroup

    @Environment(\.dismiss) private var dismiss

    private var columns: [GridItem] {
        let count = ageGroup == .tweens ? 3 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 22), count: count)
    }

    var body: some View {
        let saved = library.games(for: ageGroup)
        let games = GameCatalog.seasonalGames(for: ageGroup, existing: saved) + saved
        ScrollView {
            VStack(spacing: 20) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(PyllsTheme.band)
                            .frame(width: 44, height: 44)
                            .background(Color.white, in: Circle())
                            .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to Home")
                    Spacer()
                }
                OutlinedText("Games", size: 48)
                if games.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(PyllsTheme.band)
                        Text("NO GAMES YET")
                            .font(PyllsTheme.heavy(18))
                            .foregroundStyle(PyllsTheme.ink)
                        Text("A grown-up can add games with the lock button.")
                            .font(.subheadline)
                            .foregroundStyle(Color(white: 0.35))
                    }
                    .padding(.top, 40)
                } else {
                    LazyVGrid(columns: columns, spacing: 22) {
                        ForEach(games) { game in
                            Button {
                                opener.openGame(game)
                            } label: {
                                VStack(spacing: 8) {
                                    ShortcutIconView(shortcut: game, santaHat: true)
                                        .frame(maxWidth: ageGroup == .tweens ? 96 : 150)
                                    Text(ageGroup == .tweens ? game.name : game.name.uppercased())
                                        .font(ageGroup == .tweens ? Font.system(size: 13, weight: .semibold, design: .rounded) : PyllsTheme.heavy(16))
                                        .foregroundStyle(PyllsTheme.ink)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2)
                                        .minimumScaleFactor(0.8)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(game.name)
                        }
                    }
                    .frame(maxWidth: 560)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .frame(maxWidth: .infinity)
        }
        .background(PyllsTheme.cream.ignoresSafeArea())
#if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
#endif
        .onAppear {
#if DEBUG
            // `-PyllsScreenshotGame lingokids` simulates a tap on that game (CI screenshots).
            if let name = DebugLaunch.screenshotGame,
               let game = games.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    opener.openGame(game)
                }
            }
#endif
        }
    }
}

// MARK: - Grown-ups → Games

struct GamesManagerView: View {
    @EnvironmentObject private var store: LauncherStore
    @State var group: AgeGroup
    @State private var showingWeb = false
    @State private var showingAppStore = false
    @State private var showingCurated = false

    var body: some View {
        let games = store.games(for: group)
        List {
            Section {
                Picker("Age group", selection: $group) {
                    ForEach(AgeGroup.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Each age group has its own Games screen. Drag to reorder; swipe to remove.")
            }

            Section {
                if games.isEmpty {
                    Text("No games for \(group.title) yet.").foregroundStyle(.secondary)
                }
                ForEach(games) { game in
                    HStack(spacing: 12) {
                        ShortcutIconView(shortcut: game)
                            .frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(game.name).font(.headline)
                            Text(detail(for: game))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
#if os(macOS)
                        Button(role: .destructive) { store.removeGame(game, from: group) } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(game.name)")
#endif
                    }
                    .contextMenu {
                        Button("Remove", role: .destructive) { store.removeGame(game, from: group) }
                    }
                }
                .onDelete { offsets in
                    offsets.map { games[$0] }.forEach { store.removeGame($0, from: group) }
                }
                .onMove { source, destination in
                    store.moveGames(in: group, fromOffsets: source, toOffset: destination)
                }
            } header: {
                Text("\(group.title) games (\(games.count))")
            }

            Section("Add a game") {
                Button { showingCurated = true } label: {
                    Label("Curated kid-safe games", systemImage: "checkmark.seal.fill")
                }
                Button { showingAppStore = true } label: {
                    Label("App Store game", systemImage: "app.badge.fill")
                }
                Button { showingWeb = true } label: {
                    Label("Web game (address)", systemImage: "globe")
                }
            }
        }
        .navigationTitle("Games")
#if os(iOS)
        .toolbar { ToolbarItem(placement: .primaryAction) { EditButton() } }
#endif
        .sheet(isPresented: $showingWeb) {
            AddWebGameView { store.addGame($0, to: group) }
        }
        .sheet(isPresented: $showingAppStore) {
            AddAppStoreGameView(group: group).environmentObject(store)
        }
        .sheet(isPresented: $showingCurated) {
            CuratedGamesView(group: group).environmentObject(store)
        }
    }

    private func detail(for game: KidAppShortcut) -> String {
        if game.appStoreID != nil {
            return game.urlString.hasPrefix("http") ? "App · opens its App Store page" : "App · \(game.urlString)"
        }
        return game.urlString
    }
}

struct CuratedGamesView: View {
    @EnvironmentObject private var store: LauncherStore
    @Environment(\.dismiss) private var dismiss
    let group: AgeGroup

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(GameCatalog.all) { item in
                        let added = store.hasGame(named: item.name, urlString: item.urlString, in: group)
                        HStack(spacing: 12) {
                            ShortcutIconView(shortcut: item.makeGame())
                                .frame(width: 40, height: 40)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name).font(.headline)
                                Text(item.source + (item.groups.contains(group) ? " · suggested for \(group.title)" : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                store.addGame(item.makeGame(), to: group)
                            } label: {
                                if added {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.green)
                                } else {
                                    Text("Add").fontWeight(.semibold)
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(added)
                        }
                    }
                } footer: {
                    Text("From official sources: PBS KIDS, Sesame Street, National Geographic Kids, Toca Boca, Lingokids, ABCya, and Coolmath Games.")
                }
            }
            .navigationTitle("Curated games")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
#if os(macOS)
        .frame(minWidth: 480, minHeight: 520)
#endif
    }
}

struct AddWebGameView: View {
    let onSave: (KidAppShortcut) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var colorIndex = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name shown to your child", text: $name)
                    TextField("Game address, e.g. pbskids.org/games", text: $address)
                        .autocorrectionDisabled()
#if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
#endif
                } footer: {
                    Text("Web games open inside Pylls.")
                }
                Section("Tile color") { ColorSwatchPicker(colorIndex: $colorIndex) }
            }
            .formStyle(.grouped)
            .navigationTitle("Add Web Game")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let url = AddWebsiteView.normalized(address) else { return }
                        onSave(KidAppShortcut(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                              urlString: url.absoluteString, symbol: "gamecontroller.fill",
                                              colorIndex: colorIndex))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || AddWebsiteView.normalized(address) == nil)
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 440, minHeight: 360)
#endif
    }
}

/// App Store search limited to games (genre 6014), using the iTunes Search API.
struct AddAppStoreGameView: View {
    @EnvironmentObject private var store: LauncherStore
    @Environment(\.dismiss) private var dismiss
    let group: AgeGroup

    @State private var query = ""
    @State private var results: [AppStoreResult] = []
    @State private var searching = false
    @State private var message: String?
    @State private var addingID: Int?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Search App Store games", text: $query)
                            .autocorrectionDisabled()
                            .onSubmit { Task { await search() } }
                        Button("Search") { Task { await search() } }
                            .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } footer: {
                    Text("Only apps in the App Store’s Games category are shown.")
                }
                if searching { ProgressView() }
                if let message { Text(message).foregroundStyle(.secondary) }
                ForEach(results) { result in
                    let added = store.games(for: group).contains { $0.appStoreID == result.trackId }
                    HStack(spacing: 12) {
                        RemoteIcon(url: result.smallArtworkURL, size: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.trackName).font(.headline).lineLimit(2)
                            Text([result.sellerName, result.contentAdvisoryRating.map { "Rated \($0)" }]
                                    .compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if addingID == result.trackId {
                            ProgressView()
                        } else {
                            Button {
                                Task { await add(result) }
                            } label: {
                                if added {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.green)
                                } else {
                                    Text("Add").fontWeight(.semibold)
                                }
                            }
                            .buttonStyle(.bordered)
                            .disabled(added)
                        }
                    }
                }
            }
            .navigationTitle("App Store games")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
#if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
#endif
    }

    @MainActor
    private func search() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        searching = true
        message = nil
        do {
            results = try await AppStoreSearch.searchGames(term)
            if results.isEmpty { message = "No games found for “\(term)”." }
        } catch {
            results = []
            message = "Couldn’t reach the App Store. Check the internet connection and try again."
        }
        searching = false
    }

    @MainActor
    private func add(_ result: AppStoreResult) async {
        addingID = result.trackId
        let icon = await AppStoreSearch.cacheIcon(from: result.artworkURL)
        let storeURL = result.trackViewUrl ?? GameCatalog.appStoreURL(result.trackId)
        let scheme = result.catalogEntry?.scheme
        let game = KidAppShortcut(name: result.catalogEntry?.name ?? result.trackName,
                                  urlString: scheme.map { "\($0)://" } ?? storeURL,
                                  symbol: "gamecontroller.fill", colorIndex: 0,
                                  tileImageFilename: icon,
                                  fallbackURLString: scheme == nil ? nil : storeURL,
                                  appStoreID: result.trackId)
        store.addGame(game, to: group)
        addingID = nil
    }
}
