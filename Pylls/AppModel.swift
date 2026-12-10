import SwiftUI
import FamilyControls
import ManagedSettings

@MainActor
final class AppModel: ObservableObject {
    @Published var selectedApps = FamilyActivitySelection()
    @Published var parentalModeLocked = true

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
        ManagedSettingsStore().clearAllSettings()
    }
}
