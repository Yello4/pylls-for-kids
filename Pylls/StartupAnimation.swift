import SwiftUI

/// Short startup animation (about 1.6 s): Pyll pops in on the blue band, the
/// "Pylls" wordmark slides up, then the splash fades away to reveal Home.
/// Skipped under Reduce Motion (a quick fade instead) and for CI screenshot runs.
struct StartupAnimationView: View {
    var onFinished: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pyllIn = false
    @State private var wordIn = false
    @State private var fading = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [PyllsTheme.pyllTop, PyllsTheme.band],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                PyllAnimatedView(mood: .happy)
                    .frame(width: 150, height: 150)
                    .scaleEffect(pyllIn ? 1 : 0.2)
                    .rotationEffect(.degrees(pyllIn ? 0 : -25))
                    .opacity(pyllIn ? 1 : 0)
                Text("Pylls")
                    .font(.system(size: 52, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                    .offset(y: wordIn ? 0 : 30)
                    .opacity(wordIn ? 1 : 0)
            }
            .scaleEffect(fading ? 1.15 : 1)
        }
        .opacity(fading ? 0 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pylls")
        .onAppear(perform: play)
    }

    private func play() {
        if reduceMotion {
            pyllIn = true; wordIn = true
            after(0.6) { withAnimation(.easeOut(duration: 0.25)) { fading = true } }
            after(0.9, onFinished)
            return
        }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.55)) { pyllIn = true }
        after(0.35) { withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { wordIn = true } }
        if StartupAnimation.holdForScreenshot { return }
        after(1.25) { withAnimation(.easeIn(duration: 0.35)) { fading = true } }
        after(1.65, onFinished)
    }

    private func after(_ seconds: Double, _ work: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

enum StartupAnimation {
    /// CI screenshot runs pass `-Pylls...` launch arguments; they skip the splash so
    /// screenshots land on the screen they asked for.
    static var shouldPlay: Bool {
#if DEBUG
        if holdForScreenshot { return true }
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-Pylls") }) {
            return false
        }
#endif
        return true
    }

    /// `-PyllsScreenshotStartup YES` plays the splash and holds it (CI screenshot 11-startup).
    static var holdForScreenshot: Bool {
#if DEBUG
        UserDefaults.standard.bool(forKey: "PyllsScreenshotStartup")
#else
        false
#endif
    }
}
