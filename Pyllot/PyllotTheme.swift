import SwiftUI

/// Same palette as Pylls (PyllsTheme): cream background, blue band, heavy rounded type.
enum PyllotTheme {
    static let cream = Color(red: 0.992, green: 0.961, blue: 0.918)       // #FDF5EA
    static let band = Color(red: 0.180, green: 0.545, blue: 0.878)        // #2E8BE0
    static let deepBlue = Color(red: 0.118, green: 0.400, blue: 0.690)    // #1E66B0
    static let ink = Color(red: 0.05, green: 0.05, blue: 0.07)
    static let pyllTop = Color(red: 0.36, green: 0.69, blue: 0.95)
    static let pyllBottom = Color(red: 0.20, green: 0.55, blue: 0.92)
    static let card = Color.white
    static let red = Color(red: 0.91, green: 0.17, blue: 0.16)
    static let green = Color(red: 0.30, green: 0.66, blue: 0.36)
    static let orange = Color(red: 0.98, green: 0.51, blue: 0.32)
    static let purple = Color(red: 0.55, green: 0.38, blue: 0.80)

    static func heavy(_ size: CGFloat) -> Font { .system(size: size, weight: .black, design: .rounded) }
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func color(for group: PlaypodGroup) -> Color {
        switch group {
        case .little: return Color(red: 0.95, green: 0.68, blue: 0.24)
        case .kids: return band
        case .tweens: return purple
        }
    }
}

/// White text with a thick black outline, like Pylls' headings.
struct PyllotOutlinedText: View {
    let text: String
    let size: CGFloat

    init(_ text: String, size: CGFloat) {
        self.text = text
        self.size = size
    }

    var body: some View {
        let width = max(1.5, size * 0.07)
        let label = Text(text.uppercased()).font(PyllotTheme.heavy(size)).lineLimit(1).minimumScaleFactor(0.6)
        ZStack {
            ForEach(0..<12, id: \.self) { step in
                let angle = Double(step) / 12 * 2 * .pi
                label.foregroundStyle(Color.black)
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

/// The Pyllot app icon art (purple cloud with two eyes), used as the in-app logo.
struct PyllotLogo: View {
    var body: some View {
        Image("PyllotLogo")
            .resizable()
            .interpolation(.high)
            .aspectRatio(1, contentMode: .fit)
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            .accessibilityHidden(true)
    }
}

/// Pyllot's mascot: the flat purple cloud with two eyes, for the top of the screen.
struct PyllotMascot: View {
    var body: some View {
        Image("PyllotMascot")
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .accessibilityHidden(true)
    }
}

/// Pyll, the little blue capsule with two eyes (same art as Pylls' logo).
struct PyllotPyll: View {
    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            Capsule()
                .fill(LinearGradient(colors: [PyllotTheme.pyllTop, PyllotTheme.pyllBottom], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .leading) {
                    HStack(spacing: h * 0.22) {
                        Capsule().fill(Color.black).frame(width: h * 0.16, height: h * 0.34)
                        Capsule().fill(Color.black).frame(width: h * 0.16, height: h * 0.34)
                    }
                    .padding(.leading, h * 0.5)
                    .offset(y: h * 0.06)
                }
        }
        .accessibilityHidden(true)
    }
}

/// A rounded white card used for every section.
struct PyllotCard<Content: View>: View {
    let title: String
    let symbol: String
    let color: Color
    @ViewBuilder var content: Content
    @AppStorage(LiquidGlass.key) private var glass = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text(title.uppercased())
                    .font(PyllotTheme.heavy(16))
                    .foregroundStyle(PyllotTheme.ink)
                Spacer()
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(glass ? Color.clear : PyllotTheme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .playpodGlass(glass, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.07), radius: 6, y: 3)
    }
}

/// A round initial "avatar" in the age group's color.
struct KidAvatar: View {
    let name: String
    let group: PlaypodGroup

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(PyllotTheme.heavy(26))
            .foregroundStyle(.white)
            .frame(width: 58, height: 58)
            .background(
                LinearGradient(colors: [PyllotTheme.color(for: group).opacity(0.85), PyllotTheme.color(for: group)],
                               startPoint: .top, endPoint: .bottom),
                in: Circle())
            .overlay(Circle().stroke(Color.white, lineWidth: 3))
            .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
            .accessibilityHidden(true)
    }
}

/// Used / limit bar.
struct UsageBar: View {
    let used: Int
    let limit: Int

    var body: some View {
        GeometryReader { geo in
            let fraction = limit > 0 ? min(1, Double(used) / Double(limit)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.08))
                Capsule()
                    .fill(fraction >= 1 ? PyllotTheme.red : (fraction > 0.8 ? PyllotTheme.orange : PyllotTheme.band))
                    .frame(width: max(10, geo.size.width * fraction))
            }
        }
        .frame(height: 12)
        .accessibilityLabel("\(used) of \(limit) minutes used")
    }
}

struct PillButtonStyle: ButtonStyle {
    var color: Color = PyllotTheme.band
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        PillBody(label: configuration.label, pressed: configuration.isPressed, color: color, filled: filled)
    }

    private struct PillBody<Label: View>: View {
        let label: Label
        let pressed: Bool
        let color: Color
        let filled: Bool
        @AppStorage(LiquidGlass.key) private var glass = false

        var body: some View {
            label
                .font(PyllotTheme.rounded(15, .bold))
                .foregroundStyle(filled ? Color.white : color)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(filled ? color.opacity(glass ? 0.7 : 1) : color.opacity(0.12), in: Capsule())
                .playpodGlass(glass, in: Capsule(), interactive: true)
                .opacity(pressed ? 0.75 : 1)
        }
    }
}

extension View {
    /// iOS-only modifiers kept in one place so the Mac target compiles.
    @ViewBuilder func pyllotInlineTitle() -> some View {
#if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
#else
        self
#endif
    }

    @ViewBuilder func pyllotPlainInput() -> some View {
#if os(iOS)
        self.textInputAutocapitalization(.never).autocorrectionDisabled()
#else
        self.autocorrectionDisabled()
#endif
    }

    @ViewBuilder func pyllotURLField() -> some View {
#if os(iOS)
        self.textInputAutocapitalization(.never).keyboardType(.URL)
#else
        self
#endif
    }

    @ViewBuilder func pyllotNumberPad() -> some View {
#if os(iOS)
        self.keyboardType(.numberPad)
#else
        self
#endif
    }
}
