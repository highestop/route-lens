import AppKit

/// Load menu-bar template glyphs and full-color app icon explicitly.
enum AppBrand {
    static func symbolImage(size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size))
        for resource in ["RouteLensStatusTemplate", "RouteLensStatusTemplate@2x"] {
            guard let url = Bundle.main.url(forResource: resource, withExtension: "png"),
                  let data = try? Data(contentsOf: url),
                  let representation = NSBitmapImageRep(data: data) else { continue }
            representation.size = image.size
            image.addRepresentation(representation)
        }
        image.isTemplate = true
        image.accessibilityDescription = "RouteLens"
        return image
    }

    static func headerIconImage(size: CGFloat) -> NSImage? {
        guard let url = Bundle.main.url(forResource: "RouteLens", withExtension: "icns"),
              let icon = NSImage(contentsOf: url) else {
            return nil
        }
        icon.size = NSSize(width: size, height: size)
        icon.isTemplate = false
        icon.accessibilityDescription = "RouteLens"
        return icon
    }
}
