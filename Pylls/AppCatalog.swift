import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// A popular kids app. iOS can't list installed apps, so Pylls checks each known URL
/// scheme with canOpenURL (schemes are declared in LSApplicationQueriesSchemes).
/// Apps without a known public scheme are App-Store-only: Pylls opens their App Store page.
struct KidAppCatalogEntry: Identifiable, Hashable, Sendable {
    let name: String
    /// URL scheme without "://", or nil when none is publicly known.
    let scheme: String?
    let appStoreID: Int
    let symbol: String
    let colorIndex: Int
    var assetName: String? = nil

    var id: Int { appStoreID }
    var appStoreURL: String { "https://apps.apple.com/us/app/id\(appStoreID)" }
    var launchURL: String { scheme.map { "\($0)://" } ?? appStoreURL }

    func makeShortcut(tileImageFilename: String? = nil) -> KidAppShortcut {
        KidAppShortcut(name: name, urlString: launchURL, symbol: symbol, colorIndex: colorIndex,
                       tileImageFilename: tileImageFilename, assetName: assetName,
                       fallbackURLString: scheme == nil ? nil : appStoreURL, appStoreID: appStoreID)
    }

    /// Keep in sync with LSApplicationQueriesSchemes in Pylls/Info.plist.
    static let all: [KidAppCatalogEntry] = [
        .init(name: "YouTube Kids", scheme: "youtubekids", appStoreID: 936971630, symbol: "play.rectangle.fill", colorIndex: LauncherPalette.red, assetName: "tile-youtubekids"),
        .init(name: "PBS KIDS Video", scheme: "pbskidsvideo", appStoreID: 435138734, symbol: "tv.fill", colorIndex: LauncherPalette.royalBlue, assetName: "tile-pbskids"),
        .init(name: "PBS KIDS Games", scheme: nil, appStoreID: 1050773989, symbol: "gamecontroller.fill", colorIndex: 2),
        .init(name: "Lingokids", scheme: "lingokids", appStoreID: 1002043426, symbol: "star.fill", colorIndex: 4, assetName: "app-lingokids"),
        .init(name: "Toca Boca World", scheme: "tocaworld", appStoreID: 1208138685, symbol: "house.fill", colorIndex: 5, assetName: "app-tocaboca"),
        .init(name: "Khan Academy Kids", scheme: nil, appStoreID: 1378467217, symbol: "graduationcap.fill", colorIndex: 0),
        .init(name: "Khan Academy", scheme: "khanacademy", appStoreID: 469863705, symbol: "graduationcap.fill", colorIndex: 2),
        .init(name: "Duolingo ABC", scheme: nil, appStoreID: 1440502568, symbol: "textformat.abc", colorIndex: 2),
        .init(name: "Duolingo", scheme: "duolingo", appStoreID: 570060128, symbol: "bubble.left.and.bubble.right.fill", colorIndex: 2),
        .init(name: "Epic", scheme: nil, appStoreID: 719219382, symbol: "books.vertical.fill", colorIndex: 3),
        .init(name: "Netflix", scheme: "nflx", appStoreID: 363590051, symbol: "film.fill", colorIndex: LauncherPalette.red),
        .init(name: "Disney+", scheme: "disneyplus", appStoreID: 1446075923, symbol: "sparkles.tv.fill", colorIndex: LauncherPalette.royalBlue),
        .init(name: "Prime Video", scheme: "aiv", appStoreID: 545519333, symbol: "play.tv.fill", colorIndex: 0),
        .init(name: "Hulu", scheme: "hulu", appStoreID: 376510438, symbol: "tv.fill", colorIndex: 2),
        .init(name: "YouTube", scheme: "youtube", appStoreID: 544007664, symbol: "play.rectangle.fill", colorIndex: LauncherPalette.red),
        .init(name: "Minecraft", scheme: "minecraft", appStoreID: 479516143, symbol: "cube.fill", colorIndex: 2),
        .init(name: "Roblox", scheme: "roblox", appStoreID: 431946152, symbol: "gamecontroller.fill", colorIndex: 0),
        .init(name: "ScratchJr", scheme: nil, appStoreID: 895485086, symbol: "puzzlepiece.fill", colorIndex: 4),
        .init(name: "Sago Mini World", scheme: nil, appStoreID: 874425722, symbol: "pawprint.fill", colorIndex: 1),
        .init(name: "Endless Alphabet", scheme: nil, appStoreID: 591626572, symbol: "character.book.closed.fill", colorIndex: 3),
        .init(name: "Prodigy Math", scheme: nil, appStoreID: 950795722, symbol: "function", colorIndex: 3),
        .init(name: "Spotify Kids", scheme: nil, appStoreID: 1470209570, symbol: "music.note", colorIndex: 2),
        .init(name: "Spotify", scheme: "spotify", appStoreID: 324684580, symbol: "music.note", colorIndex: 2),
        .init(name: "GoNoodle", scheme: nil, appStoreID: 1050712293, symbol: "figure.dance", colorIndex: 1),
        .init(name: "Kiddopia", scheme: nil, appStoreID: 1223397201, symbol: "balloon.fill", colorIndex: 4),
        .init(name: "Apple Books", scheme: "ibooks", appStoreID: 364709193, symbol: "book.fill", colorIndex: 1)
    ]

