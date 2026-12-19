import SwiftUI
import AppKit
import IPInfoCore

/// Single-meaning semantic color dictionary following Apple HIG Color guidelines.
/// - direct: healthy / direct egress / clipboard confirmation
/// - proxy: proxy / TUN takeover / global proxy egress
/// - warning: alerts, DNS hijack notes, split-routing notices, stale data
/// - publicNet: primary interactive accents, public targets, links
/// - error: terminal errors
enum RouteLensPalette {
    static let direct = Color.green
    static let proxy = Color.indigo
    static let warning = Color.orange
    static let publicNet = Color.accentColor
    static let error = Color.red
}

/// Semantic macOS 27 content-layer tokens (strictly no Liquid Glass on content cards,
/// zero hardcoded RGB colors, automatic Light/Dark/Desktop Tinting/Increase Contrast/Reduce Transparency support).
enum HIGSurfaceTokens {
    static let panelWidth: CGFloat = 560
    static let outerPadding: CGFloat = 14
    static let cardRadius: CGFloat = 12
    static let innerRadius: CGFloat = 8

    static func cardFill(colorScheme: ColorScheme, reduceTransparency: Bool) -> Color {
        if reduceTransparency {
            return Color(nsColor: .controlBackgroundColor)
        }
        return colorScheme == .light
            ? Color(nsColor: .controlBackgroundColor).opacity(0.68)
            : Color(nsColor: .quaternarySystemFill)
    }

    static func cardBorder(contrast: ColorSchemeContrast) -> Color {
        Color(nsColor: .separatorColor).opacity(contrast == .increased ? 0.85 : 0.45)
    }

    static func borderWidth(contrast: ColorSchemeContrast) -> CGFloat {
        contrast == .increased ? 1.0 : 0.5
    }

    static var subtleFill: Color {
        Color(nsColor: .quaternarySystemFill)
    }
}

/// Content-layer grouped surface aligned with macOS System Settings cards.
/// Never applies Liquid Glass inside the content layer per Apple HIG Materials.
struct HIGCard<Content: View>: View {
    let padding: CGFloat
    let fillHeight: Bool
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(padding: CGFloat = 12, fillHeight: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.fillHeight = fillHeight
        self.content = content
    }

    var body: some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: HIGSurfaceTokens.cardRadius, style: .continuous)
                    .fill(HIGSurfaceTokens.cardFill(colorScheme: colorScheme, reduceTransparency: reduceTransparency))
            )
            .overlay(
                RoundedRectangle(cornerRadius: HIGSurfaceTokens.cardRadius, style: .continuous)
                    .strokeBorder(
                        HIGSurfaceTokens.cardBorder(contrast: contrast),
                        lineWidth: HIGSurfaceTokens.borderWidth(contrast: contrast)
                    )
            )
    }
}

/// Uncluttered macOS System Settings section header (no repetitive prefix icons).
struct HIGSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 2)
    }
}

/// High-contrast semantic status badge using colored dot + primary/secondary label
/// so text always meets WCAG AA / Increase Contrast legibility in both Light and Dark modes.
struct StatusBadge: View {
    let text: String
    let color: Color
    var dot: Bool = true
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 5) {
            if dot {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(HIGSurfaceTokens.subtleFill)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(
                    contrast == .increased ? color.opacity(0.75) : Color(nsColor: .separatorColor).opacity(0.35),
                    lineWidth: contrast == .increased ? 1 : 0.5
                )
        )
    }
}

/// Semantic notice banner for warnings and diagnostic notes (orange semantic only).
struct HIGNoticeBanner: View {
    let symbol: String
    let text: String
    let color: Color
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(color)
                .padding(.top, 1)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: HIGSurfaceTokens.innerRadius, style: .continuous)
                .fill(color.opacity(contrast == .increased ? 0.18 : 0.11))
        )
        .overlay(
            RoundedRectangle(cornerRadius: HIGSurfaceTokens.innerRadius, style: .continuous)
                .strokeBorder(color.opacity(contrast == .increased ? 0.65 : 0.25), lineWidth: contrast == .increased ? 1 : 0.5)
        )
    }
}

