import SwiftUI
import ImageIO

/// Pyll's moods, each a clip of the bundled `pyll-animations.gif` (20 fps, 624 frames).
enum PyllMood: String, CaseIterable {
    case idle        // looking around and blinking
    case thinking    // three bouncing dots
    case happy       // a wink
    case listening   // big, eager eyes
    case oops        // a tilted "!"
    case notice      // eyes look up at a new-thing dot
    case alert       // a straight "!"
    case sleepy      // shrinks to a small dot
    case morph       // egg to hexagon
    case magic       // rainbow orbits (ChatGPT answering)
    case bubble      // pops into a bubble

    var frames: Range<Int> {
        switch self {
        case .idle: return 0..<60
        case .thinking: return 60..<108
        case .happy: return 108..<144
        case .listening: return 144..<180
        case .oops: return 180..<228
        case .notice: return 228..<264
        case .alert: return 264..<312
        case .sleepy: return 312..<360
        case .morph: return 360..<420
        case .magic: return 420..<528
        case .bubble: return 528..<624
        }
    }
}

/// Decodes frames of the animation on demand and keeps a small cache.
final class PyllAnimationSource: @unchecked Sendable {
    static let shared = PyllAnimationSource()

    private let source: CGImageSource?
    let frameCount: Int
    private let cache = NSCache<NSNumber, CGImage>()

    private init() {
        if let url = Bundle.main.url(forResource: "pyll-animations", withExtension: "gif"),
           let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
            source = src
            frameCount = CGImageSourceGetCount(src)
        } else {
            source = nil
            frameCount = 0
        }
        cache.countLimit = 140
    }

    var isAvailable: Bool { source != nil && frameCount > 0 }

    func image(at index: Int) -> CGImage? {
        guard let source, frameCount > 0 else { return nil }
        let i = max(0, min(index, frameCount - 1))
        if let cached = cache.object(forKey: NSNumber(value: i)) { return cached }
        guard let image = CGImageSourceCreateImageAtIndex(source, i, nil) else { return nil }
        cache.setObject(image, forKey: NSNumber(value: i))
        return image
    }
}

/// Animated Pyll. Plays the clip for `mood` on a loop; `talking` adds a gentle bounce
/// while Pyll's voice is speaking. Falls back to the drawn Pyll if the file is missing.
struct PyllAnimatedView: View {
    var mood: PyllMood
    var talking: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    var body: some View {
        Group {
            if PyllAnimationSource.shared.isAvailable {
                if reduceMotion {
                    frame(at: mood.frames.lowerBound)
                } else {
                    TimelineView(.periodic(from: .now, by: 0.05)) { context in
                        let t = context.date.timeIntervalSince(start)
                        let range = mood.frames
                        let index = range.lowerBound + (Int(t * 20) % range.count)
                        frame(at: index)
                            .scaleEffect(talking ? 1 + 0.05 * abs(sin(t * 9)) : 1)
                    }
                }
            } else {
                PyllCharacter(isThinking: mood == .thinking || mood == .magic)
            }
        }
        .pyllTint()
        .onChange(of: mood) { _ in start = Date() }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func frame(at index: Int) -> some View {
        if let cg = PyllAnimationSource.shared.image(at: index) {
            Image(decorative: cg, scale: 1)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        } else {
            Color.clear
        }
    }
}