    static func entry(forAppStoreID id: Int) -> KidAppCatalogEntry? {
        all.first { $0.appStoreID == id }
    }
}

enum InstalledAppCheck {
    /// True only when the scheme is declared in LSApplicationQueriesSchemes and an app handles it.
    @MainActor
    static func isInstalled(scheme: String?) -> Bool {
#if os(iOS)
        guard let scheme, let url = URL(string: "\(scheme)://") else { return false }
        return UIApplication.shared.canOpenURL(url)
#else
        guard let scheme, let url = URL(string: "\(scheme)://") else { return false }
        return NSWorkspace.shared.urlForApplication(toOpen: url) != nil
#endif
    }
}

// MARK: - App Store search (Apple's public iTunes Search API)

struct AppStoreResult: Identifiable, Decodable, Hashable, Sendable {
    let trackId: Int
    let trackName: String
    let sellerName: String?
    let bundleId: String?
    let trackViewUrl: String?
    let artworkUrl512: String?
    let artworkUrl100: String?
    let artworkUrl60: String?
    let contentAdvisoryRating: String?
    let primaryGenreId: Int?
    let genreIds: [String]?

    /// App Store "Games" genre.
    static let gamesGenreID = 6014
    var isGame: Bool {
        primaryGenreId == Self.gamesGenreID || (genreIds ?? []).contains(String(Self.gamesGenreID))
    }

    var id: Int { trackId }
    var artworkURL: URL? {
        (artworkUrl512 ?? artworkUrl100 ?? artworkUrl60).flatMap(URL.init(string:))
    }
    var smallArtworkURL: URL? {
        (artworkUrl100 ?? artworkUrl512 ?? artworkUrl60).flatMap(URL.init(string:))
    }
    var catalogEntry: KidAppCatalogEntry? { KidAppCatalogEntry.entry(forAppStoreID: trackId) }
}

enum AppStoreSearch {
    private struct Response: Decodable { let results: [AppStoreResult] }

    /// Games only (App Store genre 6014).
    static func searchGames(_ term: String) async throws -> [AppStoreResult] {
        try await search(term, genreID: AppStoreResult.gamesGenreID).filter(\.isGame)
    }

    static func search(_ term: String, genreID: Int? = nil) async throws -> [AppStoreResult] {
#if os(iOS)
        let entity = "software"
#else
        let entity = "macSoftware"
#endif
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "entity", value: entity),
            URLQueryItem(name: "country", value: "us"),
            URLQueryItem(name: "limit", value: "25")
        ]
        if let genreID {
            components.queryItems?.append(URLQueryItem(name: "genreId", value: String(genreID)))
        }
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        return try JSONDecoder().decode(Response.self, from: data).results
    }

    /// One app by its App Store id (for "Use the App Store icon").
    static func lookup(id: Int) async -> AppStoreResult? {
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=\(id)&country=us"),
              let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return (try? JSONDecoder().decode(Response.self, from: data))?.results.first
    }

    /// Downloads an icon and saves it as a tile picture. Returns its file name.
    static func cacheIcon(from url: URL?) async -> String? {
        guard let url, let response = try? await URLSession.shared.data(from: url),
              let jpeg = PlatformImageTools.optimizedJPEGData(from: response.0, maxDimension: 512) else { return nil }
        return ShortcutImageStore.save(jpeg)
    }
}

/// Small remote image for search results (AsyncImage needs iOS 15 / macOS 12, fine here).
struct RemoteIcon: View {
    let url: URL?
    var size: CGFloat = 48

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Color.pyllsSecondaryBackground
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}

struct InstalledBadge: View {
    var body: some View {
        Text("Installed")
            .font(.caption2.weight(.bold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.green, in: Capsule())
    }
}

// MARK: - Add App

/// Grown-ups → Add → App. Popular kids apps (with Installed badges), full App Store
/// search, a custom app link, and on Mac the apps in /Applications.
struct AddAppView: View {
    let initialQuery: String

