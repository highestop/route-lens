import Foundation

public struct DomainTraceReport: Codable, Equatable, Sendable {
    public var domains: [DomainTraceItem]
    public var markdown: String
    public var mermaid: String
    public var crossSpaceNote: String?

    enum CodingKeys: String, CodingKey {
        case domains, markdown, mermaid
        case crossSpaceNote = "cross_space_note"
    }

    public init(
        domains: [DomainTraceItem] = [],
        markdown: String = "",
        mermaid: String = "",
        crossSpaceNote: String? = nil
    ) {
        self.domains = domains
        self.markdown = markdown
        self.mermaid = mermaid
        self.crossSpaceNote = crossSpaceNote
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        domains = try c.decodeIfPresent([DomainTraceItem].self, forKey: .domains) ?? []
        markdown = try c.decodeIfPresent(String.self, forKey: .markdown) ?? ""
        mermaid = try c.decodeIfPresent(String.self, forKey: .mermaid) ?? ""
        crossSpaceNote = try c.decodeIfPresent(String.self, forKey: .crossSpaceNote)
    }
}

public struct DomainTraceItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String { target }
    public var target: String
    public var host: String
    public var url: String
    public var connectedIP: String
    public var connectedIPType: String
    public var isPrivateTarget: Bool
    public var publicDNS: String
    public var localDNS: String
    public var proxyTUN: String
    public var routeHops: String
    public var egress: String
    public var latency: String
    public var cdnOrigin: String
    public var tls: String

    enum CodingKeys: String, CodingKey {
        case target, host, url, egress, latency, tls
        case connectedIP = "connected_ip"
        case connectedIPType = "connected_ip_type"
        case isPrivateTarget = "is_private_target"
        case publicDNS = "public_dns"
        case localDNS = "local_dns"
        case proxyTUN = "proxy_tun"
        case routeHops = "route_hops"
        case cdnOrigin = "cdn_origin"
    }

    public init(
        target: String,
        host: String,
        url: String,
        connectedIP: String = "",
        connectedIPType: String = "",
        isPrivateTarget: Bool = false,
        publicDNS: String = "",
        localDNS: String = "",
        proxyTUN: String = "",
        routeHops: String = "",
        egress: String = "",
        latency: String = "",
        cdnOrigin: String = "",
        tls: String = ""
    ) {
        self.target = target
        self.host = host
        self.url = url
        self.connectedIP = connectedIP
        self.connectedIPType = connectedIPType
        self.isPrivateTarget = isPrivateTarget
        self.publicDNS = publicDNS
        self.localDNS = localDNS
        self.proxyTUN = proxyTUN
        self.routeHops = routeHops
        self.egress = egress
        self.latency = latency
        self.cdnOrigin = cdnOrigin
        self.tls = tls
    }

    public var breakdownRows: [(label: String, value: String)] {
        [
            (L10n.t("Public DNS (DoH)"), publicDNS),
            (L10n.t("Local DNS"), localDNS),
            (L10n.t("Proxy / TUN"), proxyTUN),
            (L10n.t("Route Hops"), routeHops),
            (L10n.t("Public Egress"), egress),
            (L10n.t("Latency & Status"), latency),
            (L10n.t("CDN & Origin"), cdnOrigin),
            (L10n.t("TLS & Passthrough"), tls),
        ]
    }
}

public enum DomainTraceInputParser {
    public static func parse(_ raw: String) -> [String] {
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;，；"))
        var seen: Set<String> = []
        var result: [String] = []
        for token in raw.components(separatedBy: separators) {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result
    }
}