/// Genuine AppKit NSSearchField wrapper providing native macOS 27 visuals, focus ring,
/// native clear button, Esc handling, Cmd+F focusing, and Edit menu copy/paste support.
struct RouteLensSearchField: NSViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let focusToken: Int
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onSubmit: onSubmit)
    }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField(frame: .zero)
        field.placeholderString = placeholder
        field.controlSize = .regular
        field.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        field.bezelStyle = .roundedBezel
        field.focusRingType = .default
        field.sendsWholeSearchString = true
        field.sendsSearchStringImmediately = false
        field.isAutomaticTextCompletionEnabled = false
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.didSubmit(_:))
        field.setAccessibilityLabel("域名或 URL 搜索框")
        field.setAccessibilityHelp("输入一个或多个域名或 URL，按回车开始拆解")
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.text = $text
        context.coordinator.onSubmit = onSubmit
        if field.placeholderString != placeholder {
            field.placeholderString = placeholder
        }
        if field.stringValue != text {
            field.stringValue = text
        }
        if context.coordinator.lastFocusToken != focusToken {
            context.coordinator.lastFocusToken = focusToken
            if focusToken > 0 {
                DispatchQueue.main.async {
                    field.window?.makeFirstResponder(field)
                    field.currentEditor()?.selectAll(nil)
                }
            }
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var text: Binding<String>
        var onSubmit: () -> Void
        var lastFocusToken: Int = 0

        init(text: Binding<String>, onSubmit: @escaping () -> Void) {
            self.text = text
            self.onSubmit = onSubmit
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSSearchField else { return }
            let newValue = field.stringValue
            if text.wrappedValue != newValue {
                text.wrappedValue = newValue
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                if let field = control as? NSSearchField {
                    text.wrappedValue = field.stringValue
                }
                onSubmit()
                return true
            }
            return false
        }

        @objc func didSubmit(_ sender: NSSearchField) {
            let value = sender.stringValue
            if text.wrappedValue != value {
                text.wrappedValue = value
            }
            if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                onSubmit()
            }
        }
    }
}

/// Native macOS 27 Liquid Glass container wrapper for grouped navigation controls.
struct HIGGlassToolbarGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 6, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) {
                HStack(spacing: spacing) {
                    content()
                }
            }
        } else {
            HStack(spacing: spacing) {
                content()
            }
        }
    }
}

// MARK: - Native macOS 27 Control Style Extensions

extension View {
    /// Interactive Liquid Glass circle for floating header controls only.
    @ViewBuilder
    func routeLensGlassCircleSurface() -> some View {
        if #available(macOS 26, *) {
            self.glassEffect(.regular.interactive(), in: .circle)
        } else {
            self
                .background(Circle().fill(Color(nsColor: .quaternarySystemFill)))
                .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5))
        }
    }

    /// Primary circular action inside the content layer. Standard bordered-prominent style:
    /// Liquid Glass stays reserved for the floating header controls.
    func routeLensProminentActionButton() -> some View {
        self
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.circle)
    }

    /// Secondary circular action inside the content layer, such as stopping a trace.
    func routeLensCircleActionButton() -> some View {
        self
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
    }

    /// Inline icon action inside content cards (copy, export): a 22-point subtle circle with a
    /// 10-point glyph, so the icon keeps breathing room like the header controls. No Liquid Glass.
    func routeLensInlineActionButton() -> some View {
        self
            .buttonStyle(.plain)
            .modifier(InlineIconSurface())
    }

    /// Menu trigger styled like `routeLensInlineActionButton`.
    func routeLensInlineMenuButton() -> some View {
        self
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .modifier(InlineIconSurface())
    }

    @ViewBuilder
    func routeLensChipButton(selected: Bool = false) -> some View {
        if selected {
            self
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .buttonBorderShape(.capsule)
        } else {
            self
                .buttonStyle(.bordered)
                .controlSize(.small)
                .buttonBorderShape(.capsule)
        }
    }

    @ViewBuilder
    func routeLensScrollEdgeEffect() -> some View {
        if #available(macOS 26, *) {
            self.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
    }

    /// Transient copy confirmation: an opaque system surface with a hairline border and a soft
    /// shadow. A status message is not a navigation control, so it never uses Liquid Glass.
    func routeLensToastSurface() -> some View {
        self
            .background(Capsule(style: .continuous).fill(Color(nsColor: .windowBackgroundColor)))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }
}

/// Selects SwiftUI's `State` directly so Command Line Tools builds work without `SwiftUIMacros`.
private typealias HoverFlag = SwiftUI.State<Bool>

/// Subtle circular surface for inline icon actions in the content layer.
private struct InlineIconSurface: ViewModifier {
    static let side: CGFloat = 22
    @HoverFlag private var isHovered = false

    func body(content: Content) -> some View {
        content
            .foregroundStyle(isHovered ? Color.primary : Color.secondary)
            .frame(width: Self.side, height: Self.side)
            .background(
                Circle().fill(Color(nsColor: isHovered ? .tertiarySystemFill : .quaternarySystemFill))
            )
            .contentShape(Circle())
            .onHover { isHovered = $0 }
    }
}

enum ClipboardHelper {
    @MainActor
    static func copy(_ text: String, label: String, model: AppModel) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        model.setCopiedFeedback(label)
    }
}