    @EnvironmentObject private var store: LauncherStore
    @Environment(\.dismiss) private var dismiss
    @State private var query: String
    @State private var results: [AppStoreResult] = []
    @State private var searching = false
    @State private var searchError: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var installed: Set<Int> = []
    @State private var pendingResult: AppStoreResult?
    @State private var showingCustom = false
    @State private var lastAdded: String?

    init(initialQuery: String = "") {
        self.initialQuery = initialQuery
        _query = State(initialValue: initialQuery)
    }

    private var sortedCatalog: [KidAppCatalogEntry] {
        let list = KidAppCatalogEntry.all
        return list.filter { installed.contains($0.appStoreID) } + list.filter { !installed.contains($0.appStoreID) }
    }

    private func isAdded(_ id: Int, name: String) -> Bool {
        store.shortcuts.contains { $0.appStoreID == id || $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search the App Store", text: $query)
                            .autocorrectionDisabled()
                            .onSubmit { runSearch() }
                        if searching { ProgressView() }
                    }
                    if let searchError {
                        Text(searchError).font(.footnote).foregroundStyle(.red)
                    }
                    ForEach(results) { result in
                        searchRow(result)
                    }
                } header: {
#if os(iOS)
                    Text("App Store")
#else
                    Text("Mac App Store")
#endif
                } footer: {
                    if !results.isEmpty {
                        Text("Results from Apple’s App Store. Adding one makes a tile; it opens the app when Pylls knows its app link, otherwise its App Store page.")
                    }
                }

                if query.trimmingCharacters(in: .whitespaces).isEmpty || results.isEmpty {
#if os(macOS)
                    MacInstalledAppsSection(onAdded: { lastAdded = $0 })
#endif
                    Section {
                        ForEach(sortedCatalog) { entry in
                            catalogRow(entry)
                        }
                    } header: {
                        Text("Popular kids apps")
                    } footer: {
#if os(iOS)
                        Text("“Installed” means this iPhone or iPad can open that app. iOS doesn’t let apps see everything that’s installed, so apps marked App Store open their App Store page instead.")
#else
                        Text("These are iPhone and iPad apps; on a Mac most open in a browser or the App Store.")
#endif
                    }
                }

                Section {
                    Button {
                        showingCustom = true
                    } label: {
                        Label("Custom app (name + app link)", systemImage: "link.badge.plus")
                    }
                } footer: {
                    Text("For any app with a URL scheme, like myapp://. You can add a photo for its tile.")
                }
            }
            .navigationTitle("Add App")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                refreshInstalled()
                if !initialQuery.isEmpty && results.isEmpty { runSearch() }
            }
            .onChange(of: query) { newValue in
                searchTask?.cancel()
                let term = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard term.count >= 2 else {
                    results = []
                    searching = false
                    return
                }
                searchTask = Task {
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    guard !Task.isCancelled else { return }
                    await performSearch(term)
                }
            }
            .sheet(item: $pendingResult) { result in
                AddAppStoreResultView(result: result) { shortcut in
                    store.add(shortcut)
                    lastAdded = shortcut.name
                }
                .environmentObject(store)
            }
            .sheet(isPresented: $showingCustom) {
                AddShortcutView { shortcut, imageData in
                    store.add(shortcut, tileImageData: imageData)
                }
            }
            .overlay(alignment: .bottom) {
                if let lastAdded {
                    Text("Added \(lastAdded)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Color.black.opacity(0.75), in: Capsule())
                        .padding(.bottom, 20)
                        .task(id: lastAdded) {
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            self.lastAdded = nil
                        }
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 520, minHeight: 640)
#endif
    }

    private func refreshInstalled() {
        installed = Set(KidAppCatalogEntry.all.filter { InstalledAppCheck.isInstalled(scheme: $0.scheme) }.map(\.appStoreID))
    }

    private func runSearch() {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        searchTask?.cancel()
        searchTask = Task { await performSearch(term) }
    }

    @MainActor
    private func performSearch(_ term: String) async {
        searching = true
        searchError = nil
        do {
            let found = try await AppStoreSearch.search(term)
            guard !Task.isCancelled else { return }
            results = found
            if found.isEmpty { searchError = "No apps found for “\(term)”." }
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            searchError = "Couldn’t reach the App Store. Check the internet connection and try again."
        }
        searching = false
    }

    private func catalogRow(_ entry: KidAppCatalogEntry) -> some View {
        let added = isAdded(entry.appStoreID, name: entry.name)
        return HStack(spacing: 12) {
            ShortcutIconView(shortcut: entry.makeShortcut())
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name).font(.headline)
                HStack(spacing: 6) {
                    if installed.contains(entry.appStoreID) {
                        InstalledBadge()
                    } else {
                        Text(entry.scheme == nil ? "App Store page only" : "Not installed")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            addButton(added: added) {
                store.add(entry.makeShortcut())
                lastAdded = entry.name
            }
        }
    }

    private func searchRow(_ result: AppStoreResult) -> some View {
        let added = isAdded(result.trackId, name: result.trackName)
        let entry = result.catalogEntry
        return HStack(spacing: 12) {
            RemoteIcon(url: result.smallArtworkURL, size: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(result.trackName).font(.headline).lineLimit(2)
                Text([result.sellerName, result.contentAdvisoryRating.map { "Rated \($0)" }]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let entry, installed.contains(entry.appStoreID) {
                    InstalledBadge()
                }
            }
            Spacer()
            addButton(added: added) { pendingResult = result }
        }
    }

    private func addButton(added: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if added {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.green)
            } else {
                Text("Add").fontWeight(.semibold)
            }
        }
        .buttonStyle(.bordered)
        .disabled(added)
        .accessibilityLabel(added ? "Added" : "Add")
    }
}

