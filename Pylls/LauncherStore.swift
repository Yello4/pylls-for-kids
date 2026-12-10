import Foundation
import Security
import SwiftUI

/// A tile on the kid's Home grid: an app link (URL scheme) or a website.
struct KidAppShortcut: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var urlString: String
    var symbol: String
    var colorIndex: Int
    var tileImageFilename: String? = nil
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
struct KidBook: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var urlString: String
    var colorIndex: Int
    var coverImageFilename: String? = nil
}

/// Internal links handled by Pylls itself rather than another app.
enum PyllsLink {
    static let search = "pylls://search"

    static func isSearch(_ urlString: String) -> Bool {
        urlString.lowercased().hasPrefix(search)
    }
}

/// The user-editable list of Home shortcuts, persisted locally.
@MainActor
final class LauncherStore: ObservableObject {
    @Published private(set) var shortcuts: [KidAppShortcut] = []
    @Published private(set) var books: [KidBook] = []

    private let shortcutsKey = "pylls.shortcuts.v1"
    private let booksKey = "pylls.books.v1"
    private let seededKey = "pylls.defaults-seeded.v1"

    static let defaultShortcuts: [KidAppShortcut] = [
        KidAppShortcut(name: "YouTube Kids", urlString: "https://www.youtubekids.com",
                       symbol: "play.rectangle.fill", colorIndex: LauncherPalette.red),
        KidAppShortcut(name: "PBS Kids Go", urlString: "https://pbskids.org",
                       symbol: "tv.fill", colorIndex: LauncherPalette.royalBlue),
        KidAppShortcut(name: "Games", urlString: "https://pbskids.org/games",
                       symbol: "die.face.5.fill", colorIndex: LauncherPalette.red),
        KidAppShortcut(name: "Search", urlString: PyllsLink.search,
                       symbol: "magnifyingglass", colorIndex: LauncherPalette.searchPurple)
    ]

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: shortcutsKey),
           let saved = try? JSONDecoder().decode([KidAppShortcut].self, from: data) {
            shortcuts = saved
        } else if !defaults.bool(forKey: seededKey) {
            shortcuts = Self.defaultShortcuts
            persistShortcuts()
        }
        defaults.set(true, forKey: seededKey)

        if let data = defaults.data(forKey: booksKey),
           let saved = try? JSONDecoder().decode([KidBook].self, from: data) {
            books = saved
        }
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

    func remove(_ shortcut: KidAppShortcut) {
        shortcuts.removeAll { $0.id == shortcut.id }
        if let filename = shortcut.tileImageFilename {
            ShortcutImageStore.delete(named: filename)
        }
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
        persistBooks()
    }

    func moveBooks(fromOffsets source: IndexSet, toOffset destination: Int) {
        books.move(fromOffsets: source, toOffset: destination)
        persistBooks()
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
