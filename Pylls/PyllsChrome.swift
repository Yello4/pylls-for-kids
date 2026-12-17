import SwiftUI

/// Colors and type from the Pylls mockups (docs/mockups).
enum PyllsTheme {
    static let cream = Color(red: 0.992, green: 0.961, blue: 0.918)       // #FDF5EA
    static let band = Color(red: 0.180, green: 0.545, blue: 0.878)        // #2E8BE0
    static let lockBlue = Color(red: 0.118, green: 0.400, blue: 0.690)    // #1E66B0
    static let ink = Color(red: 0.05, green: 0.05, blue: 0.07)
    static let pyllTop = Color(red: 0.36, green: 0.69, blue: 0.95)
    static let pyllBottom = Color(red: 0.20, green: 0.55, blue: 0.92)
    /// Little Kids: a bright, soft yellow that fades into cream.
    static let sunny = Color(red: 1.0, green: 0.90, blue: 0.55)

    /// Heavy rounded uppercase type used for greetings, labels, and headings.
    static func heavy(_ size: CGFloat) -> Font {
        .system(size: size, weight: .black, design: .rounded)
    }
}

enum PyllsSettingsKeys {
    static let childName = "pylls.child-name"
    static let defaultChildName = "Jon"
}

/// White text with a thick black outline, like the "SEARCH" / "APPS" / "BOOKS" headings.
struct OutlinedText: View {
    let text: String
    let size: CGFloat

    init(_ text: String, size: CGFloat) {
        self.text = text
        self.size = size
    }

    var body: some View {
        let width = max(1.5, size * 0.07)
        let label = Text(text.uppercased()).font(PyllsTheme.heavy(size)).lineLimit(1).minimumScaleFactor(0.6)
        ZStack {
            ForEach(0..<12, id: \.self) { step in
                let angle = Double(step) / 12 * 2 * .pi
                label
                    .foregroundStyle(Color.black)
                    .offset(x: CGFloat(cos(angle)) * width, y: CGFloat(sin(angle)) * width)
            }
            label.foregroundStyle(Color.white)
        }
        .padding(width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The small blue capsule bot with two black eyes (the app-icon art).
struct PyllLogo: View {
    @AppStorage(HolidayTheme.modeKey) private var holidayMode = "auto"

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let w = geo.size.width
            Capsule()
                .fill(LinearGradient(colors: [PyllsTheme.pyllTop, PyllsTheme.pyllBottom],
                                     startPoint: .top, endPoint: .bottom))
                .pyllTint()
                .overlay(alignment: .leading) {
                    HStack(spacing: h * 0.22) {
                        Capsule().fill(Color.black).frame(width: h * 0.16, height: h * 0.34)
                        Capsule().fill(Color.black).frame(width: h * 0.16, height: h * 0.34)
                    }
                    .padding(.leading, h * 0.5)
                    .offset(y: h * 0.06)
                }
                .overlay(alignment: .topLeading) {
                    // Holiday theme: a small Santa hat on Pyll.
                    if HolidayTheme.isActive(mode: holidayMode) {
                        SantaHat()
                            .frame(width: h * 0.95, height: h * 0.75)
                            .offset(x: min(w - h * 0.95, h * 0.32), y: -h * 0.5)
                    }
                }
        }
        .accessibilityHidden(true)
    }
}

/// Round light-blue assistant button (magnifier ring with a little Pyll).
struct AssistantButtonArt: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.74, blue: 0.98),
                                              Color(red: 0.13, green: 0.71, blue: 0.88)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
            GeometryReader { geo in
                let s = geo.size.width
                Circle()
                    .stroke(Color.white.opacity(0.9), lineWidth: s * 0.07)
                    .frame(width: s * 0.5, height: s * 0.5)
                    .position(x: s * 0.44, y: s * 0.42)
                PyllLogo()
                    .frame(width: s * 0.42, height: s * 0.24)
                    .position(x: s * 0.62, y: s * 0.66)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Full-width blue band with the "ASK ME ANYTHING" pill and the Pyll assistant button.
struct AskPyllBar: View {
    let onTap: () -> Void
    @AppStorage(LiquidGlass.key) private var glass = false

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .leading) {
                Text("ASK ME ANYTHING")
                    .font(PyllsTheme.heavy(17))
                    .foregroundStyle(Color(white: 0.42))
                    .padding(.leading, 86)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .background(glass ? Color.white.opacity(0.35) : Color.white, in: Capsule())
                    .playpodGlass(glass, in: Capsule(), interactive: true)
                    .shadow(color: .black.opacity(0.18), radius: 6, x: 3, y: 4)

                AssistantButtonArt()
                    .frame(width: 84, height: 84)
                    .offset(x: -8, y: -14)
            }
            .padding(.leading, 24)
            .padding(.trailing, 28)
            .padding(.top, 20)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity)
            .background((glass ? PyllsTheme.band.opacity(0.45) : PyllsTheme.band).ignoresSafeArea(edges: .bottom))
            .playpodGlass(glass, in: Rectangle())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ask Pyll anything")
    }
}

