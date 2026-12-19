import SwiftUI
import AppKit
import IPInfoCore

struct DomainTraceView: View {
    private static let sampleDomains = ["example.com", "github.com", "cloudflare.com"]

    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            searchBarSection

            if let error = model.traceError {
                HIGNoticeBanner(
                    symbol: "exclamationmark.triangle.fill",
                    text: error,
                    color: RouteLensPalette.warning
                )
            }

            if model.tracing {
                HIGCard {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(L10n.t("Tracing full domain path…"))
                                .font(.callout.weight(.medium))
                            Text(L10n.t("Public DoH · Local DNS · TUN / Hops · Egress · CDN · TLS Cert"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if let report = model.traceReport, !report.domains.isEmpty {
                if report.domains.count > 1 {
                    domainSelectorBar(report)
                }

                if let note = report.crossSpaceNote, !note.isEmpty {
                    HIGNoticeBanner(
                        symbol: "network.badge.shield.half.filled",
                        text: note,
                        color: RouteLensPalette.warning
                    )
                }

                if let item = resolvedSelectedItem(in: report) {
                    visualPipelineCard(item, report: report)
                    breakdownCard(item)
                }
            } else if !model.tracing && model.traceError == nil {
                emptyStateCard
            }
        }
    }

    // MARK: - Native NSSearchField + Prominent Primary Action

    private var searchBarSection: some View {
        HStack(spacing: 8) {
            RouteLensSearchField(
                placeholder: L10n.t("Enter domains or URLs (e.g. example.com cdn.example.com)"),
                text: $model.domainQuery,
                focusToken: model.searchFocusToken,
                onSubmit: { model.traceDomains() }
            )
            .frame(height: 28)

            if model.tracing {
                Button {
                    model.cancelTrace()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 14, height: 14)
                }
                .routeLensCircleActionButton()
                .controlSize(.regular)
                .frame(width: 28, height: 28)
                .help(L10n.t("Stop trace"))
                .accessibilityLabel(L10n.t("Stop trace"))
            } else {
                Button {
                    model.traceDomains()
                } label: {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 14, height: 14)
                }
                .routeLensProminentActionButton()
                .controlSize(.regular)
                .frame(width: 28, height: 28)
                .keyboardShortcut(.defaultAction)
                .disabled(DomainTraceInputParser.parse(model.domainQuery).isEmpty)
                .help(L10n.t("Trace domain (↩)"))
                .accessibilityLabel(L10n.t("Trace domain"))
            }
        }
    }

    // MARK: - Multi-Domain Selector (only shown when tracing multiple domains)

    private func domainSelectorBar(_ report: DomainTraceReport) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(report.domains) { item in
                    let selected = (model.selectedTraceTarget ?? report.domains.first?.target) == item.target
                    let dotColor = item.isPrivateTarget ? RouteLensPalette.warning : RouteLensPalette.publicNet
                    Button {
                        model.selectedTraceTarget = item.target
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(selected ? Color.white : dotColor)
                                .frame(width: 6, height: 6)
                            Text(item.host)
                        }
                    }
                    .routeLensChipButton(selected: selected)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    // MARK: - Visual End-to-End Pipeline Strip

