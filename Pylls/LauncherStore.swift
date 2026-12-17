import Foundation
import Security
import SwiftUI

/// A kid's app: an app link (URL scheme) or a website. Every shortcut shows in
/// Search's APPS row (except Search itself); pinned ones also show on Home.
struct KidAppShortcut: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var name: String
    var urlString: String
    var symbol: String
    var colorIndex: Int
    /// A parent's photo saved in Application Support (takes priority).
    var tileImageFilename: String? = nil
    /// A picture bundled in the asset catalog, drawn as the whole circular tile.
    var assetName: String? = nil
    /// Whether the shortcut shows on the Home grid.
    var showOnHome: Bool = true
    /// Opened when the primary link (usually an app's URL scheme) can't be opened,
    /// e.g. the app's website or App Store page. On Mac this is opened directly.
    var fallbackURLString: String? = nil
    /// Age groups (AgeGroup raw values) whose Home shows this shortcut. nil = every group
    /// (anything a grown-up adds). Built-in defaults list the groups they belong to.
    var ageGroups: [String]? = nil
    /// Mac only: the .app bundle a grown-up picked from /Applications.
    var macAppPath: String? = nil
    var macBundleID: String? = nil
    /// App Store id, when the shortcut was added from the catalog or App Store search.
    var appStoreID: Int? = nil
    /// Tweens homework mode shows only tiles marked Learning.
    var isLearning: Bool? = nil

    init(id: UUID = UUID(), name: String, urlString: String, symbol: String, colorIndex: Int,
         tileImageFilename: String? = nil, assetName: String? = nil, showOnHome: Bool = true,
         fallbackURLString: String? = nil, ageGroups: [String]? = nil,
         macAppPath: String? = nil, macBundleID: String? = nil, appStoreID: Int? = nil, isLearning: Bool? = nil) {
        self.id = id
        self.name = name
        self.urlString = urlString
        self.symbol = symbol
        self.colorIndex = colorIndex
        self.tileImageFilename = tileImageFilename
        self.assetName = assetName
        self.showOnHome = showOnHome
        self.fallbackURLString = fallbackURLString
        self.ageGroups = ageGroups
        self.macAppPath = macAppPath
        self.macBundleID = macBundleID
        self.appStoreID = appStoreID
        self.isLearning = isLearning
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, urlString, symbol, colorIndex, tileImageFilename, assetName, showOnHome, fallbackURLString
        case ageGroups, macAppPath, macBundleID, appStoreID, isLearning
    }

    // Tolerates data saved by earlier versions, which had no assetName / showOnHome.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        urlString = try c.decode(String.self, forKey: .urlString)
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? "star.fill"
        colorIndex = try c.decodeIfPresent(Int.self, forKey: .colorIndex) ?? 0
        tileImageFilename = try c.decodeIfPresent(String.self, forKey: .tileImageFilename)
        assetName = try c.decodeIfPresent(String.self, forKey: .assetName)
        showOnHome = try c.decodeIfPresent(Bool.self, forKey: .showOnHome) ?? true
        fallbackURLString = try c.decodeIfPresent(String.self, forKey: .fallbackURLString)
        ageGroups = try c.decodeIfPresent([String].self, forKey: .ageGroups)
        macAppPath = try c.decodeIfPresent(String.self, forKey: .macAppPath)
        macBundleID = try c.decodeIfPresent(String.self, forKey: .macBundleID)
        appStoreID = try c.decodeIfPresent(Int.self, forKey: .appStoreID)
        isLearning = try c.decodeIfPresent(Bool.self, forKey: .isLearning)
    }

    /// Whether this shortcut is on Home for `group`.
    func isOnHome(for group: AgeGroup) -> Bool {
        showOnHome && (ageGroups?.contains(group.rawValue) ?? true)
    }

    var isMacApp: Bool { macAppPath != nil || macBundleID != nil }
}

/// Pictures bundled in Assets.xcassets (from the Pylls mockups).
enum BundledArt {
    static func image(named name: String?) -> PlatformImage? {
        guard let name, !name.isEmpty else { return nil }
#if os(iOS)
        return UIImage(named: name)
#else
        return NSImage(named: NSImage.Name(name))
#endif
    }
}

