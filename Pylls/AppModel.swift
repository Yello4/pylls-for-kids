import SwiftUI
#if os(iOS)
import FamilyControls
import ManagedSettings
#endif

/// App-wide state: whether the Grown-ups area is unlocked and, on iPhone/iPad,
/// the Screen Time (Family Controls) selection.
@MainActor
final class AppModel: ObservableObject {
    @Published var parentalModeLocked = true

    func lockParentControls() {
        parentalModeLocked = true
    }

    func unlockParentControls() {
        parentalModeLocked = false
    }

#if os(iOS)
    @Published var selectedApps = FamilyActivitySelection()

    private let selectionKey = "PyllsFamilyActivitySelection"

    init() {
        if let data = UserDefaults.standard.data(forKey: selectionKey),
           let selection = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) {
            selectedApps = selection
        }
    }

    func saveSelection() {
        if let data = try? JSONEncoder().encode(selectedApps) {
            UserDefaults.standard.set(data, forKey: selectionKey)
        }
        applyRestrictions()
    }

    func applyRestrictions() {
        guard !parentalModeLocked else { return }
        let store = ManagedSettingsStore()
        store.shield.applications = selectedApps.applicationTokens
        store.shield.applicationCategories = .specific(selectedApps.categoryTokens)
    }

    func clearRestrictions() {
        guard !parentalModeLocked else { return }
        ManagedSettingsStore().clearAllSettings()
    }
#endif
}
