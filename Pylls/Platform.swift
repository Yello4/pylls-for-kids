import SwiftUI
#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
#elseif canImport(AppKit)
import AppKit
typealias PlatformImage = NSImage
#endif

extension Image {
    init(platformImage: PlatformImage) {
#if canImport(UIKit)
        self.init(uiImage: platformImage)
#else
        self.init(nsImage: platformImage)
#endif
    }
}

extension Color {
    /// A soft grouped-background color that exists on both iOS and macOS.
    static var pyllsSecondaryBackground: Color {
#if canImport(UIKit)
        Color(uiColor: .secondarySystemBackground)
#else
        Color(nsColor: .controlBackgroundColor)
#endif
    }
}

enum PlatformImageTools {
    /// Downscales an image to at most `maxDimension` points and re-encodes it as JPEG.
    static func optimizedJPEGData(from data: Data, maxDimension: CGFloat = 512) -> Data? {
#if canImport(UIKit)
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
    static func openAppLink(_ url: URL, completion: @escaping (Bool) -> Void) {
#if canImport(UIKit)
        UIApplication.shared.open(url, options: [:], completionHandler: completion)
#else
        completion(NSWorkspace.shared.open(url))
#endif
    }
}