/// Tile pictures, resized and stored locally in Application Support.
enum ShortcutImageStore {
    private static var directoryURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("PyllsTileImages", isDirectory: true)
    }

    static func save(_ data: Data) -> String? {
        guard let directoryURL else { return nil }
        let filename = "\(UUID().uuidString).jpg"
        do {
            try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            try data.write(to: directoryURL.appendingPathComponent(filename), options: .atomic)
            return filename
        } catch {
            return nil
        }
    }

    static func image(named filename: String) -> PlatformImage? {
        guard let directoryURL else { return nil }
        return PlatformImage(contentsOfFile: directoryURL.appendingPathComponent(filename).path)
    }

    static func delete(named filename: String) {
        guard let directoryURL else { return }
        try? FileManager.default.removeItem(at: directoryURL.appendingPathComponent(filename))
    }
}

/// Tile fills. Each entry is a top/bottom gradient pair; indices are stored in shortcuts and books.
enum LauncherPalette {
    private static let swatches: [(Color, Color)] = [
        (Color(red: 0.25, green: 0.62, blue: 0.93), Color(red: 0.18, green: 0.52, blue: 0.86)),
        (Color(red: 0.98, green: 0.51, blue: 0.32), Color(red: 0.93, green: 0.42, blue: 0.24)),
        (Color(red: 0.48, green: 0.70, blue: 0.39), Color(red: 0.39, green: 0.61, blue: 0.31)),
        (Color(red: 0.65, green: 0.48, blue: 0.88), Color(red: 0.55, green: 0.38, blue: 0.80)),
        (Color(red: 0.95, green: 0.68, blue: 0.24), Color(red: 0.90, green: 0.58, blue: 0.16)),
        (Color(red: 0.27, green: 0.72, blue: 0.68), Color(red: 0.20, green: 0.62, blue: 0.58)),
        // Mockup colors: red (video / games), royal blue (shows), indigo-purple (search).
        (Color(red: 0.91, green: 0.17, blue: 0.16), Color(red: 0.78, green: 0.10, blue: 0.11)),
        (Color(red: 0.16, green: 0.25, blue: 0.80), Color(red: 0.13, green: 0.20, blue: 0.72)),
        (Color(red: 0.19, green: 0.13, blue: 0.88), Color(red: 0.42, green: 0.36, blue: 0.86))
    ]

    static let red = 6
    static let royalBlue = 7
    static let searchPurple = 8

    static var indices: Range<Int> { swatches.indices }

    private static func swatch(at index: Int) -> (Color, Color) {
        swatches[((index % swatches.count) + swatches.count) % swatches.count]
    }

    static func color(at index: Int) -> Color {
        swatch(at: index).0
    }

    static func gradient(at index: Int) -> LinearGradient {
        let pair = swatch(at: index)
        return LinearGradient(colors: [pair.0, pair.1], startPoint: .top, endPoint: .bottom)
    }
}

/// A book a grown-up added: opens its link; shows an optional cover photo.
struct KidBook: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var title: String
    var urlString: String
    var colorIndex: Int
    var coverImageFilename: String? = nil
    /// A cover bundled in the asset catalog.
    var assetName: String? = nil
    /// A PDF a grown-up imported, stored in Application Support/Books. Opens in the
    /// in-app reader instead of `urlString`. (Optional, so older saved books still decode.)
    var localFileName: String? = nil
    /// Age groups (AgeGroup raw values) that see this book. nil = every group.
    var ageGroups: [String]? = nil

    var isPDF: Bool { localFileName != nil }

    func isVisible(for group: AgeGroup) -> Bool {
        ageGroups?.contains(group.rawValue) ?? true
    }
}

/// Internal links handled by Pylls itself rather than another app.
enum PyllsLink {
    static let search = "pylls://search"
    static let games = "pylls://games"
    static let watch = "pylls://watch"

    static func isWatch(_ urlString: String) -> Bool {
        urlString.lowercased().hasPrefix(watch)
    }

    static func isSearch(_ urlString: String) -> Bool {
        urlString.lowercased().hasPrefix(search)
    }

    static func isGames(_ urlString: String) -> Bool {
        urlString.lowercased().hasPrefix(games)
    }
}

/// The user-editable list of Home shortcuts, persisted locally.
@MainActor
final class LauncherStore: ObservableObject {
    @Published private(set) var shortcuts: [KidAppShortcut] = []
    @Published private(set) var books: [KidBook] = []
    /// Each age group's Games screen, in order. Keyed by AgeGroup raw value.
    @Published private(set) var gamesByGroup: [String: [KidAppShortcut]] = [:]
    private let gamesKey = "pylls.games.v1"

    private let shortcutsKey = "pylls.shortcuts.v1"
    private let booksKey = "pylls.books.v1"
    private let seededKey = "pylls.defaults-seeded.v1"
    private let booksSeededKey = "pylls.books-seeded.v1"

