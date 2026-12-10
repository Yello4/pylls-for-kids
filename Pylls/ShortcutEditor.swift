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
    @State private var assetName: String?
    @State private var fallbackURLString = ""
    @State private var showOnHome = true
    @State private var photoData: Data?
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
                    TextField("Backup link (optional), e.g. https://…", text: $fallbackURLString)
                        .urlFieldStyle()
                    Text("The backup link opens if the app link can’t (for example, the app isn’t installed). On Mac, the backup link is used for app links.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle("Show on Home", isOn: $showOnHome)
                }

                Section("App picker") {
                    NavigationLink {
                        ShortcutPickerView { preset in
                            name = preset.name
                            urlString = preset.urlString
                            symbol = preset.symbol
                            colorIndex = preset.colorIndex
                            assetName = preset.assetName
                            fallbackURLString = preset.fallbackURLString ?? ""
                        }
                    } label: {
                        Label("Choose an app or website", systemImage: "square.grid.2x2.fill")
                    }
                    Text("Suggestions are shortcuts you can add; Pylls can’t check which apps are installed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                PhotoPickerSection(
                    title: "Tile picture",
                    chooseLabel: "Choose a Photo or App Icon",
                    note: "Choose a photo or an app-icon image saved in Photos. This changes the tile picture; the app link above still controls what opens.",
                    photoData: $photoData,
                    onError: { message = $0 }
                )
                builtInSymbolSection

                Section("Tile color") {
                    ColorSwatchPicker(colorIndex: $colorIndex)
                }

                Section {
                    Text("Ask the app developer for its URL scheme if you don’t know it. Some apps don’t provide a launch link.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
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

    private var builtInSymbolSection: some View {
        Section("Built-in picture") {
            if let art = BundledArt.image(named: assetName) {
                HStack(spacing: 12) {
                    Image(platformImage: art)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 48, height: 48)
                        .clipShape(Circle())
                    Text("Using the app’s picture. Pick a symbol below to use a symbol instead.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            symbolGrid
        }
    }

    private var symbolGrid: some View {
        Group {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                ForEach(symbols, id: \.self) { item in
                    Button {
                        symbol = item
                        assetName = nil
                    } label: {
                        Image(systemName: item)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(symbol == item ? Color.white : Color.primary)
                            .frame(width: 42, height: 42)
                            .background(symbol == item ? AnyShapeStyle(LauncherPalette.gradient(at: colorIndex)) : AnyShapeStyle(Color.pyllsSecondaryBackground),
                                        in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item)
                }
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, Self.isValidURL(trimmedURL) else {
            message = "Enter a name and a valid app URL scheme or web link."
            return
        }
        let trimmedFallback = fallbackURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedFallback.isEmpty || Self.isValidURL(trimmedFallback) else {
            message = "The backup link isn’t valid. Fix it or leave it empty."
            return
        }
        let shortcut = KidAppShortcut(name: trimmedName, urlString: trimmedURL, symbol: symbol, colorIndex: colorIndex,
                                      assetName: assetName, showOnHome: showOnHome,
                                      fallbackURLString: trimmedFallback.isEmpty ? nil : trimmedFallback)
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
    var assetName: String? = nil
    var fallbackURLString: String? = nil

    var id: String { name + urlString }

    static let pylls = [
        ShortcutPreset(name: "Search", urlString: PyllsLink.search, symbol: "magnifyingglass", colorIndex: LauncherPalette.searchPurple,
                       assetName: "tile-search")
    ]

    /// The Pylls defaults, with their bundled pictures.
    static let kids = LauncherStore.defaultShortcuts
        .filter { !PyllsLink.isSearch($0.urlString) }
        .map { ShortcutPreset(name: $0.name, urlString: $0.urlString, symbol: $0.symbol, colorIndex: $0.colorIndex,
                              assetName: $0.assetName, fallbackURLString: $0.fallbackURLString) }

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
            Section("Pylls") {
                ForEach(ShortcutPreset.pylls) { preset in
                    presetRow(preset)
                }
            }

            Section("Kids apps") {
                ForEach(ShortcutPreset.kids) { preset in
                    presetRow(preset)
                }
            }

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
                if let art = BundledArt.image(named: preset.assetName) {
                    Image(platformImage: art)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipShape(Circle())
                } else {
                    Image(systemName: preset.symbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(LauncherPalette.gradient(at: preset.colorIndex), in: Circle())
                }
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

/// Grown-up form for adding a book shown in Search.
struct AddBookView: View {
    let onSave: (KidBook, Data?) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var urlString = ""
    @State private var colorIndex = LauncherPalette.royalBlue
    @State private var assetName: String?
    @State private var coverData: Data?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Book details") {
                    TextField("Title", text: $title)
                        .nameFieldStyle()
                    TextField("Link, e.g. https://…", text: $urlString)
                        .urlFieldStyle()
                    Text("The link opens when your child taps the book: a reading website, an e-book page, or an app link.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Suggested books") {
                    ForEach(LauncherStore.defaultBooks) { preset in
                        Button {
                            title = preset.title
                            urlString = preset.urlString
                            colorIndex = preset.colorIndex
                            assetName = preset.assetName
                        } label: {
                            HStack(spacing: 12) {
                                BookCoverView(book: preset).frame(width: 30, height: 45)
                                Text(preset.title).foregroundStyle(Color.primary)
                                Spacer()
                                if assetName == preset.assetName {
                                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                PhotoPickerSection(
                    title: "Cover",
                    chooseLabel: "Choose a Cover Photo",
                    note: "Optional. Without a photo, the cover shows the title on the color below.",
                    photoData: $coverData,
                    onError: { message = $0 }
                )

                Section("Cover color") {
                    ColorSwatchPicker(colorIndex: $colorIndex)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add Book")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !AddShortcutView.isValidURL(urlString))
                }
            }
            .alert("Check the book", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("OK", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
#if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
#endif
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, AddShortcutView.isValidURL(trimmedURL) else {
            message = "Enter a title and a valid link."
            return
        }
        let book = KidBook(title: trimmedTitle, urlString: trimmedURL, colorIndex: colorIndex, assetName: assetName)
        guard onSave(book, coverData) else {
            message = "The cover couldn’t be saved. Please try again or skip the photo."
            return
        }
        dismiss()
    }
}

/// Picks a photo from Photos, resizes it, and hands back JPEG data.
struct PhotoPickerSection: View {
    let title: String
    let chooseLabel: String
    let note: String
    @Binding var photoData: Data?
    let onError: (String) -> Void

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var preview: PlatformImage?

    var body: some View {
        Section(title) {
            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                Label(preview == nil ? chooseLabel : "Change Photo", systemImage: "photo.on.rectangle.angled")
            }

            if let preview {
                Image(platformImage: preview)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .accessibilityLabel("Selected picture")

                Button("Remove photo") {
                    selectedPhoto = nil
                    photoData = nil
                    self.preview = nil
                }
            }

            Text(note)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onChange(of: selectedPhoto) { item in
            load(item)
        }
    }

    private func load(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let optimized = PlatformImageTools.optimizedJPEGData(from: data),
                  let image = PlatformImage(data: optimized) else {
                onError("Couldn’t load that picture. Try another image.")
                return
            }
            photoData = optimized
            preview = image
        }
    }
}

/// Row of gradient color circles.
struct ColorSwatchPicker: View {
    @Binding var colorIndex: Int

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
            ForEach(LauncherPalette.indices, id: \.self) { index in
                Button {
                    colorIndex = index
                } label: {
                    Circle()
                        .fill(LauncherPalette.gradient(at: index))
                        .frame(width: 34, height: 34)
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
}
