import SwiftUI

// MARK: - Optional Liquid Glass look (Pylls + Pyllot)
//
// Off by default. When on, iOS 26 / macOS 26 get Apple's real Liquid Glass
// (.glassEffect, GlassEffectContainer, .glass / .glassProminent button styles), as long as
// the app was built with the iOS 26 / macOS 26 SDK (Swift 6.2 compiler). Older OS versions,
// or a build made with an older SDK, use .ultraThinMaterial instead.
// `-PlaypodLiquidGlass YES` at launch turns it on (CI screenshots).

enum LiquidGlass {
    static let key = "PlaypodLiquidGlass"

    /// True when this build contains the Liquid Glass APIs and the OS supports them.
    static var isRealGlass: Bool {
#if compiler(>=6.2)
        if #available(iOS 26, macOS 26, *) { return true }
#endif
        return false
    }

    static var settingFootnote: String {
        isRealGlass
            ? "Uses Apple’s Liquid Glass on this device."
            : "This device or build doesn’t have Liquid Glass (iOS 26 / macOS 26), so a frosted-material look is used instead."
    }
}

extension View {
    /// Glass (or frosted material) behind this view in `shape` when `enabled`.
    @ViewBuilder
    func playpodGlass<S: Shape>(_ enabled: Bool, in shape: S, interactive: Bool = false) -> some View {
        if enabled {
#if compiler(>=6.2)
            if #available(iOS 26, macOS 26, *) {
                self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            } else {
                self.background(.ultraThinMaterial, in: shape)
            }
#else
            self.background(.ultraThinMaterial, in: shape)
#endif
        } else {
            self
        }
    }

    /// Glass button style when `enabled` (prominent = tinted glass); otherwise unchanged.
    @ViewBuilder
    func playpodGlassButton(_ enabled: Bool, prominent: Bool = false) -> some View {
        if enabled {
#if compiler(>=6.2)
            if #available(iOS 26, macOS 26, *) {
                if prominent { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.glass) }
            } else {
                self.buttonStyle(.bordered)
            }
#else
            self.buttonStyle(.bordered)
#endif
        } else {
            self
        }
    }

    /// Glass toolbar / bar background when `enabled`.
    @ViewBuilder
    func playpodGlassBars(_ enabled: Bool) -> some View {
#if os(iOS)
        if enabled {
            self.toolbarBackground(.ultraThinMaterial, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
        } else {
            self
        }
#else
        self
#endif
    }
}

/// Groups glass shapes so they blend (GlassEffectContainer) when `enabled` on iOS/macOS 26.
struct PlaypodGlassContainer<Content: View>: View {
    var enabled: Bool
    var spacing: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
#if compiler(>=6.2)
        if enabled {
            if #available(iOS 26, macOS 26, *) {
                GlassEffectContainer(spacing: spacing) { content }
            } else {
                content
            }
        } else {
            content
        }
#else
        content
#endif
    }
}
