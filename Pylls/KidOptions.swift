import SwiftUI
import Security

// MARK: - Kids' choices (no PIN): Pyll's color, Pyll's voice, snow, name, asking a grown-up

enum KidOptionKeys {
    static let pyllColor = "pylls.kid.pyll-color.v1"
    static let snow = "pylls.kid.snow.v1"
    static let kidsCanRename = "pylls.kid.can-rename.v1"
    static let voiceMuted = "pylls.voice.muted"
}

/// Colors a kid can pick for Pyll. Pyll is drawn blue; each color is a hue turn of that blue.
enum PyllColor: String, CaseIterable, Identifiable {
    case blue, purple, pink, red, orange, yellow, green, teal

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// Degrees to turn Pyll's original blue to this color.
    var hue: Double {
        switch self {
        case .blue: return 0
        case .purple: return 50
        case .pink: return 105
        case .red: return 145
        case .orange: return 175
        case .yellow: return 200
        case .green: return 255
        case .teal: return 320
        }
    }
    var swatch: Color {
        switch self {
        case .blue: return Color(red: 0.25, green: 0.58, blue: 0.95)
        case .purple: return Color(red: 0.58, green: 0.38, blue: 0.95)
        case .pink: return Color(red: 0.96, green: 0.42, blue: 0.75)
        case .red: return Color(red: 0.93, green: 0.27, blue: 0.27)
        case .orange: return Color(red: 0.98, green: 0.58, blue: 0.20)
        case .yellow: return Color(red: 0.98, green: 0.82, blue: 0.20)
        case .green: return Color(red: 0.30, green: 0.78, blue: 0.40)
        case .teal: return Color(red: 0.20, green: 0.78, blue: 0.78)
        }
    }
    static var current: PyllColor {
        PyllColor(rawValue: UserDefaults.standard.string(forKey: KidOptionKeys.pyllColor) ?? "") ?? .blue
    }
}

/// Tints Pyll with the color the kid picked.
struct PyllTint: ViewModifier {
    @AppStorage(KidOptionKeys.pyllColor) private var colorRaw = PyllColor.blue.rawValue
    func body(content: Content) -> some View {
        content.hueRotation(.degrees((PyllColor(rawValue: colorRaw) ?? .blue).hue))
    }
}

extension View {
    func pyllTint() -> some View { modifier(PyllTint()) }
}

