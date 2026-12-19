import SwiftUI
import AppKit
import IPInfoCore

struct NetworkPanel: View {
    static let width: CGFloat = HIGSurfaceTokens.panelWidth
    /// Room kept for the header, tab bar and screen margins when capping the scroll viewport.
    static let reservedHeight: CGFloat = 180

    /// Content fits in full; only content taller than the visible screen scrolls.
    static var maximumScrollHeight: CGFloat {
        let visible = NSScreen.main?.visibleFrame.height ?? 800
        return max(240, visible - reservedHeight)
    }

    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                header
                tabBar
                ScrollView {
                    Group {
                        switch model.activeTab {
                        case .localEnv:
                            LocalEnvView(model: model)
                        case .domainTrace:
                            DomainTraceView(model: model)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, HIGSurfaceTokens.outerPadding)
                    .padding(.top, 8)
                    .padding(.bottom, HIGSurfaceTokens.outerPadding)
                }
                .routeLensScrollEdgeEffect()
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: Self.maximumScrollHeight)
            }

            if let toast = model.copiedFeedback {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(RouteLensPalette.direct)
                    Text(toast)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .routeLensToastSurface()
                .padding(.bottom, 12)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                .accessibilityLabel(toast)
            }
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    /// Minimal single-line Apple Control Center header: title + compact status + native Liquid Glass actions.
    private var header: some View {
        HStack(spacing: 8) {
            Text("RouteLens")
                .font(.headline)
                .foregroundStyle(.primary)

            if let summary = model.exitSummary {
                StatusBadge(
                    text: summary.modeLabel,
                    color: summary.isSplit ? RouteLensPalette.warning : RouteLensPalette.direct,
                    dot: true
                )
            }

            Spacer(minLength: 8)

            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(L10n.t("Refreshing"))
            }

            HIGGlassToolbarGroup(spacing: 6) {
                HeaderIconButton(
                    title: L10n.t("Refresh local network and domain trace"),
                    symbol: "arrow.clockwise",
                    shortcut: "r",
                    action: model.refreshAll
                )
                .disabled(isBusy)

                HeaderIconButton(
                    title: L10n.t("Quit RouteLens"),
                    symbol: "power",
                    shortcut: "q"
                ) {
                    model.cancel()
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(.horizontal, HIGSurfaceTokens.outerPadding)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    /// Native macOS 27 segmented control with Liquid Glass thumb, keyboard arrows, and AXRadioGroup semantics.
    private var tabBar: some View {
        Picker(L10n.t("View"), selection: $model.activeTab) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Label(tab.title, systemImage: tab.symbol)
                    .tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.regular)
        .padding(.horizontal, HIGSurfaceTokens.outerPadding)
        .padding(.bottom, 8)
    }

    private var isBusy: Bool {
        model.refreshing || model.tracing
    }
}
