import AppKit
import SwiftUI

/// A service's icon and row colours, taken from its app as installed on this Mac.
@MainActor
struct AppLook {
    let icon: NSImage?
    let background: Color
    /// The service's colour for its menu bar ring. A black-and-white icon gives black or white,
    /// whichever suits the menu bar.
    let ring: NSColor
    /// Whether dark text reads better than light text on the background.
    let isLight: Bool

    /// Whether the icon's background is black, white or grey rather than a colour.
    var isNeutral: Bool { ring == .labelColor }
    var text: Color { isLight ? .black : .white }

    private static var cache: [Provider: AppLook] = [:]

    static func of(_ provider: Provider) -> AppLook {
        if let look = cache[provider] { return look }
        let bitmap = provider.appURL.flatMap { flatten(NSWorkspace.shared.icon(forFile: $0.path)) }
        let icon = bitmap.map { bitmap in
            let image = NSImage(size: bitmap.size)
            image.addRepresentation(bitmap)
            return image
        }
        let color = bitmap.flatMap(backgroundColor) ?? provider.fallbackColor
        let look = AppLook(icon: icon, background: Color(nsColor: color),
                           ring: color.saturationComponent > 0.2 ? color : .labelColor, isLight: luminance(color) > 0.18)
        cache[provider] = look
        return look
    }

    /// Redraws the icon in ordinary colour. System icons can contain HDR highlights, which would
    /// dim everything around them.
    private static func flatten(_ icon: NSImage) -> NSBitmapImageRep? {
        let size = 256
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        icon.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage().map(NSBitmapImageRep.init(cgImage:))
    }

    /// The icon's plain background: the average of two thin strips just inside its left and right
    /// edges, where the logo doesn't reach.
    private static func backgroundColor(_ bitmap: NSBitmapImageRep) -> NSColor? {
        var red = 0.0, green = 0.0, blue = 0.0, count = 0.0
        for y in stride(from: 80, through: 176, by: 4) {
            for x in [34, 37, 40, 216, 219, 222] {
                guard let pixel = bitmap.colorAt(x: x, y: y), pixel.alphaComponent > 0.95 else { continue }
                red += pixel.redComponent; green += pixel.greenComponent; blue += pixel.blueComponent
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return NSColor(srgbRed: red / count, green: green / count, blue: blue / count, alpha: 1)
    }

    private static func luminance(_ color: NSColor) -> Double {
        guard let c = color.usingColorSpace(.sRGB) else { return 1 }
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
    }
}

extension Provider {
    /// The service's own app, if it's on this Mac.
    @MainActor var appURL: URL? {
        bundleIDs.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
    }

    /// Opens the service's app, or brings it to the front if it's already running.
    @MainActor func openApp() {
        guard let appURL else { return }
        NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
    }
}

private extension Provider {
    var bundleIDs: [String] {
        self == .claude ? ["com.anthropic.claudefordesktop"] : ["com.openai.codex", "com.openai.chat"]
    }
    var fallbackColor: NSColor {
        self == .claude ? NSColor(srgbRed: 0.89, green: 0.42, blue: 0.28, alpha: 1) : NSColor(srgbRed: 0.96, green: 0.96, blue: 0.96, alpha: 1)
    }
}