/// The small button beside the lock that opens the kids' option center.
struct KidOptionsButton: View {
    var size: CGFloat = 84
    let group: AgeGroup
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LauncherStore
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: "paintpalette.fill")
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: size, height: size)
                .background(LinearGradient(colors: [Color(red: 1.0, green: 0.55, blue: 0.35), Color(red: 0.95, green: 0.35, blue: 0.65)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                .shadow(color: Color.pink.opacity(0.35), radius: size * 0.12, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("My options")
        .sheet(isPresented: $showing) { KidOptionsView(group: group).environmentObject(model).environmentObject(library) }
        .onAppear {
#if DEBUG
            if DebugLaunch.startScreen == "kidoptions" || DebugLaunch.startScreen == "sibling" { showing = true }
#endif
        }
    }
}

struct KidOptionsView: View {
    let group: AgeGroup
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: LauncherStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(KidOptionKeys.pyllColor) private var colorRaw = PyllColor.blue.rawValue
    @AppStorage(KidOptionKeys.snow) private var snow = true
    @AppStorage(KidOptionKeys.voiceMuted) private var voiceMuted = false
    @AppStorage(KidOptionKeys.kidsCanRename) private var canRename = true
    @AppStorage(PyllsSettingsKeys.childName) private var childName = PyllsSettingsKeys.defaultChildName
    @AppStorage(HolidayTheme.modeKey) private var holidayMode = "auto"
    @AppStorage(SiblingSettings.enabledKey) private var siblingEnabled = false
    @AppStorage(SiblingSettings.nameKey) private var siblingName = ""
    @State private var asked: String?
    @State private var showingSibling = false

    private let columns = [GridItem(.adaptive(minimum: 64), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Spacer()
                        PyllLogo().frame(width: 120, height: 70)
                        Spacer()
                    }
                    .padding(.top, 8)

                    card("Pyll’s color") {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(PyllColor.allCases) { color in
                                Button { colorRaw = color.rawValue } label: {
                                    Circle()
                                        .fill(color.swatch)
                                        .frame(width: 56, height: 56)
                                        .overlay(Circle().stroke(Color.white, lineWidth: colorRaw == color.rawValue ? 4 : 0))
                                        .overlay(Circle().stroke(PyllsTheme.ink, lineWidth: colorRaw == color.rawValue ? 2 : 0).padding(-3))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(color.title)
                                .accessibilityAddTraits(colorRaw == color.rawValue ? .isSelected : [])
                            }
                        }
                    }

                    card("Pyll and me") {
                        Toggle("Pyll talks out loud", isOn: Binding(get: { !voiceMuted }, set: { voiceMuted = !$0 }))
                        if HolidayTheme.isActive(mode: holidayMode) {
                            Toggle("Snow on my screen", isOn: $snow)
                        }
                        if canRename {
                            TextField("What should Pyll call you?", text: $childName)
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    card("Ask a grown-up") {
                        ForEach(["More screen time", "A new app or game", "Help with something"], id: \.self) { text in
                            Button {
                                KidRulesStore.shared.addRequest(text, group: group)
                                asked = text
                            } label: {
                                Label(text, systemImage: "hand.raised.fill")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.bordered)
                        }
                        if let asked {
                            Text("Sent: “\(asked)”. A grown-up will see it by the lock.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if siblingEnabled {
                        Button { showingSibling = true } label: {
                            Label(siblingName.isEmpty ? "Older sibling settings" : "\(siblingName)’s settings", systemImage: "person.2.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    }
                }
                .padding(20)
            }
            .background(LinearGradient(colors: [Color(red: 1.0, green: 0.95, blue: 0.85), Color(red: 0.88, green: 0.94, blue: 1.0)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .navigationTitle("My options")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showingSibling) { SiblingSheet().environmentObject(model).environmentObject(library) }
            .onAppear {
#if DEBUG
                if DebugLaunch.startScreen == "sibling" { showingSibling = true }
#endif
            }
        }
#if os(macOS)
        .frame(minWidth: 460, minHeight: 620)
#endif
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(PyllsTheme.heavy(15))
                .foregroundStyle(PyllsTheme.ink)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Older sibling: their own PIN, a Grown-ups-style panel without the parent-only parts

enum SiblingSettings {
    static let enabledKey = "pylls.sibling.enabled.v1"
    static let nameKey = "pylls.sibling.name.v1"
    static let canLeaveKey = "pylls.sibling.can-approve-leave.v1"

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) && SiblingPINStore.read() != nil }
    static var canApproveLeave: Bool { isEnabled && UserDefaults.standard.bool(forKey: canLeaveKey) }
    static var name: String {
        let n = UserDefaults.standard.string(forKey: nameKey) ?? ""
        return n.isEmpty ? "Older sibling" : n
    }
}

enum SiblingPINStore {
    private static let service = Bundle.main.bundleIdentifier ?? "com.yello4.pylls"
    private static let account = "siblingPIN"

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
              let data = result as? Data else { return nil }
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

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Asks for the sibling PIN.
struct SiblingPINView: View {
    var title: String
    let onUnlock: () -> Void
    @State private var pin = ""
    @State private var message: String?

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "person.2.circle.fill")
                .font(.system(size: 58))
                .foregroundStyle(.orange)
                .padding(.top, 20)
            Text(title).font(.title.bold()).multilineTextAlignment(.center)
            Text("Enter \(SiblingSettings.name)’s PIN.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            SecureField("Sibling PIN", text: $pin)
                .pinFieldStyle()
                .onChange(of: pin) { newValue in
                    let filtered = String(newValue.filter(\.isNumber).prefix(6))
                    if filtered != newValue { pin = filtered }
                }
                .onSubmit(submit)
            if let message {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
            Button(action: submit) {
                Text("Unlock").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(pin.isEmpty)
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func submit() {
        guard let saved = SiblingPINStore.read(), saved == pin else {
            message = "That PIN isn’t right."
            pin = ""
            return
        }
        onUnlock()
    }
}

/// The sibling's settings: the same as Grown-ups, minus the parent-only parts.
struct SiblingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var unlocked = false

    var body: some View {
        NavigationStack {
            Group {
                if unlocked {
                    GrownUpsView(sibling: true)
                } else {
                    SiblingPINView(title: "\(SiblingSettings.name)’s settings") { unlocked = true }
                }
            }
            .navigationTitle(SiblingSettings.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
        .onAppear {
#if DEBUG
            if DebugLaunch.screenshotUnlocked { unlocked = true }
#endif
        }
#if os(macOS)
        .frame(minWidth: 520, minHeight: 640)
#endif
    }
}

/// In Grown-ups: turn on the older sibling, give them a PIN, and open their panel.
struct SiblingGrownUpsSection: View {
    @AppStorage(SiblingSettings.enabledKey) private var enabled = false
    @AppStorage(SiblingSettings.nameKey) private var name = ""
    @AppStorage(SiblingSettings.canLeaveKey) private var canLeave = true
    @AppStorage(KidOptionKeys.kidsCanRename) private var kidsCanRename = true
    @State private var newPIN = ""
    @State private var status: String?
    @State private var hasPIN = SiblingPINStore.read() != nil

    var body: some View {
        Section {
            Toggle("Kids can change what Pyll calls them", isOn: $kidsCanRename)
        } header: {
            Text("My options (for kids)")
        } footer: {
            Text("The palette button by the lock lets kids pick Pyll’s color, turn Pyll’s voice and the snow on or off, and ask a grown-up for something. No PIN needed.")
        }

        Section {
            Toggle("Older sibling helper", isOn: $enabled)
            if enabled {
                TextField("Sibling’s name (optional)", text: $name)
                SecureField(hasPIN ? "New sibling PIN (4–6 digits)" : "Sibling PIN (4–6 digits)", text: $newPIN)
                    .pinFieldStyle()
                    .onChange(of: newPIN) { v in
                        let f = String(v.filter(\.isNumber).prefix(6))
                        if f != v { newPIN = f }
                    }
                Button(hasPIN ? "Change sibling PIN" : "Save sibling PIN") {
                    guard (4...6).contains(newPIN.count) else { status = "Use 4 to 6 digits."; return }
                    guard newPIN != ParentPINStore.read() else { status = "Pick a PIN that’s different from yours."; return }
                    if SiblingPINStore.save(newPIN) { hasPIN = true; status = "Saved."; newPIN = "" }
                    else { status = "Couldn’t save the PIN on this device." }
                }
                .disabled(newPIN.isEmpty)
                if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
                Toggle("Sibling can OK leaving Pylls", isOn: $canLeave)
                if hasPIN {
                    NavigationLink("Open \(name.isEmpty ? "sibling" : name)’s settings") {
                        GrownUpsView(sibling: true)
                    }
                    Button("Remove sibling PIN", role: .destructive) {
                        SiblingPINStore.delete(); hasPIN = false; status = nil
                    }
                }
            }
        } header: {
            Text("Older sibling")
        } footer: {
            Text("An older brother or sister gets their own PIN and the same settings as Grown-ups: shortcuts, apps, games, books, screen time, holiday, and requests. They can’t change your Parent PIN, Face ID, the leave-Pylls lock, Kid Lock, Guided Access, Screen Time apps, Pyll AI keys, or these sibling settings. They open it from the palette button on Home.")
        }
    }
}
