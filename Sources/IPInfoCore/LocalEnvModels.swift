import Foundation

public struct LocalEnvReport: Codable, Equatable, Sendable {
    public var lan: LANInfo
    public var dns: DNSInfo
    public var proxy: ProxyInfo
    public var hostsCustom: [HostMapping]
    public var tuns: [TUNInterfaceInfo]
    public var securityAndApps: [SecurityAppInfo]

    enum CodingKeys: String, CodingKey {
        case lan, dns, proxy, tuns
        case hostsCustom = "hosts_custom"
        case securityAndApps = "security_and_apps"
    }

    public init(
        lan: LANInfo = LANInfo(),
        dns: DNSInfo = DNSInfo(),
        proxy: ProxyInfo = ProxyInfo(),
        hostsCustom: [HostMapping] = [],
        tuns: [TUNInterfaceInfo] = [],
        securityAndApps: [SecurityAppInfo] = []
    ) {
        self.lan = lan
        self.dns = dns
        self.proxy = proxy
        self.hostsCustom = hostsCustom
        self.tuns = tuns
        self.securityAndApps = securityAndApps
    }
}

public struct LANInfo: Codable, Equatable, Sendable {
    public var interface: String
    public var ip: String
    public var cidr: String
    public var ipv6: String
    public var ipv6Scoped: String
    public var gateway: String
    public var mac: String

    enum CodingKeys: String, CodingKey {
        case interface, ip, cidr, ipv6, gateway, mac
        case ipv6Scoped = "ipv6_scoped"
    }

    public init(
        interface: String = "",
        ip: String = "",
        cidr: String = "",
        ipv6: String = "",
        ipv6Scoped: String = "",
        gateway: String = "",
        mac: String = ""
    ) {
        self.interface = interface
        self.ip = ip
        self.cidr = cidr
        self.ipv6 = ipv6
        self.ipv6Scoped = ipv6Scoped
        self.gateway = gateway
        self.mac = mac
    }
}

public struct DNSResolverInfo: Codable, Equatable, Sendable {
    public var id: Int?
    public var nameservers: [String]
    public var searchDomains: [String]
    public var domain: String
    public var ifIndex: String

    enum CodingKeys: String, CodingKey {
        case id, nameservers, domain
        case searchDomains = "search_domains"
        case ifIndex = "if_index"
    }

    public init(
        id: Int? = nil,
        nameservers: [String] = [],
        searchDomains: [String] = [],
        domain: String = "",
        ifIndex: String = ""
    ) {
        self.id = id
        self.nameservers = nameservers
        self.searchDomains = searchDomains
        self.domain = domain
        self.ifIndex = ifIndex
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(Int.self, forKey: .id)
        nameservers = try c.decodeIfPresent([String].self, forKey: .nameservers) ?? []
        searchDomains = try c.decodeIfPresent([String].self, forKey: .searchDomains) ?? []
        domain = try c.decodeIfPresent(String.self, forKey: .domain) ?? ""
        ifIndex = try c.decodeIfPresent(String.self, forKey: .ifIndex) ?? ""
    }
}

public struct DNSInfo: Codable, Equatable, Sendable {
    public var primary: DNSResolverInfo
    public var resolvers: [DNSResolverInfo]

    public init(primary: DNSResolverInfo = DNSResolverInfo(), resolvers: [DNSResolverInfo] = []) {
        self.primary = primary
        self.resolvers = resolvers
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        primary = try c.decodeIfPresent(DNSResolverInfo.self, forKey: .primary) ?? DNSResolverInfo()
        resolvers = try c.decodeIfPresent([DNSResolverInfo].self, forKey: .resolvers) ?? []
    }
}

public struct ProxyInfo: Codable, Equatable, Sendable {
    public var httpEnabled: Bool
    public var http: String
    public var httpsEnabled: Bool
    public var https: String
    public var socksEnabled: Bool
    public var socks: String
    public var pacEnabled: Bool
    public var pacUrl: String
    public var envProxies: [String: String]

    enum CodingKeys: String, CodingKey {
        case http, https, socks
        case httpEnabled = "http_enabled"
        case httpsEnabled = "https_enabled"
        case socksEnabled = "socks_enabled"
        case pacEnabled = "pac_enabled"
        case pacUrl = "pac_url"
        case envProxies = "env_proxies"
    }

    public init(
        httpEnabled: Bool = false,
        http: String = "",
        httpsEnabled: Bool = false,
        https: String = "",
        socksEnabled: Bool = false,
        socks: String = "",
        pacEnabled: Bool = false,
        pacUrl: String = "",
        envProxies: [String: String] = [:]
    ) {
        self.httpEnabled = httpEnabled
        self.http = http
        self.httpsEnabled = httpsEnabled
        self.https = https
        self.socksEnabled = socksEnabled
        self.socks = socks
        self.pacEnabled = pacEnabled
        self.pacUrl = pacUrl
        self.envProxies = envProxies
    }

    public var summary: String {
        var parts: [String] = []
        if httpEnabled { parts.append("HTTP \(http)") }
        if httpsEnabled { parts.append("HTTPS \(https)") }
        if socksEnabled { parts.append("SOCKS \(socks)") }
        if pacEnabled { parts.append("PAC") }
        if !envProxies.isEmpty {
            let envText = envProxies.keys.sorted().map { "\($0)=\(envProxies[$0] ?? "")" }.joined(separator: ", ")
            parts.append("Env: \(envText)")
        }
        return parts.isEmpty ? L10n.t("Disabled") : parts.joined(separator: " · ")
    }
}

public struct HostMapping: Codable, Equatable, Hashable, Sendable {
    public var ip: String
    public var host: String

    public init(ip: String, host: String) {
        self.ip = ip
        self.host = host
    }
}

public struct TUNInterfaceInfo: Codable, Equatable, Hashable, Sendable {
    public var interface: String
    public var ips: [String]
    public var isFakeIPTun: Bool
    public var routeCount: Int
    public var capturesPublic: Bool
    public var policySummary: String
    public var ownerSummary: String

    enum CodingKeys: String, CodingKey {
        case interface, ips
        case isFakeIPTun = "is_fake_ip_tun"
        case routeCount = "route_count"
        case capturesPublic = "captures_public"
        case policySummary = "policy_summary"
        case ownerSummary = "owner_summary"
    }

    public init(
        interface: String,
        ips: [String] = [],
        isFakeIPTun: Bool = false,
        routeCount: Int = 0,
        capturesPublic: Bool = false,
        policySummary: String = "",
        ownerSummary: String = ""
    ) {
        self.interface = interface
        self.ips = ips
        self.isFakeIPTun = isFakeIPTun
        self.routeCount = routeCount
        self.capturesPublic = capturesPublic
        self.policySummary = policySummary
        self.ownerSummary = ownerSummary
    }
}

public struct SecurityAppInfo: Codable, Equatable, Hashable, Sendable {
    public var kernel: String
    public var app: String

    public init(kernel: String, app: String = "") {
        self.kernel = kernel
        self.app = app
    }

    public var displayLabel: String {
        if !app.isEmpty && kernel.contains("飞连") {
            return "\(app) (飞连)"
        }
        if !app.isEmpty {
            return "\(app) (\(kernel))"
        }
        return kernel
    }
}