/// Confirms an App Store result: the tile name, and an app link when Pylls doesn't know one.
struct AddAppStoreResultView: View {
    let result: AppStoreResult
    let onAdd: (KidAppShortcut) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var scheme: String
    @State private var showOnHome = true
    @State private var saving = false
    @State private var message: String?

    init(result: AppStoreResult, onAdd: @escaping (KidAppShortcut) -> Void) {
        self.result = result
        self.onAdd = onAdd
        _name = State(initialValue: result.catalogEntry?.name ?? result.trackName)
        _scheme = State(initialValue: result.catalogEntry?.scheme.map { "\($0)://" } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        RemoteIcon(url: result.artworkURL, size: 72)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(result.trackName).font(.headline)
                            if let seller = result.sellerName {
                                Text(seller).font(.caption).foregroundStyle(.secondary)
                            }
                            if let rating = result.contentAdvisoryRating {
                                Text("Rated \(rating)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("Tile") {
                    TextField("Name shown to your child", text: $name)
                    Toggle("Show on Home", isOn: $showOnHome)
                }
                Section {
                    TextField("App link (optional), e.g. myapp://", text: $scheme)
                        .autocorrectionDisabled()
#if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
#endif
                } header: {
                    Text("App link (URL scheme)")
                } footer: {
                    Text(result.catalogEntry?.scheme != nil
                         ? "Pylls knows this app’s link. If the app isn’t installed, its App Store page opens."
                         : "Optional. Without an app link, the tile opens this app’s App Store page.")
                }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add App")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else {
                        Button("Add") { Task { await add() } }
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 440, minHeight: 440)
#endif
    }

    @MainActor
    private func add() async {
        var link = scheme.trimmingCharacters(in: .whitespacesAndNewlines)
        if !link.isEmpty && !link.contains(":") { link += "://" }
        guard link.isEmpty || AddShortcutView.isValidURL(link) else {
            message = "That app link isn’t valid. Use something like myapp:// or leave it empty."
            return
        }
        saving = true
        let iconFile = await AppStoreSearch.cacheIcon(from: result.artworkURL)
        let storeURL = result.trackViewUrl ?? "https://apps.apple.com/us/app/id\(result.trackId)"
        var shortcut = KidAppShortcut(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            urlString: link.isEmpty ? storeURL : link,
            symbol: result.catalogEntry?.symbol ?? "app.fill",
            colorIndex: result.catalogEntry?.colorIndex ?? 0,
            tileImageFilename: iconFile,
            showOnHome: showOnHome,
            fallbackURLString: link.isEmpty ? nil : storeURL,
            appStoreID: result.trackId)
#if os(macOS)
        // If this Mac app is already installed, launch it directly.
        if let bundleID = result.bundleId,
           let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            shortcut.macBundleID = bundleID
            shortcut.macAppPath = appURL.path
        }
#endif
        onAdd(shortcut)
        saving = false
        dismiss()
    }
}

#if os(macOS)
/// A .app bundle found in /Applications or ~/Applications.
struct MacInstalledApp: Identifiable, Hashable {
    let url: URL
    let name: String
    let bundleID: String?
    var id: String { url.path }

