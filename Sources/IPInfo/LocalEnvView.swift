import SwiftUI
import AppKit
import IPInfoCore

struct LocalEnvView: View {
    private static let domesticSources: [PublicIPSource] = [.ipip, .upai]
    private static let globalSources: [PublicIPSource] = [.ipinfo, .ipwhois, .ipify, .freeipapi]

    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            egressHeroSection
            tunAndProxySection
            lanAndDNSSection
            sixSourceSection
        }
    }

    // MARK: - 1. Public Egress Hero Summary

    private var egressHeroSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HIGSectionHeader(title: "公网出口总览")

            if let summary = model.exitSummary {
                if summary.isSplit, let dIP = summary.domesticIP, let gIP = summary.globalIP {
                    HStack(alignment: .top, spacing: 10) {
                        egressHeroCard(
                            title: "国内直连出口",
                            color: RouteLensPalette.direct,
                            ip: dIP,
                            detail: summary.domesticDetail ?? "地区未知",
                            fillHeight: true
                        )
                        egressHeroCard(
                            title: "海外 / 代理出口",
                            color: RouteLensPalette.proxy,
                            ip: gIP,
                            detail: summary.globalDetail ?? "地区未知",
                            fillHeight: true
                        )
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    let ip = summary.domesticIP ?? summary.globalIP ?? "不可用"
                    let detail = summary.domesticDetail ?? summary.globalDetail ?? ""
                    egressHeroCard(
                        title: summary.modeLabel,
                        color: RouteLensPalette.direct,
                        ip: ip,
                        detail: detail.isEmpty ? "已确认出口 IP" : detail
                    )
                }

                if summary.hasIntraGroupDivergence {
                    HIGNoticeBanner(
                        symbol: "arrow.triangle.branch",
                        text: "同组内不同探测源返回了不同出口 IP，存在按域名细粒度分流。",
                        color: RouteLensPalette.warning
                    )
                }
            } else {
                HIGCard {
                    HStack(spacing: 8) {
                        if model.refreshing {
                            ProgressView().controlSize(.small)
                            Text("正在并发探测 6 个国内外公网出口源…")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else {
                            Image(systemName: "wifi.exclamationmark")
                                .foregroundStyle(.secondary)
                            Text("暂无公网出口数据，请按 ⌘R 刷新")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func egressHeroCard(
        title: String,
        color: Color,
        ip: String,
        detail: String,
        fillHeight: Bool = false
    ) -> some View {
        HIGCard(padding: 12, fillHeight: fillHeight) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(color)
                        .frame(width: 7, height: 7)
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Button {
                        ClipboardHelper.copy(ip, label: "已拷贝 \(ip)", model: model)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10, weight: .medium))
                            .frame(width: 12, height: 12)
                    }
                    .routeLensInlineActionButton()
                    .help("拷贝出口 IP")
                    .accessibilityLabel("拷贝 \(title) IP")
                }

                Button {
                    ClipboardHelper.copy(ip, label: "已拷贝 \(ip)", model: model)
                } label: {
                    Text(ip)
                        .font(.system(size: 16, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .help("点击拷贝 IP")
                .accessibilityHint("点击拷贝此出口 IP 地址")

                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                if fillHeight {
                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: - 2. TUN & Proxy Routing Card

    private var tunAndProxySection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HIGSectionHeader(title: "本机代理、TUN 与路由接管")

            HIGCard {
                VStack(alignment: .leading, spacing: 9) {
                    if let env = model.localEnv {
                        if env.tuns.isEmpty {
                            keyValueRow(label: "本机 TUN", value: "未检测到活跃 TUN 虚拟网卡")
                        } else {
                            ForEach(env.tuns, id: \.interface) { tun in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(RouteLensPalette.proxy)
                                            .frame(width: 7, height: 7)
                                        Text(tun.interface)
                                            .font(.callout.weight(.semibold).monospaced())
                                        if let ip = tun.ips.first {
                                            Text(ip)
                                                .font(.footnote.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        if tun.isFakeIPTun {
                                            StatusBadge(text: "Fake-IP", color: RouteLensPalette.proxy, dot: false)
                                        }
                                        Spacer(minLength: 6)
                                        Text(tun.ownerSummary)
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                    }

                                    Text(tun.policySummary)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if tun.interface != env.tuns.last?.interface {
                                    Divider().opacity(0.55)
                                }
                            }
                        }

                        Divider().opacity(0.55)

                        keyValueRow(label: "系统代理 / 环境变量", value: env.proxy.summary)
                        if !env.securityAndApps.isEmpty {
                            Divider().opacity(0.55)
                            keyValueRow(
                                label: "其他网络 / 安全软件",
                                value: env.securityAndApps.map(\.displayLabel).joined(separator: " · ")
                            )
                        }
                    } else if let err = model.localEnvError {
                        Text("本机环境分析失败：\(err)")
                            .font(.callout)
                            .foregroundStyle(RouteLensPalette.warning)
                    } else {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在检测本机 TUN、代理内核与系统路由…")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3. LAN, Gateway, DNS & Hosts Card

    private var lanAndDNSSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HIGSectionHeader(title: "局域网、DNS 与 Hosts")

            HIGCard {
                let env = model.localEnv
                let fallbackV4 = model.network.address(for: .ipv4)
                let fallbackV6 = model.network.address(for: .ipv6)

                let iface = (env?.lan.interface.isEmpty == false) ? env!.lan.interface : (fallbackV4?.name ?? "")
                let ipv4Val = (env?.lan.cidr.isEmpty == false) ? env!.lan.cidr : (fallbackV4?.displayIP ?? "不可用")
                let ipv4Copy = (env?.lan.ip.isEmpty == false) ? env!.lan.ip : (fallbackV4?.displayIP ?? "")
                let gwVal = (env?.lan.gateway.isEmpty == false) ? env!.lan.gateway : (model.refreshing ? "检测中…" : "未检测到")
                let ipv6Display = (env?.lan.ipv6.isEmpty == false) ? env!.lan.ipv6 : (fallbackV6?.displayIP ?? "不可用")
                let ipv6Scoped = (env?.lan.ipv6Scoped.isEmpty == false) ? env!.lan.ipv6Scoped : (fallbackV6?.ip ?? ipv6Display)

                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .center, spacing: 12) {
                        metricCell(
                            title: iface.isEmpty ? "局域网 IPv4" : "局域网 IPv4 (\(iface))",
                            value: ipv4Val,
                            copyValue: ipv4Copy
                        )
                        Divider().frame(height: 30).opacity(0.55)
                        metricCell(
                            title: "默认网关",
                            value: gwVal,
                            copyValue: env?.lan.gateway ?? ""
                        )
                    }

                    Divider().opacity(0.55)

                    keyValueRow(label: "局域网 IPv6", value: ipv6Display)
                        .help("完整地址：\(ipv6Scoped)")

                    if let env {
                        Divider().opacity(0.55)
                        let nsText = env.dns.primary.nameservers.joined(separator: ", ")
                        let sdText = env.dns.primary.searchDomains.joined(separator: ", ")
                        let dnsDisplay = nsText.isEmpty ? "未检测到" : (sdText.isEmpty ? nsText : "\(nsText) · \(sdText)")
                        keyValueRow(label: "系统 DNS / Domain", value: dnsDisplay)

                        Divider().opacity(0.55)
                        hostsDisclosure(env.hostsCustom)
                    }
                }
            }
        }
    }

    private func metricCell(title: String, value: String, copyValue: String) -> some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.callout.weight(.medium).monospacedDigit())
                    .foregroundStyle(.primary)
            }
            Spacer(minLength: 4)
            if !copyValue.isEmpty {
                Button {
                    ClipboardHelper.copy(copyValue, label: "已拷贝 \(copyValue)", model: model)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10, weight: .medium))
                        .frame(width: 12, height: 12)
                }
                .routeLensInlineActionButton()
                .help("拷贝 \(copyValue)")
                .accessibilityLabel("拷贝 \(title)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func hostsDisclosure(_ hosts: [HostMapping]) -> some View {
        if hosts.isEmpty {
            keyValueRow(label: "/etc/hosts 自定义", value: "无（仅默认 localhost）")
        } else {
            DisclosureGroup(isExpanded: $model.showAllHosts) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(hosts.prefix(12), id: \.self) { item in
                        HStack {
                            Text(item.host)
                                .font(.footnote.monospaced())
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                            Spacer()
                            Text(item.ip)
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
                .padding(9)
                .background(
                    RoundedRectangle(cornerRadius: HIGSurfaceTokens.innerRadius, style: .continuous)
                        .fill(HIGSurfaceTokens.subtleFill)
                )
                .padding(.top, 6)
            } label: {
                HStack {
                    Text("/etc/hosts 自定义")
                        .font(.callout)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("\(hosts.count) 条映射")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
        }
    }

    // MARK: - 4. Six Independent Public IPv4 Sources (Native DisclosureGroup)

    private var sixSourceSection: some View {
        HIGCard(padding: 12) {
            DisclosureGroup(isExpanded: $model.showSourceDetails) {
                VStack(alignment: .leading, spacing: 8) {
                    Divider()
                        .opacity(0.55)
                        .padding(.top, 6)

                    groupTag("国内直连视角", color: RouteLensPalette.direct)
                    ForEach(Self.domesticSources, id: \.self) { source in
                        sourceRow(source)
                        if source != Self.domesticSources.last { Divider().opacity(0.45) }
                    }

                    Divider().padding(.vertical, 2).opacity(0.55)

                    groupTag("海外 / 代理视角", color: RouteLensPalette.proxy)
                    ForEach(Self.globalSources, id: \.self) { source in
                        sourceRow(source)
                        if source != Self.globalSources.last { Divider().opacity(0.45) }
                    }
                }
            } label: {
                HStack {
                    Text("多源公网 IPv4 明细（6 源独立实测）")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(model.showSourceDetails ? "收起" : "展开")
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
        }
    }

    private func groupTag(_ title: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func sourceRow(_ source: PublicIPSource) -> some View {
        let info = model.publicIPs[source]
        let error = model.errors[source]
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(source.name)
                    .font(.callout.weight(.medium))
                Link(destination: source.url) {
                    HStack(spacing: 3) {
                        Text(source.url.absoluteString)
                            .font(.footnote)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(RouteLensPalette.publicNet)
                .help(source.requestDetails(for: info))
            }
            .frame(width: 215, alignment: .leading)

            VStack(alignment: .trailing, spacing: 2) {
                if let info {
                    Button {
                        ClipboardHelper.copy(info.ip, label: "已拷贝 \(info.ip)", model: model)
                    } label: {
                        Text(info.ip)
                            .font(.callout.weight(.medium).monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .help("点击拷贝 IP")
                    .accessibilityHint("点击拷贝 \(source.name) 返回的 IP")

                    Text(info.locationWithISP.isEmpty ? "地区未知" : info.locationWithISP)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)

                    if let error {
                        HStack(spacing: 3) {
                            Text(error + " · 上次成功")
                            Text(info.measuredAt, style: .time)
                        }
                        .font(.footnote)
                        .foregroundStyle(RouteLensPalette.warning)
                    }
                } else {
                    Text(error ?? (model.refreshing ? "探测中…" : "不可用"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.vertical, 1)
    }

    /// Clean macOS System Settings two-column row without decorative icon clutter.
    private func keyValueRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.callout)
                .foregroundStyle(.primary)
                .frame(width: 128, alignment: .leading)
            Text(value)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}