/// Ask Pyll presented as a sheet, with a close button.
struct AskPyllSheet: View {
    /// Little Kids: big tap-to-hear questions instead of typing.
    var simple: Bool = false
    var group: AgeGroup = .kids
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        AIView(simple: simple, group: group)
            .overlay(alignment: .topTrailing) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 28))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Color.secondary)
                }
                .buttonStyle(.plain)
                .padding(14)
                .accessibilityLabel("Close")
            }
#if os(macOS)
            .frame(minWidth: 480, minHeight: 520)
#endif
    }
}

/// Circular shortcut icon that fills the frame it is given.
struct ShortcutIconView: View {
    let shortcut: KidAppShortcut
    /// Kid-facing screens (Home, Games, Search) pass true; Grown-ups and settings lists don't.
    var santaHat: Bool = false
    @AppStorage(HolidayTheme.modeKey) private var holidayMode = "auto"
    private var holidayOn: Bool { santaHat && HolidayTheme.isActive(mode: holidayMode) }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            ZStack {
                if let filename = shortcut.tileImageFilename,
                   let image = ShortcutImageStore.image(named: filename) {
                    Circle().fill(LauncherPalette.gradient(at: shortcut.colorIndex))
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(Circle())
                } else if let path = shortcut.macAppPath, let icon = MacAppIconCache.icon(forPath: path) {
                    // A Mac app's real icon on a white circle.
                    Circle().fill(Color.white)
                    Image(platformImage: icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: size * 0.78, height: size * 0.78)
                } else if let art = BundledArt.image(named: shortcut.assetName) {
                    // Bundled art is the whole circular tile, background included.
                    Image(platformImage: art)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(Circle())
                } else {
                    Circle().fill(LauncherPalette.gradient(at: shortcut.colorIndex))
                    Image(systemName: shortcut.symbol)
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundStyle(Color.white)
                }
            }
            .frame(width: size, height: size)
            .overlay(alignment: .topTrailing) {
                // Holiday theme: every tile wears a Santa hat, tipped over its top-right edge.
                if holidayOn {
                    SantaHat()
                        .frame(width: size * 0.52, height: size * 0.40)
                        .rotationEffect(.degrees(18))
                        .offset(x: size * 0.10, y: -size * 0.16)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .shadow(color: shadowColor, radius: 8, x: 0, y: 4)
        .accessibilityHidden(true)
    }

    private var shadowColor: Color {
        if shortcut.tileImageFilename == nil, shortcut.macAppPath != nil || BundledArt.image(named: shortcut.assetName) != nil {
            return Color.black.opacity(0.15)
        }
        return LauncherPalette.color(at: shortcut.colorIndex).opacity(0.25)
    }
}

/// Book cover: the parent's photo, or a colored cover with the title.
struct BookCoverView: View {
    let book: KidBook

    var body: some View {
        if book.coverImageFilename == nil, let art = BundledArt.image(named: book.assetName) {
            // Bundled covers already include the page edge.
            Image(platformImage: art)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .shadow(color: .black.opacity(0.12), radius: 3, x: 2, y: 2)
                .accessibilityHidden(true)
        } else {
            drawnCover
        }
    }

    private var drawnCover: some View {
        ZStack {
            // Page edge behind the cover.
            RoundedRectangle(cornerRadius: 3)
                .fill(Color.white)
                .offset(x: 5, y: 2)
                .shadow(color: .black.opacity(0.15), radius: 3, x: 2, y: 2)

            Group {
                if let filename = book.coverImageFilename,
                   let image = ShortcutImageStore.image(named: filename) {
                    Image(platformImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        LauncherPalette.gradient(at: book.colorIndex)
                        VStack(spacing: 8) {
                            Image(systemName: "book.closed.fill")
                                .font(.system(size: 26, weight: .bold))
                            Text(book.title.uppercased())
                                .font(PyllsTheme.heavy(13))
                                .multilineTextAlignment(.center)
                                .lineLimit(4)
                                .minimumScaleFactor(0.7)
                        }
                        .foregroundStyle(Color.white)
                        .padding(8)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 3))
        }
        .aspectRatio(2.0 / 3.0, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Real icons for Mac apps a grown-up added (nil on iPhone/iPad).
enum MacAppIconCache {
    static func icon(forPath path: String) -> PlatformImage? {
#if os(macOS)
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return NSWorkspace.shared.icon(forFile: path)
#else
        return nil
#endif
    }
}