    /// Defaults for every age group in one list; `ageGroups` says whose Home shows each.
    /// Little Kids: YouTube Kids, PBS Kids, Lingokids, Games. Kids (the mockup) and Tweens:
    /// YouTube Kids, PBS Kids, Games, Search.
    nonisolated static let defaultShortcuts: [KidAppShortcut] = [
        KidAppShortcut(name: "YouTube Kids", urlString: "youtubekids://",
                       symbol: "play.rectangle.fill", colorIndex: LauncherPalette.red,
                       assetName: "tile-youtubekids", fallbackURLString: "https://www.youtubekids.com",
                       ageGroups: ["little", "kids", "tweens"], appStoreID: 936971630),
        KidAppShortcut(name: "PBS Kids Go", urlString: "pbskidsvideo://",
                       symbol: "tv.fill", colorIndex: LauncherPalette.royalBlue,
                       assetName: "tile-pbskids", fallbackURLString: "https://pbskids.org",
                       ageGroups: ["little", "kids", "tweens"], appStoreID: 435138734),
        KidAppShortcut(name: "Games", urlString: PyllsLink.games,
                       symbol: "die.face.5.fill", colorIndex: LauncherPalette.red,
                       assetName: "tile-games", ageGroups: ["little", "kids", "tweens"]),
        KidAppShortcut(name: "Search", urlString: PyllsLink.search,
                       symbol: "magnifyingglass", colorIndex: LauncherPalette.searchPurple,
                       assetName: "tile-search", ageGroups: ["kids", "tweens"]),
        // Khan Academy Kids (free, no ads). If the app link doesn't open, its App Store page does.
        KidAppShortcut(name: "Khan Academy Kids", urlString: "khankids://",
                       symbol: "graduationcap.fill", colorIndex: 0,
                       fallbackURLString: "https://apps.apple.com/us/app/khan-academy-kids/id1378467217",
                       ageGroups: ["little"], appStoreID: 1378467217),
        // Lingokids app (bundle id es.monkimun.lingokids); App Store page if it isn't installed.
        KidAppShortcut(name: "Lingokids", urlString: "lingokids://",
                       symbol: "star.fill", colorIndex: 4,
                       assetName: "app-lingokids",
                       fallbackURLString: "https://apps.apple.com/us/app/lingokids-games-shows/id1002043426",
                       ageGroups: ["little"], appStoreID: 1002043426),
        KidAppShortcut(name: "Toca Boca World", urlString: "tocaworld://",
                       symbol: "star.fill", colorIndex: 5,
                       assetName: "app-tocaboca", showOnHome: false,
                       fallbackURLString: "https://tocaboca.com", appStoreID: 1208138685),
        KidAppShortcut(name: "Bluey", urlString: "https://www.bluey.tv",
                       symbol: "star.fill", colorIndex: 0,
                       assetName: "app-bluey", showOnHome: false),
        // Pylls+ movies & shows (1.3). Last, so Little Kids keeps its first four tiles.
        KidAppShortcut(name: "Pylls+", urlString: PyllsLink.watch,
                       symbol: "popcorn.fill", colorIndex: LauncherPalette.royalBlue,
                       assetName: "tile-pyllsplus", ageGroups: ["little", "kids", "tweens"]),
    ]

    nonisolated static let defaultBooks: [KidBook] = [
        KidBook(title: "Harry Potter and the Sorcerer’s Stone",
                urlString: "https://www.google.com/search?q=Harry+Potter+and+the+Sorcerer%27s+Stone",
                colorIndex: 1, assetName: "book-harrypotter", ageGroups: ["tweens"])
    ]

    func books(for group: AgeGroup) -> [KidBook] {
        books.filter { $0.isVisible(for: group) }
    }

    private let ageGroupsMigratedKey = "pylls.age-groups-migrated.v1"

    /// Shortcuts shown on the Home grid (Kids layout; see `homeShortcuts(for:)`).
    var homeShortcuts: [KidAppShortcut] { homeShortcuts(for: .kids) }

    func homeShortcuts(for group: AgeGroup) -> [KidAppShortcut] {
        shortcuts.filter { $0.isOnHome(for: group) }
    }

