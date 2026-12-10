import SwiftUI
import PhotosUI

/// Grown-up form for adding a Home shortcut.
struct AddShortcutView: View {
    let onSave: (KidAppShortcut, Data?) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var urlString = ""
    @State private var symbol = "gamecontroller.fill"
    @State private var colorIndex = 0
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var photoPreview: PlatformImage?
    @State private var message: String?

    private let symbols = [
        "gamecontroller.fill", "book.fill", "paintbrush.fill", "music.note",
        "video.fill", "globe", "puzzlepiece.fill", "star.fill", "heart.fill",
        "pawprint.fill", "camera.fill", "safari.fill"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Shortcut details") {
                    TextField("Name shown to your child", text: $name)
                        .nameFieldStyle()
                    TextField("App link, e.g. youtube://", text: $urlString)
                        .urlFieldStyle()
                }

                Section("App picker") {
                    NavigationLink {
                        ShortcutPickerView { preset in
                            name = preset.name
                            urlString = preset.urlString
                            symbol = preset.symbol
                            colorIndex = preset.colorIndex
                        }
                    } label: {
                        Label("Choose an app or website", systemImage: "square.grid.2x2.fill")
                    }
                    Text("Suggestions are shortcuts you can add; Pylls can’t check which apps are installed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                tilePictureSection
                builtInSymbolSection

                Section("Tile color") {
                    HStack(spacing: 16) {
                        ForEach(LauncherPalette.colors.indices, id: \.self) { index in
                            Button {
                                colorIndex = index
                            } label: {
                                Circle()
                                    .fill(LauncherPalette.color(at: index))
                                    .frame(width: 32, height: 32)
                                    .overlay {
                                        if colorIndex == index {
                                            Image(systemName: "checkmark")
                                                .font(.caption.bold())
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Color option \(index + 1)")
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Text("Ask the app developer for its URL scheme if you don’t know it. Some apps don’t provide a launch link.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .onChange(of: selectedPhoto, perform: loadSelectedPhoto)
            .navigationTitle("Add Shortcut")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !Self.isValidURL(urlString))
                }
            }
            .alert("Check the app link", isPresented: Binding(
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

    private var tilePictureSection: some View {
        Section("Tile picture") {
            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                Label(photoPreview == nil ? "Choose a Photo or App Icon" : "Change Photo or App Icon",
                      systemImage: "photo.on.rectangle.angled")
            }

            if let previewImage = photoPreview {
                Image(platformImage: previewImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .accessibilityLabel("Selected tile picture")

                Button("Use a built-in symbol instead") {
                    selectedPhoto = nil
                    photoData = nil
                    photoPreview = nil
                }
            }

            Text("Choose a photo or an app-icon image saved in Photos. This changes the tile picture; the app link above still controls what opens.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var builtInSymbolSection: some View {
        Section("Built-in symbol") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                ForEach(symbols, id: \.self) { item in
                    Button {
                        symbol = item
                    } label: {
                        Image(systemName: item)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(symbol == item ? Color.white : Color.primary)
                            .frame(width: 42, height: 42)
                            .background(symbol == item ? LauncherPalette.color(at: colorIndex) : Color.pyllsSecondaryBackground,
                                        in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item)
                }
            }
        }
    }

    private func loadSelectedPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let optimizedData = PlatformImageTools.optimizedJPEGData(from: data),
                  let image = PlatformImage(data: optimizedData) else {
                message = "Couldn’t load that picture. Try another image or choose a built-in symbol."
                return
            }
            photoData = optimizedData
            photoPreview = image
            message = nil
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, Self.isValidURL(trimmedURL) else {
            message = "Enter a name and a valid app URL scheme or web link."
            return
        }
        let shortcut = KidAppShortcut(name: trimmedName, urlString: trimmedURL, symbol: symbol, colorIndex: colorIndex)
        guard onSave(shortcut, photoData) else {
            message = "The picture couldn’t be saved. Please try again or use a built-in symbol."
            return
        }
        dismiss()
    }

    static func isValidURL(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = trimmed.firstIndex(of: ":"),
              let url = URL(string: trimmed),
              let scheme = url.scheme,
              !scheme.isEmpty else {
            return false
        }

        let schemeText = trimmed[..<colon]
        guard let first = schemeText.first,
              first.isASCII && first.isLetter,
              schemeText.dropFirst().allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "+.-".contains($0)) }) else {
            return false
        }

        if URLLauncher.isWebsite(url) {
            return url.host != nil
        }
        return true
    }
}

private extension View {
    func nameFieldStyle() -> some View {
#if os(iOS)
        self.textInputAutocapitalization(.words)
#else
        self
#endif
    }

    func urlFieldStyle() -> some View {
#if os(iOS)
        self
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
#else
        self.autocorrectionDisabled()
#endif
    }
}

struct ShortcutPreset: Identifiable {
    let name: String
    let urlString: String
    let symbol: String
    let colorIndex: Int

    var id: String { name }

    static let apps = [
        ShortcutPreset(name: "YouTube", urlString: "youtube://", symbol: "play.rectangle.fill", colorIndex: 0),
        ShortcutPreset(name: "Spotify", urlString: "spotify://", symbol: "music.note", colorIndex: 3),
        ShortcutPreset(name: "Google Maps", urlString: "comgooglemaps://", symbol: "map.fill", colorIndex: 1),
        ShortcutPreset(name: "Apple Maps", urlString: "maps://", symbol: "map.fill", colorIndex: 2)
    ]

    static let websites = [
        ShortcutPreset(name: "YouTube Kids", urlString: "https://www.youtubekids.com", symbol: "play.rectangle.fill", colorIndex: 0),
        ShortcutPreset(name: "PBS KIDS", urlString: "https://pbskids.org", symbol: "tv.fill", colorIndex: 2),
        ShortcutPreset(name: "Khan Academy", urlString: "https://www.khanacademy.org", symbol: "book.fill", colorIndex: 4),
        ShortcutPreset(name: "National Geographic Kids", urlString: "https://kids.nationalgeographic.com", symbol: "globe", colorIndex: 5)
    ]
}

private struct ShortcutPickerView: View {
    let onSelect: (ShortcutPreset) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section("Apps") {
                ForEach(ShortcutPreset.apps) { preset in
                    presetRow(preset)
                }
            }

            Section("Websites") {
                ForEach(ShortcutPreset.websites) { preset in
                    presetRow(preset)
                }
            }

            Section {
                Text("App shortcuts use URL schemes and may work only when the matching app is installed. Websites open inside Pylls on iPhone and iPad, and in the default browser on Mac.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Choose a Shortcut")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private func presetRow(_ preset: ShortcutPreset) -> some View {
        Button {
            onSelect(preset)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: preset.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(LauncherPalette.color(at: preset.colorIndex), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(preset.name).font(.headline)
                    Text(preset.urlString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