    static func scan() -> [MacInstalledApp] {
        let fm = FileManager.default
        let roots = [URL(fileURLWithPath: "/Applications"),
                     fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        var seen = Set<String>()
        var apps: [MacInstalledApp] = []
        for root in roots {
            guard let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                          options: [.skipsHiddenFiles]) else { continue }
            for url in items where url.pathExtension == "app" {
                guard seen.insert(url.path).inserted else { continue }
                let bundle = Bundle(url: url)
                let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                apps.append(MacInstalledApp(url: url, name: name, bundleID: bundle?.bundleIdentifier))
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func makeShortcut() -> KidAppShortcut {
        KidAppShortcut(name: name, urlString: url.absoluteString, symbol: "app.fill", colorIndex: 0,
                       macAppPath: url.path, macBundleID: bundleID)
    }
}

struct MacAppIcon: View {
    let path: String
    var size: CGFloat = 40

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: path))
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
    }
}

struct MacInstalledAppsSection: View {
    let onAdded: (String) -> Void
    @EnvironmentObject private var store: LauncherStore
    @State private var apps: [MacInstalledApp] = []
    @State private var filter = ""

    private var filtered: [MacInstalledApp] {
        let term = filter.trimmingCharacters(in: .whitespaces)
        return term.isEmpty ? apps : apps.filter { $0.name.localizedCaseInsensitiveContains(term) }
    }

    var body: some View {
        Section {
            TextField("Filter apps on this Mac", text: $filter)
            ForEach(filtered) { app in
                let added = store.shortcuts.contains { $0.macAppPath == app.url.path }
                HStack(spacing: 12) {
                    MacAppIcon(path: app.url.path)
                    Text(app.name)
                    Spacer()
                    Button {
                        store.add(app.makeShortcut())
                        onAdded(app.name)
                    } label: {
                        if added { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.green) }
                        else { Text("Add") }
                    }
                    .buttonStyle(.bordered)
                    .disabled(added)
                }
            }
        } header: {
            Text("Apps on this Mac")
        } footer: {
            Text("From /Applications and ~/Applications. While Kid Lock is on, other apps don’t open, so your child stays in Pylls; turn Kid Lock off to let these launch.")
        }
        .onAppear { if apps.isEmpty { apps = MacInstalledApp.scan() } }
    }
}
#endif

// MARK: - Add Website

/// Grown-ups → Add → Website. Opens inside Pylls (Safari view on iPhone/iPad, web view on Mac).
struct AddWebsiteView: View {
    let onSave: (KidAppShortcut, Data?) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var symbol = "globe"
    @State private var colorIndex = 0
    @State private var showOnHome = true
    @State private var photoData: Data?
    @State private var message: String?

    private let symbols = ["globe", "safari.fill", "book.fill", "star.fill", "paintbrush.fill", "music.note",
                           "gamecontroller.fill", "pawprint.fill", "leaf.fill", "puzzlepiece.fill", "graduationcap.fill", "tv.fill"]

    static func normalized(_ raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
            text = "https://" + text
        }
        guard let url = URL(string: text), let host = url.host, host.contains(".") || host == "localhost" else { return nil }
        return url
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name shown to your child", text: $name)
                    TextField("Website, e.g. pbskids.org", text: $address)
                        .autocorrectionDisabled()
#if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
#endif
                    Toggle("Show on Home", isOn: $showOnHome)
                } header: {
                    Text("Website")
                } footer: {
                    Text("https:// is added for you. Websites open inside Pylls.")
                }

                PhotoPickerSection(
                    title: "Tile picture",
                    chooseLabel: "Choose a Photo",
                    note: "Optional. Without a photo, the tile shows the symbol below.",
                    photoData: $photoData,
                    onError: { message = $0 }
                )

                Section("Symbol") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(symbols, id: \.self) { item in
                            Button { symbol = item } label: {
                                Image(systemName: item)
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(symbol == item ? Color.white : Color.primary)
                                    .frame(width: 42, height: 42)
                                    .background(symbol == item ? AnyShapeStyle(LauncherPalette.gradient(at: colorIndex)) : AnyShapeStyle(Color.pyllsSecondaryBackground), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item)
                        }
                    }
                }

                Section("Tile color") {
                    ColorSwatchPicker(colorIndex: $colorIndex)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add Website")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || Self.normalized(address) == nil)
                }
            }
            .alert("Check the website", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("OK", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
#if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
#endif
    }

    private func save() {
        guard let url = Self.normalized(address) else {
            message = "Enter a website address like pbskids.org."
            return
        }
        let shortcut = KidAppShortcut(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                      urlString: url.absoluteString, symbol: symbol, colorIndex: colorIndex,
                                      showOnHome: showOnHome)
        guard onSave(shortcut, photoData) else {
            message = "The picture couldn’t be saved. Try again or skip the photo."
            return
        }
        dismiss()
    }
}