    /// Turns a shortcut on or off for one age group's Home, leaving the other groups alone.
    func setOnHome(_ on: Bool, for shortcut: KidAppShortcut, group: AgeGroup) {
        guard let index = shortcuts.firstIndex(where: { $0.id == shortcut.id }) else { return }
        var item = shortcuts[index]
        if on {
            if !item.showOnHome {
                // It was off everywhere: turn it on for this group only.
                item.showOnHome = true
                item.ageGroups = [group.rawValue]
            } else if var groups = item.ageGroups, !groups.contains(group.rawValue) {
                groups.append(group.rawValue)
                item.ageGroups = groups
            }
        } else {
            var groups = item.ageGroups ?? AgeGroup.allCases.map(\.rawValue)
            groups.removeAll { $0 == group.rawValue }
            item.ageGroups = groups
        }
        shortcuts[index] = item
        persistShortcuts()
    }

    func replace(_ shortcut: KidAppShortcut) {
        guard let index = shortcuts.firstIndex(where: { $0.id == shortcut.id }) else { return }
        shortcuts[index] = shortcut
        persistShortcuts()
    }

    /// Earlier versions had no age groups. Tag the built-in defaults they seeded so each
    /// group gets its own Home, without changing the Kids layout or anything a parent added.
    private func migrateAgeGroupsIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: ageGroupsMigratedKey) else { return }
        defaults.set(true, forKey: ageGroupsMigratedKey)
        var changed = false
        for template in Self.defaultShortcuts {
            guard let groups = template.ageGroups,
                  let index = shortcuts.firstIndex(where: { $0.ageGroups == nil && $0.urlString == template.urlString && $0.name == template.name })
            else { continue }
            var item = shortcuts[index]
            if item.showOnHome {
                // Already on Home (Kids). Keep it on Kids and add the other default groups.
                item.ageGroups = groups.contains("kids") ? groups : groups + ["kids"]
            } else if !groups.contains("kids") {
                // Off on Kids before; turn it on only for its other default groups.
                item.showOnHome = true
                item.ageGroups = groups
            } else {
                continue
            }
            shortcuts[index] = item
            changed = true
        }
        if changed { persistShortcuts() }
    }

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: shortcutsKey),
           let saved = try? JSONDecoder().decode([KidAppShortcut].self, from: data) {
            shortcuts = saved
            migrateAgeGroupsIfNeeded()
        } else if !defaults.bool(forKey: seededKey) {
            shortcuts = Self.defaultShortcuts
            persistShortcuts()
            defaults.set(true, forKey: ageGroupsMigratedKey)
        }
        defaults.set(true, forKey: seededKey)

        // 1.3: Khan Academy Kids joins the Little Kids Home on existing installs too.
        if !defaults.bool(forKey: "pylls.khan-kids-added.v1") {
            defaults.set(true, forKey: "pylls.khan-kids-added.v1")
            if !shortcuts.contains(where: { $0.appStoreID == 1378467217 }),
               let khan = Self.defaultShortcuts.first(where: { $0.appStoreID == 1378467217 }) {
                let lingoIndex = shortcuts.firstIndex { $0.assetName == "app-lingokids" }
                shortcuts.insert(khan, at: lingoIndex.map { $0 + 1 } ?? shortcuts.count)
                persistShortcuts()
            }
        }
        // Tiles without their own picture get the app's App Store icon once.
        Task { [weak self] in await self?.fetchMissingAppIcons() }

        // 1.3: add the Movies & Shows tile once for people who already had Pylls.
        if !defaults.bool(forKey: "pylls.movies-tile-added.v1") {
            defaults.set(true, forKey: "pylls.movies-tile-added.v1")
            if !shortcuts.contains(where: { PyllsLink.isWatch($0.urlString) }),
               let tile = Self.defaultShortcuts.first(where: { PyllsLink.isWatch($0.urlString) }) {
                shortcuts.append(tile)
                persistShortcuts()
            }
        }

        // The built-in Games tile used to open pbskids.org/games; it now opens Pylls' Games screen.
        if !defaults.bool(forKey: "pylls.games-tile-migrated.v1") {
            defaults.set(true, forKey: "pylls.games-tile-migrated.v1")
            var changed = false
            for index in shortcuts.indices where shortcuts[index].assetName == "tile-games" && shortcuts[index].urlString == "https://pbskids.org/games" {
                shortcuts[index].urlString = PyllsLink.games
                changed = true
            }
            if changed { persistShortcuts() }
        }

        if let data = defaults.data(forKey: gamesKey),
           let saved = try? JSONDecoder().decode([String: [KidAppShortcut]].self, from: data) {
            gamesByGroup = saved
            // 1.0 seeded Lingokids with its App Store page as the fallback; App Store pages
            // can't load in the in-app view, so use the Lingokids website instead.
            if !defaults.bool(forKey: "pylls.games-lingokids-web.v1") {
                defaults.set(true, forKey: "pylls.games-lingokids-web.v1")
                for key in gamesByGroup.keys {
                    for i in gamesByGroup[key]!.indices where gamesByGroup[key]![i].appStoreID == 1002043426
                        && gamesByGroup[key]![i].fallbackURLString?.contains("apps.apple.com") == true {
                        gamesByGroup[key]![i].fallbackURLString = "https://lingokids.com"
                    }
                }
                persistGames()
            }
        } else {
            gamesByGroup = GameCatalog.defaultGames()
            persistGames()
        }

        if let data = defaults.data(forKey: booksKey),
           let saved = try? JSONDecoder().decode([KidBook].self, from: data) {
            books = saved
            // The built-in Harry Potter book is for Tweens (9–12) only.
            if !defaults.bool(forKey: "pylls.books-age-migrated.v1") {
                defaults.set(true, forKey: "pylls.books-age-migrated.v1")
                for index in books.indices where books[index].assetName == "book-harrypotter" && books[index].ageGroups == nil && books[index].localFileName == nil {
                    books[index].ageGroups = ["tweens"]
                }
                persistBooks()
            }
        } else if !defaults.bool(forKey: booksSeededKey) {
            books = Self.defaultBooks
            persistBooks()
        }
        defaults.set(true, forKey: booksSeededKey)
    }

    // MARK: Shortcuts

    @discardableResult
    func add(_ shortcut: KidAppShortcut, tileImageData: Data? = nil) -> Bool {
        var savedShortcut = shortcut
        if let tileImageData {
            guard let filename = ShortcutImageStore.save(tileImageData) else { return false }
            savedShortcut.tileImageFilename = filename
        }
        shortcuts.append(savedShortcut)
        persistShortcuts()
        return true
    }

    /// Changes a tile's picture and color from the Grown-ups area. `imageData` nil keeps
    /// the current picture unless `resetPicture` is set, which goes back to the built-in one.
    @discardableResult
    func updateIcon(for shortcut: KidAppShortcut, imageData: Data?, colorIndex: Int, resetPicture: Bool = false) -> Bool {
        guard let index = shortcuts.firstIndex(where: { $0.id == shortcut.id }) else { return false }
        var item = shortcuts[index]
        let oldFile = item.tileImageFilename
        if let imageData {
            guard let filename = ShortcutImageStore.save(imageData) else { return false }
            item.tileImageFilename = filename
        } else if resetPicture {
            item.tileImageFilename = nil
            item.assetName = Self.defaultShortcuts.first { $0.name == item.name || ($0.appStoreID != nil && $0.appStoreID == item.appStoreID) }?.assetName ?? item.assetName
        }
        item.colorIndex = colorIndex
        shortcuts[index] = item
        persistShortcuts()
        if let oldFile, oldFile != item.tileImageFilename { ShortcutImageStore.delete(named: oldFile) }
        return true
    }

    /// Sets a tile's picture to an already-saved file (e.g. a cached App Store icon).
    func setTileImageFile(_ filename: String, for id: UUID) {
        guard let index = shortcuts.firstIndex(where: { $0.id == id }) else { return }
        let oldFile = shortcuts[index].tileImageFilename
        shortcuts[index].tileImageFilename = filename
        persistShortcuts()
        if let oldFile, oldFile != filename { ShortcutImageStore.delete(named: oldFile) }
    }

    private func fetchMissingAppIcons() async {
        for shortcut in shortcuts where shortcut.tileImageFilename == nil && BundledArt.image(named: shortcut.assetName) == nil {
            guard let id = shortcut.appStoreID, let result = await AppStoreSearch.lookup(id: id),
                  let file = await AppStoreSearch.cacheIcon(from: result.artworkURL) else { continue }
            setTileImageFile(file, for: shortcut.id)
        }
    }

    func remove(_ shortcut: KidAppShortcut) {
        shortcuts.removeAll { $0.id == shortcut.id }
        if let filename = shortcut.tileImageFilename {
            ShortcutImageStore.delete(named: filename)
        }
        persistShortcuts()
    }

    func setShowOnHome(_ show: Bool, for shortcut: KidAppShortcut) {
        guard let index = shortcuts.firstIndex(where: { $0.id == shortcut.id }) else { return }
        shortcuts[index].showOnHome = show
        persistShortcuts()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        shortcuts.move(fromOffsets: source, toOffset: destination)
        persistShortcuts()
    }

    // MARK: Books

    @discardableResult
    func addBook(_ book: KidBook, coverImageData: Data? = nil) -> Bool {
        var savedBook = book
        if let coverImageData {
            guard let filename = ShortcutImageStore.save(coverImageData) else { return false }
            savedBook.coverImageFilename = filename
        }
        books.append(savedBook)
        persistBooks()
        return true
    }

    func removeBook(_ book: KidBook) {
        books.removeAll { $0.id == book.id }
        if let filename = book.coverImageFilename {
            ShortcutImageStore.delete(named: filename)
        }
        if let file = book.localFileName {
            PDFBookStore.delete(named: file)
        }
        persistBooks()
    }

    func moveBooks(fromOffsets source: IndexSet, toOffset destination: Int) {
        books.move(fromOffsets: source, toOffset: destination)
        persistBooks()
    }

    // MARK: Games (per age group)

    func games(for group: AgeGroup) -> [KidAppShortcut] {
        gamesByGroup[group.rawValue] ?? []
    }

    func hasGame(named name: String, urlString: String, in group: AgeGroup) -> Bool {
        games(for: group).contains { $0.urlString == urlString || $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    func addGame(_ game: KidAppShortcut, to group: AgeGroup) {
        var list = games(for: group)
        list.append(game)
        gamesByGroup[group.rawValue] = list
        persistGames()
    }

    func removeGame(_ game: KidAppShortcut, from group: AgeGroup) {
        var list = games(for: group)
        list.removeAll { $0.id == game.id }
        gamesByGroup[group.rawValue] = list
        // Delete a cached icon only when no other group still uses it.
        if let file = game.tileImageFilename,
           !gamesByGroup.values.joined().contains(where: { $0.tileImageFilename == file }),
           !shortcuts.contains(where: { $0.tileImageFilename == file }) {
            ShortcutImageStore.delete(named: file)
        }
        persistGames()
    }

    /// Puts shortcuts in this id order (ids not listed keep their place after them). Used by Pyllot's Customize.
    func setShortcutOrder(_ ids: [UUID]) {
        let rank = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        let ordered = shortcuts.enumerated().sorted { a, b in
            (rank[a.element.id] ?? ids.count + a.offset) < (rank[b.element.id] ?? ids.count + b.offset)
        }.map(\.element)
        guard ordered.map(\.id) != shortcuts.map(\.id) else { return }
        shortcuts = ordered
        persistShortcuts()
    }

    /// Games whose names match a favorite subject come first (stable otherwise).
    func surfaceGames(matching subjects: [String], in group: AgeGroup) {
        let words = subjects.map { $0.lowercased() }.filter { !$0.isEmpty }
        guard !words.isEmpty else { return }
        let list = games(for: group)
        let sorted = list.enumerated().sorted { a, b in
            let ma = words.contains { a.element.name.lowercased().contains($0) || a.element.urlString.lowercased().contains($0) }
            let mb = words.contains { b.element.name.lowercased().contains($0) || b.element.urlString.lowercased().contains($0) }
            return ma != mb ? ma : a.offset < b.offset
        }.map(\.element)
        guard sorted.map(\.id) != list.map(\.id) else { return }
        gamesByGroup[group.rawValue] = sorted
        persistGames()
    }

    func moveGames(in group: AgeGroup, fromOffsets source: IndexSet, toOffset destination: Int) {
        var list = games(for: group)
        list.move(fromOffsets: source, toOffset: destination)
        gamesByGroup[group.rawValue] = list
        persistGames()
    }

    private func persistGames() {
        guard let data = try? JSONEncoder().encode(gamesByGroup) else { return }
        UserDefaults.standard.set(data, forKey: gamesKey)
    }

    // MARK: Persistence

    private func persistShortcuts() {
        guard let data = try? JSONEncoder().encode(shortcuts) else { return }
        UserDefaults.standard.set(data, forKey: shortcutsKey)
    }

    private func persistBooks() {
        guard let data = try? JSONEncoder().encode(books) else { return }
        UserDefaults.standard.set(data, forKey: booksKey)
    }
}

/// The Parent PIN, stored in the Keychain.
enum ParentPINStore {
    private static let service = Bundle.main.bundleIdentifier ?? "com.yello4.pylls"
    private static let account = "parentPIN"

    static func read() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ pin: String) -> Bool {
        let data = Data(pin.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let updated = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updated == errSecSuccess { return true }
        guard updated == errSecItemNotFound else { return false }

        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }
}
