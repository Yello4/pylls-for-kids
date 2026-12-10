import SwiftUI

/// The holiday theme: falling snow, a festive background, a Santa hat on Pyll, and a
/// "Merry Christmas" greeting on Dec 24–25. Grown-ups choose Auto (Dec 1 – Jan 1), On, or Off.
enum HolidayTheme {
    static let modeKey = "pylls.holiday-mode.v1"

    /// `-PyllsForceHoliday YES` (CI screenshots) turns the theme and the Christmas greeting on.
    static var forced: Bool {
#if DEBUG
        UserDefaults.standard.bool(forKey: "PyllsForceHoliday")
#else
        false
#endif
    }

    static func isActive(mode: String, date: Date = Date()) -> Bool {
        if forced { return true }
        switch mode {
        case "on": return true
        case "off": return false
        default:
            let c = Calendar.current.dateComponents([.month, .day], from: date)
            return c.month == 12 || (c.month == 1 && c.day == 1)
        }
    }

    static var isActiveNow: Bool {
        isActive(mode: UserDefaults.standard.string(forKey: modeKey) ?? "auto")
    }

    /// Dec 24–25 while the theme is on.
    static func isChristmas(_ date: Date = Date()) -> Bool {
        guard isActiveNow else { return false }
        if forced { return true }
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return c.month == 12 && (c.day == 24 || c.day == 25)
    }

    static func christmasGreeting(name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Merry Christmas!" : "Merry Christmas, \(trimmed)!"
    }

    static let festiveGradient = LinearGradient(
        colors: [Color(red: 1.0, green: 0.86, blue: 0.86),
                 Color(red: 1.0, green: 0.96, blue: 0.92),
                 Color(red: 0.86, green: 0.95, blue: 0.88)],
        startPoint: .top, endPoint: .bottom)
}

/// The Home background: festive during the holiday theme, the age group's own otherwise.
struct FestiveBackground<Normal: View>: View {
    let normal: Normal
    @AppStorage(HolidayTheme.modeKey) private var mode = "auto"

    var body: some View {
        if HolidayTheme.isActive(mode: mode) {
            HolidayTheme.festiveGradient.ignoresSafeArea()
        } else {
            normal
        }
    }
}

/// Snow over a launcher while the holiday theme is on. Never blocks taps.
struct HolidaySnowOverlay: View {
    @AppStorage(HolidayTheme.modeKey) private var mode = "auto"
    @AppStorage(KidOptionKeys.snow) private var kidSnow = true

    var body: some View {
        if HolidayTheme.isActive(mode: mode) && kidSnow {
            SnowfallView()
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Gentle falling snow drawn with Canvas. With Reduce Motion on, the flakes stay still.
struct SnowfallView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let flakeCount = 36

    var body: some View {
        if reduceMotion {
            Canvas { context, size in Self.draw(in: &context, size: size, time: 0) }
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                Canvas { context, size in
                    Self.draw(in: &context, size: size, time: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
        }
    }

    /// Each flake's position comes from its index and the time, so nothing is stored.
    private static func draw(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        guard size.width > 0, size.height > 0 else { return }
        for i in 0..<flakeCount {
            let seed = Double(i)
            let r1 = fract(sin(seed * 12.9898) * 43758.5453)
            let r2 = fract(sin(seed * 78.233) * 12345.6789)
            let r3 = fract(sin(seed * 39.425) * 24634.6345)
            let radius = 2.0 + r3 * 3.5
            let speed = 18.0 + r2 * 26.0          // points per second: slow and gentle
            let travel = Double(size.height) + 20
            let y = (r1 * travel + time * speed).truncatingRemainder(dividingBy: travel) - 10
            let sway = sin(time * (0.4 + r2 * 0.5) + seed) * (8 + r3 * 10)
            let x = r2 * Double(size.width) + sway
            let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.55 + r1 * 0.35)))
            context.stroke(Path(ellipseIn: rect), with: .color(Color(red: 0.75, green: 0.85, blue: 0.95).opacity(0.5)), lineWidth: 0.6)
        }
    }

    private static func fract(_ value: Double) -> Double { value - floor(value) }
}

/// A small Santa hat, drawn with shapes (no image assets).
struct SantaHat: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: w * 0.08, y: h * 0.82))
                    p.addQuadCurve(to: CGPoint(x: w * 0.86, y: h * 0.16), control: CGPoint(x: w * 0.38, y: h * 0.0))
                    p.addQuadCurve(to: CGPoint(x: w * 0.92, y: h * 0.82), control: CGPoint(x: w * 0.78, y: h * 0.5))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color(red: 0.92, green: 0.16, blue: 0.18), Color(red: 0.72, green: 0.06, blue: 0.10)],
                                     startPoint: .top, endPoint: .bottom))
                Capsule()
                    .fill(Color.white)
                    .frame(width: w * 0.98, height: h * 0.26)
                    .position(x: w * 0.5, y: h * 0.84)
                Circle()
                    .fill(Color.white)
                    .frame(width: w * 0.24, height: w * 0.24)
                    .position(x: w * 0.88, y: h * 0.16)
            }
            .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
        }
        .accessibilityHidden(true)
    }
}
