import SwiftUI
import AppKit

/// Uses SwiftUI's `State` property wrapper directly so Command Line Tools builds work without
/// the Xcode-only `SwiftUIMacros` plugin.
private typealias HoverState = SwiftUI.State<Bool>

/// Circular header toolbar button: a full 28-point Liquid Glass circle on macOS 26+
/// and a bordered circular surface on macOS 14–25.
struct HeaderIconButton: View {
    static let side: CGFloat = 28

    let title: String
    let symbol: String
    var shortcut = ""
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @HoverState private var isHovered = false

    private var tooltipText: String {
        shortcut.isEmpty ? title : "\(title) (⌘\(shortcut.uppercased()))"
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isHovered ? Color.primary : Color.primary.opacity(0.84))
                .frame(width: Self.side, height: Self.side)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .routeLensGlassCircleSurface()
        .onHover { isHovered = $0 }
        .opacity(isEnabled ? 1 : 0.45)
        .frame(width: Self.side, height: Self.side)
        .help(tooltipText)
        .accessibilityLabel(title)
        .accessibilityHint(tooltipText)
        .accessibilityIdentifier("HeaderIconButton")
    }
}
