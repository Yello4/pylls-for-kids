import SwiftUI
import AVKit
import UniformTypeIdentifiers

// MARK: - Model

/// A movie or show a grown-up added. It plays a video file the grown-up picked
/// (copied into Pylls), or opens a link: a streaming app (e.g. disneyplus://),
/// or a website (opens inside Pylls).
struct KidVideo: Identifiable, Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case movie, show
        var id: String { rawValue }
        var title: String { self == .movie ? "Movie" : "Show" }
    }

    var id: UUID = UUID()
    var title: String
    var kind: Kind
    /// App link or website. Empty when the video is a file.
    var link: String = ""
    /// Website opened when the app link doesn't work (app not installed, Mac, Kid Lock).
    var fallback: String = ""
    /// A video file copied into Application Support/PyllsVideos.
    var fileName: String? = nil
    /// Age groups (AgeGroup raw values). nil = every group.
    var ageGroups: [String]? = nil
    var colorIndex: Int = 0

    func isVisible(for group: AgeGroup) -> Bool {
        ageGroups?.contains(group.rawValue) ?? true
    }
}

@MainActor
final class MoviesStore: ObservableObject {
    static let shared = MoviesStore()
    private let key = "pylls.movies.v1"

    @Published private(set) var videos: [KidVideo] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([KidVideo].self, from: data) {
            videos = saved
        } else {
            // A free, official starting point; grown-ups add the rest.
            videos = [
                KidVideo(title: "PBS KIDS Video", kind: .show, link: "pbskidsvideo://",
                         fallback: "https://pbskids.org/video", colorIndex: LauncherPalette.royalBlue),
            ]
            save()
        }
#if DEBUG
        if UserDefaults.standard.bool(forKey: "PyllsScreenshotMovies"), !videos.contains(where: { $0.title == "Sample Movie Night" }) {
            videos += [
                KidVideo(title: "Sample Movie Night", kind: .movie, link: "https://pbskids.org/video", colorIndex: 2),
                KidVideo(title: "Nature Shows", kind: .show, link: "https://www.youtubekids.com", colorIndex: 4),
            ]
        }
#endif
    }

    func videos(for group: AgeGroup, kind: KidVideo.Kind) -> [KidVideo] {
        videos.filter { $0.kind == kind && $0.isVisible(for: group) }
    }

    func add(_ video: KidVideo) {
        videos.append(video)
        save()
    }

    func remove(_ video: KidVideo) {
        if let name = video.fileName { VideoFiles.delete(name) }
        videos.removeAll { $0.id == video.id }
        save()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        videos.move(fromOffsets: source, toOffset: destination)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(videos) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

enum VideoFiles {
    static var directory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("PyllsVideos", isDirectory: true)
    }

    static func url(_ name: String) -> URL? { directory?.appendingPathComponent(name) }

    /// Copies a picked video into Pylls so it still plays after the original moves.
    static func importFile(_ source: URL) -> String? {
        guard let directory else { return nil }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension
        let name = "\(UUID().uuidString).\(ext)"
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source, to: directory.appendingPathComponent(name))
            return name
        } catch {
            return nil
        }
    }

    static func delete(_ name: String) {
        guard let url = url(name) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

// MARK: - Kids: Movies & Shows screen

struct MoviesView: View {
    @ObservedObject var opener: LinkOpener
    let ageGroup: AgeGroup
    @ObservedObject private var store = MoviesStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var playing: KidVideo?

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 18), count: ageGroup == .tweens ? 3 : 2)
    }

    var body: some View {
        let movies = store.videos(for: ageGroup, kind: .movie)
        let shows = store.videos(for: ageGroup, kind: .show)
        ScrollView {
            VStack(spacing: 18) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(PyllsTheme.band)
                            .frame(width: 44, height: 44)
                            .background(Color.white, in: Circle())
                            .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to Home")
                    Spacer()
                }
                OutlinedText("Movies & Shows", size: 40)
                if movies.isEmpty && shows.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "popcorn.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(PyllsTheme.band)
                        Text("NOTHING TO WATCH YET")
                            .font(PyllsTheme.heavy(18))
                            .foregroundStyle(PyllsTheme.ink)
                        Text("A grown-up can add movies and shows with the lock button.")
                            .font(.subheadline)
                            .foregroundStyle(Color(white: 0.35))
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 40)
                }
                if !shows.isEmpty { shelf("SHOWS", shows) }
                if !movies.isEmpty { shelf("MOVIES", movies) }
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .frame(maxWidth: .infinity)
        }
        .background(PyllsTheme.cream.ignoresSafeArea())
