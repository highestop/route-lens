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
            HIGSectionHeader(title: L10n.t("Public Egress Overview"))

            if let summary = model.exitSummary {
                if summary.isSplit, let dIP = summary.domesticIP, let gIP = summary.globalIP {
                    HStack(alignment: .top, spacing: 10) {
                        egressHeroCard(
                            title: L10n.t("Direct Exit"),
                            color: RouteLensPalette.direct,
                            ip: dIP,
                            detail: summary.domesticDetail ?? L10n.t("Unknown region"),
                            fillHeight: true
                        )
                        egressHeroCard(
                            title: L10n.t("Global / Proxy Exit"),
                            color: RouteLensPalette.proxy,
                            ip: gIP,
                            detail: summary.globalDetail ?? L10n.t("Unknown region"),
                            fillHeight: true
                        )
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    let ip = summary.domesticIP ?? summary.globalIP ?? L10n.t("Unavailable")
                    let detail = summary.domesticDetail ?? summary.globalDetail ?? ""
                    egressHeroCard(
                        title: summary.modeLabel,
                        color: RouteLensPalette.direct,
                        ip: ip,
                        detail: detail.isEmpty ? L10n.t("Confirmed exit IP") : detail
                    )
                }

                if summary.hasIntraGroupDivergence {
                    HIGNoticeBanner(
                        symbol: "arrow.triangle.branch",
                        text: L10n.t("Different sources within the same group returned different exit IPs, indicating per-domain split routing."),
                        color: RouteLensPalette.warning
                    )
                }
            } else {
                HIGCard {
                    HStack(spacing: 8) {
                        if model.refreshing {
                            ProgressView().controlSize(.small)
                            Text(L10n.t("Probing 6 domestic & global public IP sources…"))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else {
                            Image(systemName: "wifi.exclamationmark")
                                .foregroundStyle(.secondary)
                            Text(L10n.t("No public egress data yet — press ⌘R to refresh"))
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
                        ClipboardHelper.copy(ip, label: L10n.f("Copied %@", ip), model: model)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10, weight: .medium))
                            .frame(width: 12, height: 12)
                    }
                    .routeLensInlineActionButton()
                    .help(L10n.t("Copy exit IP"))
                    .accessibilityLabel(L10n.f("Copy %@ IP", title))
                }

                Button {
                    ClipboardHelper.copy(ip, label: L10n.f("Copied %@", ip), model: model)
                } label: {
                    Text(ip)
                        .font(.system(size: 16, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .help(L10n.t("Click to copy IP"))
                .accessibilityHint(L10n.t("Click to copy this exit IP address"))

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
            HIGSectionHeader(title: L10n.t("Local Proxy, TUN & Route Policy"))

            HIGCard {
                VStack(alignment: .leading, spacing: 9) {
                    if let env = model.localEnv {
                        if env.tuns.isEmpty {
                            keyValueRow(label: L10n.t("Local TUN"), value: L10n.t("No active TUN interface detected"))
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

                        keyValueRow(label: L10n.t("System Proxy / Env"), value: env.proxy.summary)
                        if !env.securityAndApps.isEmpty {
                            Divider().opacity(0.55)
                            keyValueRow(
                                label: L10n.t("Other Network / Security Apps"),
                                value: env.securityAndApps.map(\.displayLabel).joined(separator: " · ")
                            )
                        }
                    } else if let err = model.localEnvError {
                        Text(L10n.f("Local environment check failed: %@", err))
                            .font(.callout)
                            .foregroundStyle(RouteLensPalette.warning)
                    } else {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(L10n.t("Inspecting local TUN, proxy kernels, and system routes…"))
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
            HIGSectionHeader(title: L10n.t("LAN, DNS & Hosts"))

            HIGCard {
                let env = model.localEnv
                let fallbackV4 = model.network.address(for: .ipv4)
                let fallbackV6 = model.network.address(for: .ipv6)

                let iface = (env?.lan.interface.isEmpty == false) ? env!.lan.interface : (fallbackV4?.name ?? "")
                let ipv4Val = (env?.lan.cidr.isEmpty == false) ? env!.lan.cidr : (fallbackV4?.displayIP ?? L10n.t("Unavailable"))
                let ipv4Copy = (env?.lan.ip.isEmpty == false) ? env!.lan.ip : (fallbackV4?.displayIP ?? "")
                let gwVal = (env?.lan.gateway.isEmpty == false) ? env!.lan.gateway : (model.refreshing ? L10n.t("Checking…") : L10n.t("Not detected"))
                let ipv6Display = (env?.lan.ipv6.isEmpty == false) ? env!.lan.ipv6 : (fallbackV6?.displayIP ?? L10n.t("Unavailable"))
                let ipv6Scoped = (env?.lan.ipv6Scoped.isEmpty == false) ? env!.lan.ipv6Scoped : (fallbackV6?.ip ?? ipv6Display)

                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .center, spacing: 12) {
                        metricCell(
                            title: iface.isEmpty ? L10n.t("LAN IPv4") : L10n.f("LAN IPv4 (%@)", iface),
                            value: ipv4Val,
                            copyValue: ipv4Copy
                        )
                        Divider().frame(height: 30).opacity(0.55)
                        metricCell(
                            title: L10n.t("Default Gateway"),
                            value: gwVal,
                            copyValue: env?.lan.gateway ?? ""
                        )
                    }

                    Divider().opacity(0.55)

                    keyValueRow(label: L10n.t("LAN IPv6"), value: ipv6Display)
                        .help(L10n.f("Full address: %@", ipv6Scoped))

                    if let env {
                        Divider().opacity(0.55)
                        let nsText = env.dns.primary.nameservers.joined(separator: ", ")
                        let sdText = env.dns.primary.searchDomains.joined(separator: ", ")
                        let dnsDisplay = nsText.isEmpty ? L10n.t("Not detected") : (sdText.isEmpty ? nsText : "\(nsText) · \(sdText)")
                        keyValueRow(label: L10n.t("System DNS / Domain"), value: dnsDisplay)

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
                    ClipboardHelper.copy(copyValue, label: L10n.f("Copied %@", copyValue), model: model)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10, weight: .medium))
                        .frame(width: 12, height: 12)
                }
                .routeLensInlineActionButton()
                .help(L10n.f("Copy %@", copyValue))
                .accessibilityLabel(L10n.f("Copy %@", title))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func hostsDisclosure(_ hosts: [HostMapping]) -> some View {
        if hosts.isEmpty {
            keyValueRow(label: L10n.t("Custom /etc/hosts"), value: L10n.t("None (default localhost only)"))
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
                    Text(L10n.t("Custom /etc/hosts"))
                        .font(.callout)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(L10n.f("%d entries", hosts.count))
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

                    groupTag(L10n.t("Direct View"), color: RouteLensPalette.direct)
                    ForEach(Self.domesticSources, id: \.self) { source in
                        sourceRow(source)
                        if source != Self.domesticSources.last { Divider().opacity(0.45) }
                    }

                    Divider().padding(.vertical, 2).opacity(0.55)

                    groupTag(L10n.t("Global / Proxy View"), color: RouteLensPalette.proxy)
                    ForEach(Self.globalSources, id: \.self) { source in
                        sourceRow(source)
                        if source != Self.globalSources.last { Divider().opacity(0.45) }
                    }
                }
            } label: {
                HStack {
                    Text(L10n.t("Multi-Source Public IPv4 Details (6 Independent Sources)"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(model.showSourceDetails ? L10n.t("Collapse") : L10n.t("Expand"))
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
                        ClipboardHelper.copy(info.ip, label: L10n.f("Copied %@", info.ip), model: model)
                    } label: {
                        Text(info.ip)
                            .font(.callout.weight(.medium).monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("Click to copy IP"))
                    .accessibilityHint(L10n.f("Click to copy IP returned by %@", source.name))

                    Text(info.locationWithISP.isEmpty ? L10n.t("Unknown region") : info.locationWithISP)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)

                    if let error {
                        HStack(spacing: 3) {
                            Text(error + L10n.t(" · Last OK"))
                            Text(info.measuredAt, style: .time)
                        }
                        .font(.footnote)
                        .foregroundStyle(RouteLensPalette.warning)
                    }
                } else {
                    Text(error ?? (model.refreshing ? L10n.t("Probing…") : L10n.t("Unavailable")))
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
