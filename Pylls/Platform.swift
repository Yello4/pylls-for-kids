import SwiftUI
#if os(iOS)
import UIKit
typealias PlatformImage = UIImage
#elseif os(macOS)
import AppKit
typealias PlatformImage = NSImage
#endif

extension Image {
    init(platformImage: PlatformImage) {
#if os(iOS)
        self.init(uiImage: platformImage)
#else
        self.init(nsImage: platformImage)
#endif
    }
}

extension Color {
    /// A soft grouped-background color that exists on both iOS and macOS.
    static var pyllsSecondaryBackground: Color {
#if os(iOS)
        Color(uiColor: .secondarySystemBackground)
#else
        Color(nsColor: .controlBackgroundColor)
#endif
    }
}

enum PlatformImageTools {
    /// Downscales an image to at most `maxDimension` points and re-encodes it as JPEG.
    static func optimizedJPEGData(from data: Data, maxDimension: CGFloat = 512) -> Data? {
#if os(iOS)
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let ratio = min(1, maxDimension / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.jpegData(withCompressionQuality: 0.82) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
#else
        guard let image = NSImage(data: data),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              cgImage.width > 0, cgImage.height > 0 else { return nil }
        let ratio = min(1, maxDimension / CGFloat(max(cgImage.width, cgImage.height)))
        let width = max(1, Int(CGFloat(cgImage.width) * ratio))
        let height = max(1, Int(CGFloat(cgImage.height) * ratio))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: scaled)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82])
#endif
    }
}

enum URLLauncher {
    static func isWebsite(_ url: URL) -> Bool {
        url.scheme == "http" || url.scheme == "https"
    }

    /// Opens an app link (URL scheme). On iOS this hands off to the target app;
    /// on macOS it uses the default handler for the scheme.
    @MainActor
    static func openAppLink(_ url: URL, completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        // App Store pages: hand straight to the App Store app (itms-apps:// on iOS,
        // macappstore:// on Mac) instead of relying on the https link being routed
        // there. Falls back to the https page if that fails.
        if let storeURL = appStoreAppURL(for: url) {
#if os(iOS)
            UIApplication.shared.open(storeURL, options: [:]) { ok in
                if ok { completion(true); return }
                UIApplication.shared.open(url, options: [:], completionHandler: completion)
            }
#else
            completion(NSWorkspace.shared.open(storeURL) || NSWorkspace.shared.open(url))
#endif
            return
        }
#if os(iOS)
        UIApplication.shared.open(url, options: [:], completionHandler: completion)
#else
        completion(NSWorkspace.shared.open(url))
#endif
    }

    /// apps.apple.com / itunes.apple.com page -> the App Store app's own link.
    static func appStoreAppURL(for url: URL) -> URL? {
        guard isWebsite(url),
              let host = url.host?.lowercased(),
              host == "apps.apple.com" || host == "itunes.apple.com",
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
#if os(iOS)
        parts.scheme = "itms-apps"
#else
        parts.scheme = "macappstore"
#endif
        return parts.url
    }
}