    private func visualPipelineCard(_ item: DomainTraceItem, report: DomainTraceReport) -> some View {
        HIGCard(padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(item.host)
                        .font(.headline)
                        .textSelection(.enabled)
                    if !item.connectedIP.isEmpty {
                        StatusBadge(
                            text: item.isPrivateTarget ? L10n.f("Private %@", item.connectedIP) : L10n.f("Public %@", item.connectedIP),
                            color: item.isPrivateTarget ? RouteLensPalette.warning : RouteLensPalette.publicNet,
                            dot: true
                        )
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 6) {
                        Menu {
                            Button {
                                ClipboardHelper.copy(report.markdown, label: L10n.t("Copied Markdown"), model: model)
                            } label: {
                                Label(L10n.t("Copy Markdown Comparison Table"), systemImage: "tablecells")
                            }

                            Button {
                                ClipboardHelper.copy(report.mermaid, label: L10n.t("Copied Mermaid"), model: model)
                            } label: {
                                Label(L10n.t("Copy Mermaid Flowchart"), systemImage: "point.3.connected.trianglepath.dotted")
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 10, weight: .medium))
                                .frame(width: 12, height: 12)
                        }
                        .routeLensInlineMenuButton()
                        .help(L10n.t("Export path report (Markdown / Mermaid)"))
                        .accessibilityLabel(L10n.t("Export path report"))

                        if !item.connectedIP.isEmpty {
                            Button {
                                ClipboardHelper.copy(item.connectedIP, label: L10n.f("Copied %@", item.connectedIP), model: model)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 10, weight: .medium))
                                    .frame(width: 12, height: 12)
                            }
                            .routeLensInlineActionButton()
                            .help(L10n.t("Copy connected IP"))
                            .accessibilityLabel(L10n.t("Copy connected IP"))
                        }
                    }
                }

                HStack(spacing: 4) {
                    pipelineStage(
                        symbol: "laptopcomputer",
                        title: L10n.t("Mac"),
                        subtitle: item.isPrivateTarget ? L10n.t("Private LAN") : (item.proxyTUN.contains("utun") ? L10n.t("TUN Capture") : L10n.t("Direct")),
                        color: .secondary
                    )
                    pipelineArrow
                    pipelineStage(
                        symbol: item.isPrivateTarget ? "exclamationmark.shield" : "globe",
                        title: L10n.t("DNS"),
                        subtitle: conciseDNSStage(item),
                        color: item.isPrivateTarget ? RouteLensPalette.warning : RouteLensPalette.publicNet
                    )
                    pipelineArrow
                    pipelineStage(
                        symbol: item.proxyTUN.contains("utun") ? "arrow.triangle.branch" : (item.isPrivateTarget ? "building.2" : "network"),
                        title: L10n.t("Route / Exit"),
                        subtitle: conciseRouteStage(item),
                        color: item.proxyTUN.contains("utun") ? RouteLensPalette.proxy : (item.isPrivateTarget ? RouteLensPalette.warning : RouteLensPalette.direct)
                    )
                    pipelineArrow
                    pipelineStage(
                        symbol: isDirectOrigin(item.cdnOrigin) ? "server.rack" : "cloud",
                        title: L10n.t("CDN / Origin"),
                        subtitle: conciseCDNStage(item),
                        color: isDirectOrigin(item.cdnOrigin) ? RouteLensPalette.direct : RouteLensPalette.publicNet
                    )
                }

                if !item.latency.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "gauge.with.dots.needle.67percent")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(item.latency)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private func pipelineStage(symbol: String, title: String, subtitle: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(color)
                .frame(height: 16)
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
            Text(subtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: HIGSurfaceTokens.innerRadius, style: .continuous)
                .fill(HIGSurfaceTokens.subtleFill)
        )
    }

    private var pipelineArrow: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }

    // MARK: - Full Breakdown Table (System Settings Grouped Form Style)

    private func breakdownCard(_ item: DomainTraceItem) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HIGSectionHeader(title: L10n.t("Path Breakdown"))

            HIGCard(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(item.breakdownRows.enumerated()), id: \.offset) { idx, pair in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(pair.label)
                                .font(.callout)
                                .foregroundStyle(.primary)
                                .frame(width: 136, alignment: .leading)
                            Text(pair.value.isEmpty ? "—" : pair.value)
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .multilineTextAlignment(.trailing)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        if idx < item.breakdownRows.count - 1 {
                            Divider().opacity(0.45)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Compact Apple-Style Empty State

    private var emptyStateCard: some View {
        HIGCard(padding: 18) {
            VStack(spacing: 12) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 30, weight: .light))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(RouteLensPalette.publicNet)
                    .accessibilityHidden(true)

                VStack(spacing: 4) {
                    Text(L10n.t("End-to-End Domain Path Dissector"))
                        .font(.headline)
                    Text(L10n.t("Enter any domain or URL to inspect public DoH, local DNS hijacking or split DNS, TUN/proxy capture, route hops, egress ISP, CDN POP, and TLS passthrough."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    ForEach(Self.sampleDomains, id: \.self) { sample in
                        Button {
                            model.traceDomains(sample)
                        } label: {
                            Text(sample)
                                .font(.footnote.monospaced())
                        }
                        .routeLensChipButton(selected: false)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Helpers

    private func resolvedSelectedItem(in report: DomainTraceReport) -> DomainTraceItem? {
        if let sel = model.selectedTraceTarget, let found = report.domains.first(where: { $0.target == sel }) {
            return found
        }
        return report.domains.first
    }

    private func isDirectOrigin(_ cdnOrigin: String) -> Bool {
        cdnOrigin.contains("无明显第三方 CDN") || cdnOrigin.localizedCaseInsensitiveContains("no cdn")
    }

    private func conciseDNSStage(_ item: DomainTraceItem) -> String {
        if item.localDNS.contains("劫持") || item.localDNS.localizedCaseInsensitiveContains("hijack") { return L10n.t("Split Hijack") }
        if item.localDNS.contains("Fake-IP") { return "Fake-IP" }
        if item.localDNS.contains("hosts") { return L10n.t("Hosts Override") }
        if item.isPrivateTarget { return L10n.t("Private DNS") }
        return L10n.t("Matches Public")
    }

    private func conciseRouteStage(_ item: DomainTraceItem) -> String {
        if item.proxyTUN.contains("DIRECT") { return L10n.t("TUN Direct") }
        if item.proxyTUN.contains("PROXY") { return L10n.t("TUN Proxy") }
        if item.isPrivateTarget { return L10n.t("Corp Proxy") }
        return L10n.t("Direct WAN")
    }

    private func conciseCDNStage(_ item: DomainTraceItem) -> String {
        let first = item.cdnOrigin.components(separatedBy: "|").first?.trimmingCharacters(in: .whitespaces) ?? ""
        if isDirectOrigin(first) { return L10n.t("Direct Origin") }
        return first.isEmpty ? L10n.t("Origin") : first
    }
}
