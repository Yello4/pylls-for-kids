import SwiftUI
import PhotosUI

/// The child's profile picture, shown next to the Home greeting. Stored with the tile pictures.
enum ProfilePhotoKeys {
    static let fileName = "pylls.child-photo"
}

/// Round profile picture. Shows the chosen photo, or the child's first letter on a color circle.
struct ProfileAvatar: View {
    let size: CGFloat
    @AppStorage(ProfilePhotoKeys.fileName) private var fileName = ""
    @AppStorage(PyllsSettingsKeys.childName) private var childName = PyllsSettingsKeys.defaultChildName

    var body: some View {
        Group {
            if !fileName.isEmpty, let image = ShortcutImageStore.image(named: fileName) {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    LauncherPalette.gradient(at: 0)
                    Text(initial)
                        .font(.system(size: size * 0.48, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.white, lineWidth: max(2, size * 0.05)))
        .shadow(color: .black.opacity(0.15), radius: 3, y: 2)
        .accessibilityLabel("Profile picture")
    }

    private var initial: String {
        let trimmed = childName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.first.map { String($0).uppercased() } ?? "★"
    }
}

/// Grown-ups row to choose, replace, or remove the profile picture.
struct ProfilePhotoPicker: View {
    @AppStorage(ProfilePhotoKeys.fileName) private var fileName = ""
    @State private var selected: PhotosPickerItem?
    @State private var errorText: String?

    var body: some View {
        HStack(spacing: 14) {
            ProfileAvatar(size: 56)
            VStack(alignment: .leading, spacing: 6) {
                PhotosPicker(selection: $selected, matching: .images) {
                    Text(fileName.isEmpty ? "Choose Profile Picture" : "Replace Profile Picture")
                }
                if !fileName.isEmpty {
                    Button("Remove Picture", role: .destructive) { setFile(nil) }
                        .buttonStyle(.borderless)
                }
                if let errorText {
                    Text(errorText).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .onChange(of: selected) { item in load(item) }
    }

    private func load(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let optimized = PlatformImageTools.optimizedJPEGData(from: data),
                  let saved = ShortcutImageStore.save(optimized) else {
                await MainActor.run { errorText = "Couldn’t load that picture. Try another one." }
                return
            }
            await MainActor.run {
                errorText = nil
                setFile(saved)
                selected = nil
            }
        }
    }

    private func setFile(_ new: String?) {
        let old = fileName
        fileName = new ?? ""
        if !old.isEmpty, old != fileName, !ProfilePresets.load().contains(old) { ShortcutImageStore.delete(named: old) }
    }
}

/// Profile pictures a grown-up saves ahead of time. Kids pick one in My options; grown-ups add or remove them.
enum ProfilePresets {
    static let key = "pylls.child-photo-presets"

    static func load() -> [String] {
        (UserDefaults.standard.array(forKey: key) as? [String]) ?? []
    }

    static func save(_ files: [String]) {
        UserDefaults.standard.set(files, forKey: key)
    }
}

/// Grid of preset pictures. Tap one to make it the profile picture. Grown-ups (editable) can add and remove.
struct ProfilePresetGrid: View {
    let editable: Bool
    @AppStorage(ProfilePhotoKeys.fileName) private var current = ""
    @State private var presets: [String] = ProfilePresets.load()
    @State private var adding: PhotosPickerItem?

    private let columns = [GridItem(.adaptive(minimum: 64), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if presets.isEmpty && editable {
                Text("No preset pictures yet.").font(.footnote).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(presets, id: \.self) { file in
                    Button { current = file } label: {
                        presetImage(file)
                            .frame(width: 64, height: 64)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(current == file ? Color.accentColor : Color.clear, lineWidth: 4))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(current == file ? "Profile picture, selected" : "Profile picture")
                    .contextMenu {
                        if editable {
                            Button("Remove", role: .destructive) { remove(file) }
                        }
                    }
                }
            }
            if editable {
                PhotosPicker(selection: $adding, matching: .images) {
                    Label("Add Preset Picture", systemImage: "plus.circle.fill")
                }
                Text("Kids can pick any of these from My options. Press and hold one to remove it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onChange(of: adding) { item in add(item) }
    }

    @ViewBuilder private func presetImage(_ file: String) -> some View {
        if let image = ShortcutImageStore.image(named: file) {
            Image(platformImage: image).resizable().scaledToFill()
        } else {
            Color.gray.opacity(0.3)
        }
    }

    private func add(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let optimized = PlatformImageTools.optimizedJPEGData(from: data),
                  let saved = ShortcutImageStore.save(optimized) else { return }
            await MainActor.run {
                presets.append(saved)
                ProfilePresets.save(presets)
                adding = nil
            }
        }
    }

    private func remove(_ file: String) {
        presets.removeAll { $0 == file }
        ProfilePresets.save(presets)
        if current == file { current = "" }
        ShortcutImageStore.delete(named: file)
    }
}
