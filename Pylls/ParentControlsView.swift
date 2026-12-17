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
    @AppStorage(AgeGroup.chosenKey) private var ageGroupChosen = false
    @AppStorage(HolidayKeys.tourSeen) private var tourSeen = false

    var body: some View {
        NavigationStack {
            Group {
                if model.parentalModeLocked {
                    ParentPINView {
                        model.unlockParentControls()
                    }
                } else if !ageGroupChosen && !tourSeen {
                    // First run: a short, skippable tour right after the Parent PIN is created.
                    ParentTourView { tourSeen = true }
                } else if !ageGroupChosen {
                    // First setup: right after the Parent PIN is created.
                    AgeGroupSetupView { ageGroupChosen = true }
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
        .onAppear {
#if DEBUG
            if DebugLaunch.screenshotUnlocked {
                ageGroupChosen = true
                tourSeen = true
                model.unlockParentControls()
            }
#endif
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

struct GrownUpsView: View {
    @AppStorage(ParentUnlock.mathKey) private var mathUnlock = true
    /// True when an older sibling opened it with their PIN: parent-only parts are hidden.
    var sibling: Bool = false
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: LauncherStore
    @AppStorage(ParentBiometricPreference.key) private var biometricEnabled = ParentBiometricPreference.defaultValue
    @AppStorage(PyllsSettingsKeys.childName) private var childName = PyllsSettingsKeys.defaultChildName
    @State private var showingAddShortcut = false
    @State private var showingAddBook = false
    @State private var showingAddApp = false
    @State private var showingAddPDF = false
    @State private var showingAddWebsite = false
    @State private var appSearchQuery = ""
    @State private var gamesManagerGroup: AgeGroup?
    @ObservedObject private var rules = KidRulesStore.shared
    @AppStorage(KidFeatureKeys.learnTile) private var learnTile = true
    @AppStorage(HolidayTheme.modeKey) private var holidayMode = "auto"
    @AppStorage(KidLock.macKidLockKey) private var macKidLock = true
    @AppStorage(LeaveGate.key) private var leaveGate = true
    @AppStorage(LiquidGlass.key) private var liquidGlass = false
    @AppStorage(AgeGroup.storageKey) private var ageGroupRaw = AgeGroup.default.rawValue
    @AppStorage(AgeGroup.littleLabelsKey) private var littleLabels = true

    @AppStorage(DualScreenSettings.enabledKey) private var dualEnabled = true
    @AppStorage(DualScreenSettings.leftKey) private var dualLeftRaw = AgeGroup.little.rawValue
    @AppStorage(DualScreenSettings.rightKey) private var dualRightRaw = AgeGroup.tweens.rawValue
    @AppStorage(DualScreenSettings.leftNameKey) private var dualLeftName = ""
    @AppStorage(DualScreenSettings.rightNameKey) private var dualRightName = ""

    private var ageGroup: AgeGroup { AgeGroup(rawValue: ageGroupRaw) ?? .default }

    private var dualSection: some View {
        Section {
            Toggle("Show two launchers when unfolded", isOn: $dualEnabled)
            if dualEnabled {
                Picker("Left side", selection: $dualLeftRaw) {
                    ForEach(AgeGroup.allCases) { Text($0.title).tag($0.rawValue) }
                }
                TextField("Left child’s name (optional)", text: $dualLeftName)
                Picker("Right side", selection: $dualRightRaw) {
                    ForEach(AgeGroup.allCases) { Text($0.title).tag($0.rawValue) }
                }
                TextField("Right child’s name (optional)", text: $dualRightName)
            }
        } header: {
            Text("Dual screen")
        } footer: {
            Text("On a wide screen, like a foldable iPhone unfolded, an iPad, or a wide Mac window, Pylls shows two launchers side by side, each with its own tiles, Search, books, and Ask Pyll. Folded, it shows one launcher (the age group above). Names left empty use the child’s name.")
        }
    }

    @ViewBuilder
    private var familySections: some View {
            if !rules.data.requests.isEmpty {
                Section {
                    ForEach(rules.data.requests) { request in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(request.text).font(.headline)
                                Text("\(AgeGroup(rawValue: request.group)?.title ?? request.group) · \(request.date.formatted(date: .omitted, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if request.text == "More screen time", let group = AgeGroup(rawValue: request.group) {
                                Button("+15 min") {
                                    rules.extend(minutes: 15, for: group)
                                    rules.removeRequest(request)
                                }
                                .buttonStyle(.bordered)
                            }
                            Button("Done") { rules.removeRequest(request) }
                                .buttonStyle(.bordered)
                        }
                    }
                    Button("Clear all requests", role: .destructive) { rules.clearRequests() }
                } header: {
                    HStack(spacing: 6) {
                        Text("Asked a grown-up")
                        Text("\(rules.data.requests.count)")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Color.red, in: Capsule())
                    }
                }
            }

            Section {
                Picker("Holiday theme", selection: $holidayMode) {
                    Text("Auto").tag("auto")
                    Text("On").tag("on")
                    Text("Off").tag("off")
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Holiday theme")
            } footer: {
                Text("Auto turns on snow, a festive background, and Pyll’s Santa hat from Dec 1 to Jan 1, with “Merry Christmas” on Dec 24–25. Applies to every age group and both sides of Dual screen.")
            }

            GrownUpsHolidaySections()

            Section {
                ForEach(AgeGroup.allCases) { group in
                    NavigationLink {
                        GamesManagerView(group: group).environmentObject(store)
                    } label: {
                        HStack {
                            Label("\(group.title) games", systemImage: "gamecontroller.fill")
                            Spacer()
                            Text("\(store.games(for: group).count)").foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Games")
            } footer: {
                Text("The Games tile opens a Games screen for each age group. Add, remove, and reorder its games here.")
            }

            Section {
                NavigationLink {
                    ScreenTimeSettingsView(group: ageGroup)
                } label: {
                    Label("Screen time & bedtime", systemImage: "hourglass")
                }
                NavigationLink {
                    ActivityLogView()
                } label: {
                    Label("Activity log", systemImage: "list.bullet.rectangle")
                }
                Toggle(isOn: $learnTile) {
                    Label("Learn tile (Little Kids)", systemImage: "textformat.abc")
                }
                NavigationLink {
                    StickerSettingsView()
                } label: {
                    HStack {
                        Label("Stars & reading (Kids)", systemImage: "star.fill")
                        Spacer()
                        Text("\(rules.data.stars) ★").foregroundStyle(.secondary)
                    }
                }
                NavigationLink {
                    HomeworkSettingsView().environmentObject(store)
                } label: {
                    Label("Homework mode (Tweens)", systemImage: "graduationcap.fill")
                }
                NavigationLink {
                    ApprovedSitesView()
                } label: {
                    HStack {
                        Label("Approved websites (Tweens)", systemImage: "checkmark.shield.fill")
                        Spacer()
                        Text(rules.data.approvedSitesEnabled ? "On" : "Off").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Kids’ rules")
            } footer: {
                Text("Everything here is stored only on this device.")
            }
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
        List {
            Section {
                addButton("App", detail: appDetail, symbol: "app.badge.fill", color: PyllsTheme.band) {
                    appSearchQuery = ""
                    showingAddApp = true
                }
                addButton("PDF book", detail: "Import a .pdf; it opens in Pylls’ reader", symbol: "doc.richtext.fill", color: .orange) {
                    showingAddPDF = true
                }
                addButton("Website", detail: "Name + address; opens inside Pylls", symbol: "globe", color: .green) {
                    showingAddWebsite = true
                }
                addButton("Game", detail: "Curated, App Store games, or a web game", symbol: "gamecontroller.fill", color: .red) {
                    gamesManagerGroup = ageGroup
                }
            } header: {
                Text("Add")
            }

            familySections

            Section {
                Picker("Age group", selection: $ageGroupRaw) {
                    ForEach(AgeGroup.allCases) { group in
                        Text("\(group.title) (\(group.ages))").tag(group.rawValue)
                    }
                }
                if ageGroup == .little {
                    Toggle("Show names under tiles", isOn: $littleLabels)
                }
            } header: {
                Text("Age group")
            } footer: {
                Text(ageGroup.summary + " Switching keeps everything you’ve added; each group has its own Home tiles.")
            }

            dualSection

            Section {
                TextField("Child’s name", text: $childName)
                ProfilePhotoPicker()
                DisclosureGroup("Preset profile pictures") {
                    ProfilePresetGrid(editable: true)
                }
            } header: {
                Text("Child")
            } footer: {
                Text("Used in the Home greeting, like “Good morning, \(childName.isEmpty ? "friend" : childName).” The profile picture shows next to it.")
            }

            Section {
                if store.shortcuts.isEmpty {
                    Text("No shortcuts yet. Add an app using its link (URL scheme) or a website.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.shortcuts) { shortcut in
                        ShortcutRow(shortcut: shortcut, ageGroup: ageGroup) {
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
                    Label("Add Custom Shortcut", systemImage: "plus.circle.fill")
                }
            } header: {
                Text("Apps and websites")
            } footer: {
                Text("All apps show in Search. Home puts one on the \(ageGroup.title) Home screen; other age groups keep their own choices.\(ageGroup == .little ? " Little Kids shows the first 4." : "")")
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
                    Label("Add Link Book", systemImage: "book.closed.fill")
                }
                Button {
                    showingAddPDF = true
                } label: {
                    Label("Add PDF Book", systemImage: "doc.richtext")
                }
            }

            MoviesManagerSection()

            if !sibling {
            Section {
                Toggle("Grown-up OK to leave Pylls", isOn: $leaveGate)
            } header: {
                Text("Leaving Pylls")
            } footer: {
                Text("When your child taps an app, game, or App Store link that would leave Pylls, it asks for Face ID, Touch ID, or your Parent PIN first. Websites still open inside Pylls.")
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

            PyllAISection()

            Section {
                Toggle("Liquid Glass", isOn: $liquidGlass)
            } header: {
                Text("Look")
            } footer: {
                Text("Off keeps the classic Pylls look. " + LiquidGlass.settingFootnote)
            }

            Section("Security") {
                Toggle("Unlock with a math problem", isOn: $mathUnlock)
                Text("Grown-ups solve a 7th-grade-and-up problem (like 4x + 9 = 41) instead of typing the PIN. Face ID or Touch ID is asked first, and your Parent PIN is the backup.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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

            SiblingGrownUpsSection()

            PyllotLinkSection()
                .id("pylls-pyllot")
            }

            Section("How shortcuts work") {
#if os(iOS)
                Text("App shortcuts use URL schemes and only work when that app is installed and supports the link. iOS doesn’t let Pylls list or launch installed apps by name. Websites, link books, and PDF books open inside Pylls. The link pylls://search opens the Search screen.")
                Text("The Parent PIN protects this area, but iOS won’t let an app require its own PIN when someone presses Home or switches apps. To keep your child in Pylls, use Guided Access (Settings → Accessibility → Guided Access), then triple-click the side button in Pylls and tap Start.")
#else
                Text("App shortcuts use URL schemes and open in the matching Mac app when one is installed. Websites and link books open inside Pylls; PDF books open in Pylls’ reader. Apps from /Applications launch directly when Kid Lock is off. The link pylls://search opens the Search screen.")
                Text("Screen Time controls are only available in the iPhone and iPad version of Pylls. On a Mac, use System Settings → Screen Time.")
#endif
            }

            if !sibling {
            Section {
                Button("Lock Grown-ups area", role: .destructive) {
                    model.lockParentControls()
                }
            }
            }
        }
        .onAppear {
            if DebugLaunch.grownUpsPyllot {
                Task {
                    try? await Task.sleep(nanoseconds: 800_000_000)
                    withAnimation { scrollProxy.scrollTo("pylls-pyllot", anchor: .top) }
                }
                return
            }
            guard DebugLaunch.grownUpsHoliday else { return }
            Task {
                try? await Task.sleep(nanoseconds: 800_000_000)
                withAnimation { scrollProxy.scrollTo("pylls-christmas", anchor: .top) }
            }
        }
        }
        .navigationTitle(sibling ? SiblingSettings.name : "Grown-ups")
#if os(iOS)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                EditButton()
            }
        }
#endif
        .navigationDestination(isPresented: Binding(
            get: { gamesManagerGroup != nil },
            set: { if !$0 { gamesManagerGroup = nil } }
        )) {
            GamesManagerView(group: gamesManagerGroup ?? ageGroup).environmentObject(store)
        }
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
        .sheet(isPresented: $showingAddApp) {
            AddAppView(initialQuery: appSearchQuery)
                .environmentObject(store)
        }
        .sheet(isPresented: $showingAddPDF) {
            AddPDFBookView { book, coverData in
                store.addBook(book, coverImageData: coverData)
            }
        }
        .sheet(isPresented: $showingAddWebsite) {
            AddWebsiteView { shortcut, photoData in
                store.add(shortcut, tileImageData: photoData)
            }
        }
        .onAppear {
#if DEBUG
            if let group = DebugLaunch.screenshotGamesManager, gamesManagerGroup == nil {
                Task {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    gamesManagerGroup = group
                }
            }
            if let query = DebugLaunch.appSearch, !query.isEmpty, !showingAddApp {
                appSearchQuery = query
                Task {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    showingAddApp = true
                }
            }
#endif
        }
    }

    private var appDetail: String {
#if os(iOS)
        "Popular kids apps, App Store search, or a custom link"
#else
        "Apps on this Mac, App Store search, or a custom link"
#endif
    }

    private func addButton(_ title: String, detail: String, symbol: String, color: Color,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 38, height: 38)
                    .background(color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(Color.primary)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(color)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add \(title)")
    }
}

private struct ShortcutRow: View {
    @EnvironmentObject private var store: LauncherStore
    let shortcut: KidAppShortcut
    let ageGroup: AgeGroup
    let onRemove: () -> Void
    @State private var editingIcon = false

    private var detail: String {
        if let path = shortcut.macAppPath { return path }
        return shortcut.urlString
    }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                editingIcon = true
            } label: {
                ShortcutIconView(shortcut: shortcut)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Change the icon for \(shortcut.name)")
            VStack(alignment: .leading, spacing: 3) {
                Text(shortcut.name).font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Toggle("Home", isOn: Binding(
                get: { shortcut.isOnHome(for: ageGroup) },
                set: { store.setOnHome($0, for: shortcut, group: ageGroup) }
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
            Button("Change Icon") { editingIcon = true }
            Button("Remove", role: .destructive, action: onRemove)
        }
        .sheet(isPresented: $editingIcon) {
            EditIconView(shortcut: shortcut)
                .environmentObject(store)
        }
    }
}

/// Grown-ups: change a tile's picture (photo, App Store icon, or the original) and color.
struct EditIconView: View {
    @EnvironmentObject private var store: LauncherStore
    @Environment(\.dismiss) private var dismiss
    let shortcut: KidAppShortcut

    @State private var photoData: Data?
    @State private var colorIndex: Int
    @State private var resetPicture = false
    @State private var message: String?
    @State private var fetching = false

    init(shortcut: KidAppShortcut) {
        self.shortcut = shortcut
        _colorIndex = State(initialValue: shortcut.colorIndex)
    }

    private var current: KidAppShortcut {
        store.shortcuts.first { $0.id == shortcut.id } ?? shortcut
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        ShortcutIconView(shortcut: current)
                            .frame(width: 96, height: 96)
                        Spacer()
                    }
                    Text(current.name).font(.headline).frame(maxWidth: .infinity)
                }

                PhotoPickerSection(
                    title: "New picture",
                    chooseLabel: "Choose a Photo",
                    note: "Pick any photo or saved icon image. Only the tile’s picture changes; it still opens the same app.",
                    photoData: $photoData,
                    onError: { message = $0 }
                )

                Section {
                    if let id = current.appStoreID {
                        Button {
                            Task { await useAppStoreIcon(id) }
                        } label: {
                            Label(fetching ? "Getting icon…" : "Use the App Store icon", systemImage: "square.and.arrow.down")
                        }
                        .disabled(fetching)
                    }
                    Button("Reset to the original picture") {
                        photoData = nil
                        resetPicture = true
                        store.updateIcon(for: current, imageData: nil, colorIndex: colorIndex, resetPicture: true)
                    }
                }

                Section("Tile color") {
                    ColorSwatchPicker(colorIndex: $colorIndex)
                }

                if let message {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Change Icon")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if store.updateIcon(for: current, imageData: photoData, colorIndex: colorIndex) {
                            dismiss()
                        } else {
                            message = "The picture couldn’t be saved. Please try another one."
                        }
                    }
                }
            }
        }
#if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
#endif
    }

    private func useAppStoreIcon(_ id: Int) async {
        fetching = true
        defer { fetching = false }
        guard let result = await AppStoreSearch.lookup(id: id),
              let file = await AppStoreSearch.cacheIcon(from: result.artworkURL) else {
            message = "Couldn’t get the App Store icon. Check the internet connection."
            return
        }
        store.setTileImageFile(file, for: current.id)
        photoData = nil
    }
}

private struct BookRow: View {
    let book: KidBook
    let onRemove: () -> Void

    private var detail: String {
        var text = book.isPDF ? "PDF · opens in Pylls" : book.urlString
        if let groups = book.ageGroups {
            let names = groups.compactMap { AgeGroup(rawValue: $0)?.title }
            text += " · " + names.joined(separator: ", ") + " only"
        }
        return text
    }

    var body: some View {
        HStack(spacing: 12) {
            BookCoverView(book: book)
                .frame(width: 30, height: 45)
            VStack(alignment: .leading, spacing: 3) {
                Text(book.title).font(.headline)
                Text(detail)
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
