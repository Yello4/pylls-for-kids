import SwiftUI
#if os(iOS)
import FamilyControls
#endif

/// The Grown-ups area, opened from the lock button on Home and locked behind
/// the Parent PIN (and optional Face ID / Touch ID). It locks again when closed.
struct GrownUpsSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            Group {
                if model.parentalModeLocked {
                    ParentPINView {
                        model.unlockParentControls()
                    }
                } else {
                    GrownUpsView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onDisappear {
            model.lockParentControls()
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background {
                model.lockParentControls()
            }
        }
#if os(macOS)
        .frame(minWidth: 520, minHeight: 640)
#endif
    }
}

private struct GrownUpsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: LauncherStore
    @AppStorage(ParentBiometricPreference.key) private var biometricEnabled = ParentBiometricPreference.defaultValue
    @AppStorage(PyllsSettingsKeys.childName) private var childName = PyllsSettingsKeys.defaultChildName
    @State private var showingAddShortcut = false
    @State private var showingAddBook = false
    @AppStorage(KidLock.macKidLockKey) private var macKidLock = true

    var body: some View {
        List {
            Section {
                TextField("Child’s name", text: $childName)
            } header: {
                Text("Child")
            } footer: {
                Text("Used in the Home greeting, like “Good morning, \(childName.isEmpty ? "friend" : childName).”")
            }

            Section {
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
            } header: {
                Text("Apps")
            } footer: {
                Text("All apps show in Search. Turn on Home to also show one on the Home screen.")
            }

            Section("Books") {
                if store.books.isEmpty {
                    Text("No books yet. Add a book with a title, a link, and an optional cover photo. Books show in Search.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.books) { book in
                        BookRow(book: book) {
                            store.removeBook(book)
                        }
                    }
                    .onDelete { offsets in
                        let items = offsets.map { store.books[$0] }
                        items.forEach(store.removeBook)
                    }
                    .onMove(perform: store.moveBooks)
                }

                Button {
                    showingAddBook = true
                } label: {
                    Label("Add Book", systemImage: "book.closed.fill")
                }
            }

#if os(iOS)
            GuidedAccessSection()

            Section("Screen Time") {
                NavigationLink("Manage allowed apps") {
                    AppPickerView()
                }
            }
#endif

#if os(macOS)
            Section {
                Toggle("Kid Lock", isOn: $macKidLock)
                    .onChange(of: macKidLock) { _ in MacKidLock.shared.apply() }
            } header: {
                Text("Keep your child in Pylls")
            } footer: {
                Text("While Kid Lock is on, Pylls fills the screen and hides the Dock and menu bar; switching apps, Force Quit, Hide, and logging out are blocked; and quitting needs Touch ID or your Parent PIN. Links open inside Pylls. A Mac can still be shut down with its power button.")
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
                    NavigationLink("Change Parent PIN") { ChangeParentPINView() }
                } else {
                    Text("Face ID or Touch ID isn’t available on this device. The Grown-ups area uses your Parent PIN.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    NavigationLink("Change Parent PIN") { ChangeParentPINView() }
                }
            }

            Section("How shortcuts work") {
#if os(iOS)
                Text("App shortcuts use URL schemes and only work when that app is installed and supports the link. iOS doesn’t let Pylls list or launch installed apps by name. Websites and books open inside Pylls. The link pylls://search opens the Search screen.")
                Text("The Parent PIN protects this area, but iOS won’t let an app require its own PIN when someone presses Home or switches apps. To keep your child in Pylls, use Guided Access (Settings → Accessibility → Guided Access), then triple-click the side button in Pylls and tap Start.")
#else
                Text("App shortcuts use URL schemes and open in the matching Mac app when one is installed. Websites and books open in your default browser. The link pylls://search opens the Search screen.")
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
        .sheet(isPresented: $showingAddBook) {
            AddBookView { book, coverImageData in
                store.addBook(book, coverImageData: coverImageData)
            }
        }
    }
}

private struct ShortcutRow: View {
    @EnvironmentObject private var store: LauncherStore
    let shortcut: KidAppShortcut
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ShortcutIconView(shortcut: shortcut)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(shortcut.name).font(.headline)
                Text(shortcut.urlString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Toggle("Home", isOn: Binding(
                get: { shortcut.showOnHome },
                set: { store.setShowOnHome($0, for: shortcut) }
            ))
            .fixedSize()
#if os(macOS)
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

private struct BookRow: View {
    let book: KidBook
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            BookCoverView(book: book)
                .frame(width: 30, height: 45)
            VStack(alignment: .leading, spacing: 3) {
                Text(book.title).font(.headline)
                Text(book.urlString)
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
            .accessibilityLabel("Remove \(book.title)")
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
