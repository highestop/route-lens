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
                            Text("正在并发拆解全链路…")
                                .font(.callout.weight(.medium))
                            Text("DoH 公网对比 · 本机 DNS · TUN / 路由跳点 · 出口 · CDN · TLS 证书")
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
                placeholder: "输入域名或 URL（如 example.com cdn.example.com）",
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
                .help("停止拆解")
                .accessibilityLabel("停止拆解")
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
                .help("开始拆解域名 (↩)")
                .accessibilityLabel("开始拆解域名")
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
                            text: item.isPrivateTarget ? "内网 \(item.connectedIP)" : "公网 \(item.connectedIP)",
                            color: item.isPrivateTarget ? RouteLensPalette.warning : RouteLensPalette.publicNet,
                            dot: true
                        )
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 6) {
                        Menu {
                            Button {
                                ClipboardHelper.copy(report.markdown, label: "已拷贝 Markdown", model: model)
                            } label: {
                                Label("拷贝 Markdown 对比表格", systemImage: "tablecells")
                            }

                            Button {
                                ClipboardHelper.copy(report.mermaid, label: "已拷贝 Mermaid", model: model)
                            } label: {
                                Label("拷贝 Mermaid 拓扑图", systemImage: "point.3.connected.trianglepath.dotted")
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 10, weight: .medium))
                                .frame(width: 12, height: 12)
                        }
                        .routeLensInlineMenuButton()
                        .help("导出链路报告（Markdown / Mermaid）")
                        .accessibilityLabel("导出链路报告")

                        if !item.connectedIP.isEmpty {
                            Button {
                                ClipboardHelper.copy(item.connectedIP, label: "已拷贝 \(item.connectedIP)", model: model)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 10, weight: .medium))
                                    .frame(width: 12, height: 12)
                            }
                            .routeLensInlineActionButton()
                            .help("拷贝连接 IP")
                            .accessibilityLabel("拷贝连接 IP")
                        }
                    }
                }

                HStack(spacing: 4) {
                    pipelineStage(
                        symbol: "laptopcomputer",
                        title: "本机",
                        subtitle: item.isPrivateTarget ? "物理内网" : (item.proxyTUN.contains("utun") ? "TUN 接管" : "直连"),
                        color: .secondary
                    )
                    pipelineArrow
                    pipelineStage(
                        symbol: item.isPrivateTarget ? "exclamationmark.shield" : "globe",
                        title: "DNS",
                        subtitle: conciseDNSStage(item),
                        color: item.isPrivateTarget ? RouteLensPalette.warning : RouteLensPalette.publicNet
                    )
                    pipelineArrow
                    pipelineStage(
                        symbol: item.proxyTUN.contains("utun") ? "arrow.triangle.branch" : (item.isPrivateTarget ? "building.2" : "network"),
                        title: "路由 / 出口",
                        subtitle: conciseRouteStage(item),
                        color: item.proxyTUN.contains("utun") ? RouteLensPalette.proxy : (item.isPrivateTarget ? RouteLensPalette.warning : RouteLensPalette.direct)
                    )
                    pipelineArrow
                    pipelineStage(
                        symbol: item.cdnOrigin.contains("无明显第三方 CDN") ? "server.rack" : "cloud",
                        title: "CDN / 源站",
                        subtitle: conciseCDNStage(item),
                        color: item.cdnOrigin.contains("无明显第三方 CDN") ? RouteLensPalette.direct : RouteLensPalette.publicNet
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
            HIGSectionHeader(title: "逐项链路拆解明细")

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
                    Text("端到端域名链路拆解")
                        .font(.headline)
                    Text("输入任意域名或完整资源 URL，自动透视真实公网 DoH、本机 DNS 劫持 / 分流、TUN 与代理判定、路由跳点、出口运营商、CDN 节点及 TLS 透传状态。")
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

    private func conciseDNSStage(_ item: DomainTraceItem) -> String {
        if item.localDNS.contains("劫持") { return "内网劫持" }
        if item.localDNS.contains("Fake-IP") { return "Fake-IP" }
        if item.localDNS.contains("hosts") { return "Hosts 覆盖" }
        if item.isPrivateTarget { return "内网私有" }
        return "公网一致"
    }

    private func conciseRouteStage(_ item: DomainTraceItem) -> String {
        if item.proxyTUN.contains("DIRECT") { return "TUN 直连" }
        if item.proxyTUN.contains("PROXY") { return "TUN 代理" }
        if item.isPrivateTarget { return "内网加速代理" }
        return "物理直连"
    }

    private func conciseCDNStage(_ item: DomainTraceItem) -> String {
        let first = item.cdnOrigin.components(separatedBy: "|").first?.trimmingCharacters(in: .whitespaces) ?? ""
        if first.contains("无明显第三方 CDN") { return "直连源站" }
        return first.isEmpty ? "源站" : first
    }
}
