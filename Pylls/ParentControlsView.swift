import SwiftUI
#if os(iOS)
import FamilyControls
#endif

/// The Grown-ups tab: locked behind the Parent PIN (and optional Face ID / Touch ID).
struct ParentGateView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            if model.parentalModeLocked {
                ParentPINView {
                    model.unlockParentControls()
                }
            } else {
                GrownUpsView()
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background {
                model.lockParentControls()
            }
        }
    }
}

private struct GrownUpsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: LauncherStore
    @AppStorage(ParentBiometricPreference.key) private var biometricEnabled = false
    @State private var showingAddShortcut = false

    var body: some View {
        List {
            Section("Home shortcuts") {
                if store.shortcuts.isEmpty {
                    Text("No shortcuts yet. Add an app using its link (URL scheme) or a website.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.shortcuts) { shortcut in
                        ShortcutRow(shortcut: shortcut) {
                            store.remove(shortcut)
                        }
                    }
                    .onDelete { offsets in
                        let items = offsets.map { store.shortcuts[$0] }
                        items.forEach(store.remove)
                    }
                    .onMove(perform: store.move)
                }

                Button {
                    showingAddShortcut = true
                } label: {
                    Label("Add Shortcut", systemImage: "plus.circle.fill")
                }
            }

#if os(iOS)
            Section("Screen Time") {
                NavigationLink("Manage allowed apps") {
                    AppPickerView()
                }
            }
#endif

            Section("Settings") {
                NavigationLink("Parental settings") {
                    ParentalSettingsView()
                }
            }

            Section("Security") {
                if let biometric = ParentBiometricOption.available() {
                    Toggle("Use \(biometric.name) for the Grown-ups area", isOn: $biometricEnabled)
                    Text("Your Parent PIN remains available if biometric unlock is unavailable or doesn’t work.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Face ID or Touch ID isn’t available on this device. You can still use your Parent PIN.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section("How shortcuts work") {
#if os(iOS)
                Text("App shortcuts use URL schemes and only work when that app is installed and supports the link. iOS doesn’t let Pylls list or launch installed apps by name. Websites open inside Pylls.")
                Text("The Parent PIN protects this area, but iOS won’t let an app require its own PIN when someone presses Home or switches apps. To keep your child in Pylls, use Guided Access (Settings → Accessibility → Guided Access), then triple-click the side button in Pylls and tap Start.")
#else
                Text("App shortcuts use URL schemes and open in the matching Mac app when one is installed. Websites open in your default browser.")
                Text("Screen Time controls are only available in the iPhone and iPad version of Pylls. On a Mac, use System Settings → Screen Time.")
#endif
            }

            Section {
                Button("Lock Grown-ups area", role: .destructive) {
                    model.lockParentControls()
                }
            }
        }
        .navigationTitle("Grown-ups")
#if os(iOS)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                EditButton()
            }
        }
#endif
        .sheet(isPresented: $showingAddShortcut) {
            AddShortcutView { shortcut, tileImageData in
                store.add(shortcut, tileImageData: tileImageData)
            }
        }
    }
}

private struct ShortcutRow: View {
    let shortcut: KidAppShortcut
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ShortcutIconView(shortcut: shortcut, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(shortcut.name).font(.headline)
                Text(shortcut.urlString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
#if os(macOS)
            Spacer()
            Button(role: .destructive, action: onRemove) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(shortcut.name)")
#endif
        }
        .contextMenu {
            Button("Remove", role: .destructive, action: onRemove)
        }
    }
}

#if os(iOS)
struct AppPickerView: View {
    @EnvironmentObject var model: AppModel
    @State private var pickerPresented = false

    var body: some View {
        VStack(spacing: 20) {
            Text("Choose apps and categories to restrict")
                .multilineTextAlignment(.center)

            Button("Choose apps") {
                pickerPresented = true
            }
            .buttonStyle(.borderedProminent)

            Button("Apply restrictions") {
                model.saveSelection()
            }
            .buttonStyle(.bordered)

            Button("Remove all restrictions", role: .destructive) {
                model.clearRestrictions()
            }
        }
        .padding()
        .familyActivityPicker(isPresented: $pickerPresented, selection: $model.selectedApps)
        .navigationTitle("App controls")
    }
}
#endif

struct ParentalSettingsView: View {
    @AppStorage("PyllsDailyLimitMinutes") private var dailyLimit = 60
    @AppStorage("PyllsBedtimeEnabled") private var bedtimeEnabled = true

    var body: some View {
        Form {
            Stepper("Daily app limit: \(dailyLimit) min", value: $dailyLimit, in: 15...360, step: 15)
            Toggle("Bedtime mode", isOn: $bedtimeEnabled)

            Section("About restrictions") {
#if os(iOS)
                Text("Family Controls requires the matching Apple entitlement and a compatible device. Some restrictions only work when the app is distributed through an approved family controls setup.")
#else
                Text("These preferences are saved in Pylls. App restrictions on a Mac are managed in System Settings → Screen Time.")
#endif
            }
        }
        .navigationTitle("Settings")
    }
}