#if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $playing) { video in VideoPlayerScreen(video: video) }
#else
        .sheet(item: $playing) { video in VideoPlayerScreen(video: video).frame(minWidth: 720, minHeight: 460) }
#endif
    }

    private func shelf(_ title: String, _ items: [KidVideo]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(PyllsTheme.heavy(20))
                .foregroundStyle(PyllsTheme.ink)
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(items) { video in
                    Button { watch(video) } label: {
                        VStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(LauncherPalette.gradient(at: video.colorIndex))
                                .aspectRatio(16 / 10, contentMode: .fit)
                                .overlay {
                                    Image(systemName: video.fileName != nil ? "play.circle.fill"
                                          : (video.kind == .movie ? "film.fill" : "tv.fill"))
                                        .font(.system(size: 36, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                            Text(video.title)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(PyllsTheme.ink)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(video.kind.title): \(video.title)")
                }
            }
        }
        .frame(maxWidth: 560)
    }

    private func watch(_ video: KidVideo) {
        if video.fileName != nil {
            KidRulesStore.shared.logOpen("Watch: \(video.title)", group: ageGroup)
            playing = video
        } else {
            opener.open(video.link, name: video.title, fallback: video.fallback.isEmpty ? nil : video.fallback)
        }
    }
}

struct VideoPlayerScreen: View {
    let video: KidVideo
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player).ignoresSafeArea()
            } else {
                Text("This video can’t be played.").foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.black.opacity(0.5), in: Circle())
            }
            .buttonStyle(.plain)
            .padding(16)
            .accessibilityLabel("Close")
        }
        .onAppear {
            if let name = video.fileName, let url = VideoFiles.url(name),
               FileManager.default.fileExists(atPath: url.path) {
                let p = AVPlayer(url: url)
                player = p
                p.play()
            }
        }
        .onDisappear { player?.pause() }
    }
}

// MARK: - Grown-ups → Movies & Shows

struct MoviesManagerSection: View {
    @ObservedObject private var store = MoviesStore.shared
    @State private var adding = false

