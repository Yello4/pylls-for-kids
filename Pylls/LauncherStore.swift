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

enum LauncherPalette {
    static let colors: [Color] = [
        Color(red: 0.25, green: 0.62, blue: 0.93),
        Color(red: 0.98, green: 0.51, blue: 0.32),
        Color(red: 0.48, green: 0.70, blue: 0.39),
        Color(red: 0.65, green: 0.48, blue: 0.88),
        Color(red: 0.95, green: 0.68, blue: 0.24),
        Color(red: 0.27, green: 0.72, blue: 0.68)
    ]

    static func color(at index: Int) -> Color {
        colors[((index % colors.count) + colors.count) % colors.count]
    }
}

/// The user-editable list of Home shortcuts, persisted locally.
@MainActor
final class LauncherStore: ObservableObject {
    @Published private(set) var shortcuts: [KidAppShortcut] = []

    private let storageKey = "pylls.shortcuts.v1"

    init() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let saved = try? JSONDecoder().decode([KidAppShortcut].self, from: data) else {
            return
        }
        shortcuts = saved
    }

    @discardableResult
    func add(_ shortcut: KidAppShortcut, tileImageData: Data? = nil) -> Bool {
        var savedShortcut = shortcut
        if let tileImageData {
            guard let filename = ShortcutImageStore.save(tileImageData) else { return false }
            savedShortcut.tileImageFilename = filename
        }
        shortcuts.append(savedShortcut)
        persist()
        return true
    }

    func remove(_ shortcut: KidAppShortcut) {
        shortcuts.removeAll { $0.id == shortcut.id }
        if let filename = shortcut.tileImageFilename {
            ShortcutImageStore.delete(named: filename)
        }
        persist()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        shortcuts.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(shortcuts) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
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