    var body: some View {
        Section {
            if store.videos.isEmpty {
                Text("No movies or shows yet.").foregroundStyle(.secondary)
            }
            ForEach(store.videos) { video in
                HStack {
                    Image(systemName: video.fileName != nil ? "play.rectangle.fill" : (video.kind == .movie ? "film" : "tv"))
                        .foregroundStyle(LauncherPalette.color(at: video.colorIndex))
                    VStack(alignment: .leading) {
                        Text(video.title)
                        Text(subtitle(video)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .onDelete { offsets in offsets.map { store.videos[$0] }.forEach(store.remove) }
            .onMove(perform: store.move)
            Button { adding = true } label: { Label("Add Movie or Show", systemImage: "plus.rectangle.on.rectangle") }
        } header: {
            Text("Movies & Shows")
        } footer: {
            Text("Add a video file you own, a streaming app link (like disneyplus:// or netflix://), or a website. Websites play inside Pylls; app links leave Pylls and follow your Leaving Pylls setting.")
        }
        .sheet(isPresented: $adding) { AddVideoSheet() }
    }

    private func subtitle(_ v: KidVideo) -> String {
        let groups = v.ageGroups.map { $0.compactMap { AgeGroup(rawValue: $0)?.title }.joined(separator: ", ") } ?? "Everyone"
        return "\(v.kind.title) · \(v.fileName != nil ? "Video file" : v.link) · \(groups)"
    }
}

private struct AddVideoSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var kind: KidVideo.Kind = .show
    @State private var source = 0 // 0 = link, 1 = file
    @State private var link = ""
    @State private var fallback = ""
    @State private var pickedFile: URL?
    @State private var importing = false
    @State private var groups: Set<AgeGroup> = Set(AgeGroup.allCases)
    @State private var colorIndex = Int.random(in: 0..<6)
    @State private var error: String?

    /// Common kid-friendly streaming apps; grown-ups can type any link.
    private let presets: [(String, String, String)] = [
        ("PBS KIDS Video", "pbskidsvideo://", "https://pbskids.org/video"),
        ("YouTube Kids", "youtubekids://", "https://www.youtubekids.com"),
        ("Disney+", "disneyplus://", "https://www.disneyplus.com"),
        ("Netflix", "nflx://", "https://www.netflix.com"),
        ("Prime Video", "aiv://", "https://www.primevideo.com"),
        ("Max", "hbomax://", "https://www.max.com"),
        ("Paramount+", "paramountplus://", "https://www.paramountplus.com"),
        ("Apple TV", "videos://", "https://tv.apple.com"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title (e.g. Bluey)", text: $title)
                    Picker("Type", selection: $kind) {
                        ForEach(KidVideo.Kind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section("Where it plays") {
                    Picker("Source", selection: $source) {
                        Text("App or website").tag(0)
                        Text("Video file").tag(1)
                    }
                    .pickerStyle(.segmented)
                    if source == 0 {
                        TextField("Link (app link or https://)", text: $link)
                            .autocorrectionDisabled()
#if os(iOS)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
#endif
                        TextField("Website if the app isn’t there (optional)", text: $fallback)
                            .autocorrectionDisabled()
#if os(iOS)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
#endif
                        Menu("Pick a streaming app") {
                            ForEach(presets, id: \.0) { preset in
                                Button(preset.0) { link = preset.1; fallback = preset.2 }
                            }
                        }
                    } else {
                        Button(pickedFile == nil ? "Choose a video…" : pickedFile!.lastPathComponent) { importing = true }
                    }
                }
                Section("Who sees it") {
                    ForEach(AgeGroup.allCases) { group in
                        Toggle(group.title, isOn: Binding(
                            get: { groups.contains(group) },
                            set: { if $0 { groups.insert(group) } else { groups.remove(group) } }
                        ))
                    }
                }
            }
            .navigationTitle("Add Movie or Show")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add", action: add).disabled(!canAdd) }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.movie, .video, .mpeg4Movie, .quickTimeMovie]) { result in
                if case .success(let url) = result {
                    pickedFile = url
                    if title.isEmpty { title = url.deletingPathExtension().lastPathComponent }
                }
            }
            .alert("Couldn’t add this", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
        }
    }

    private var canAdd: Bool {
        let hasTitle = !title.trimmingCharacters(in: .whitespaces).isEmpty
        let hasSource = source == 0 ? URL(string: link.trimmingCharacters(in: .whitespaces))?.scheme != nil : pickedFile != nil
        return hasTitle && hasSource && !groups.isEmpty
    }

    private func add() {
        var video = KidVideo(title: title.trimmingCharacters(in: .whitespaces), kind: kind, colorIndex: colorIndex)
        video.ageGroups = groups.count == AgeGroup.allCases.count ? nil : AgeGroup.allCases.filter(groups.contains).map(\.rawValue)
        if source == 0 {
            video.link = link.trimmingCharacters(in: .whitespaces)
            video.fallback = fallback.trimmingCharacters(in: .whitespaces)
        } else if let pickedFile {
            guard let name = VideoFiles.importFile(pickedFile) else {
                error = "Pylls couldn’t copy that video. Try another file."
                return
            }
            video.fileName = name
        }
        MoviesStore.shared.add(video)
        dismiss()
    }
}
