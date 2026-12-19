import Foundation

public enum PublicIPGroup: String, CaseIterable, Sendable {
    case domestic
    case global

    public var label: String {
        switch self {
        case .domestic: return L10n.t("Direct View")
        case .global: return L10n.t("Global / Proxy View")
        }
    }

    public var shortTag: String {
        switch self {
        case .domestic: return L10n.t("Direct")
        case .global: return L10n.t("Global")
        }
    }
}

public enum PublicIPSource: String, CaseIterable, Sendable {
    case ipwhois, ipinfo, freeipapi, ipip, upai, ipify

    public var group: PublicIPGroup {
        switch self {
        case .ipip, .upai: return .domestic
        case .ipwhois, .ipinfo, .ipify, .freeipapi: return .global
        }
    }

    public var name: String {
        switch self {
        case .ipwhois: return "ipwho.is"
        case .ipinfo: return "ipinfo.io"
        case .freeipapi: return "FreeIPAPI"
        case .ipip: return "IPIP.net"
        case .upai: return "Upai"
        case .ipify: return "ipify IPv4"
        }
    }

    public var url: URL {
        let value: String
        switch self {
        case .ipwhois: value = "https://ipwho.is/"
        case .ipinfo: value = "https://ipinfo.io/json"
        case .freeipapi: value = "https://free.freeipapi.com/api/v1/json/"
        case .ipip: value = "https://myip.ipip.net/json"
        case .upai: value = "https://pubstatic.b0.upaiyun.com/?_upnode"
        case .ipify: value = "https://api.ipify.org?format=json"
        }
        return URL(string: value)!
    }

    public func requestDetails(for info: PublicIPInfo?) -> String {
        var text = "Request: " + url.absoluteString
        if self == .ipify, let info { text += "\nLocation lookup: " + Self.ipwhois.url.appendingPathComponent(info.ip).absoluteString }
        return text + "\nOpen request URL in browser"
    }
}

public struct PublicIPInfo: Equatable, Sendable {
    public var ip: String
    public var location: String
    public var isp: String?
    public var countryCode: String?
    public var usedProxy: Bool?
    public var measuredAt: Date

    public var proxyDescription: String {
        guard let usedProxy else { return "Unknown" }
        return usedProxy ? "Via proxy" : "System routing"
    }

    public var locationWithISP: String {
        let parts = [location, isp ?? ""].filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    public init(
        ip: String,
        location: String = "",
        isp: String? = nil,
        countryCode: String? = nil,
        usedProxy: Bool? = nil,
        measuredAt: Date = Date()
    ) {
        self.ip = ip
        self.location = location
        self.isp = isp
        self.countryCode = countryCode
        self.usedProxy = usedProxy
        self.measuredAt = measuredAt
    }

    public static func decode(_ data: Data, source: PublicIPSource, usedProxy: Bool? = nil) throws -> PublicIPInfo {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["success"] as? Bool != false else { throw PublicIPError.invalidResponse }
        func text(_ value: Any?) -> String? {
            guard let value = value as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        var address: String?
        var parts: [String?] = []
        var isp: String?
        var countryCode: String?
        switch source {
        case .ipwhois:
            address = text(root["ip"]); countryCode = text(root["country_code"])
            parts = [text(root["country"]), text(root["region"]), text(root["city"])]
            if let conn = root["connection"] as? [String: Any] {
                let org = text(conn["isp"]) ?? text(conn["org"])
                if let asn = conn["asn"] as? Int, let org {
                    isp = "AS\(asn) \(org)"
                } else {
                    isp = org
                }
            }
        case .ipinfo:
            address = text(root["ip"]); countryCode = text(root["country"])
            parts = [countryCode, text(root["region"]), text(root["city"])]
            isp = text(root["org"])
        case .freeipapi:
            if let version = root["ipVersion"] as? Int, version != 4 {
                throw version == 6 ? PublicIPError.ipv6Response : PublicIPError.invalidResponse
            }
            address = text(root["ipAddress"]); countryCode = text(root["countryCode"])
            parts = [text(root["countryName"]), text(root["regionName"]), text(root["cityName"])]
        case .ipip:
            guard root["ret"] as? String == "ok", let body = root["data"] as? [String: Any] else { throw PublicIPError.invalidResponse }
            address = text(body["ip"])
            let locArray = body["location"] as? [String] ?? []
            parts = locArray.prefix(4).map { text($0) }
            if locArray.count >= 5 { isp = text(locArray[4]) }
        case .upai:
            // addr/addr_location belong to the CDN node, not the client.
            address = text(root["remote_addr"])
            let location = root["remote_addr_location"] as? [String: Any] ?? [:]
            parts = [text(location["country"]), text(location["province"]), text(location["city"])]
            isp = text(location["isp"])
        case .ipify:
            address = text(root["ip"])
        }
        guard let ip = address, !ip.contains("%"), let family = IPFamily(address: ip) else { throw PublicIPError.invalidResponse }
        guard family == .ipv4 else { throw PublicIPError.ipv6Response }
        var unique: [String] = []
        for part in parts.compactMap({ $0 }) where !unique.contains(part) { unique.append(part) }
        return PublicIPInfo(ip: ip, location: unique.joined(separator: " · "), isp: isp, countryCode: countryCode, usedProxy: usedProxy)
    }
}

public enum PublicIPError: LocalizedError {
    case unavailable, invalidResponse, ipv6Response
    case httpStatus(Int)
    public var errorDescription: String? {
        switch self {
        case .unavailable: return "Unavailable"
        case .invalidResponse: return "Invalid response"
        case .ipv6Response: return "IPv6 response"
        case .httpStatus(429): return "Rate limited (429)"
        case let .httpStatus(status): return "Request failed (\(status))"
        }
    }
}

public struct IPReply: Sendable {
    public var data: Data
    public var status: Int
    public var usedProxy: Bool?
    public init(data: Data, status: Int = 200, usedProxy: Bool? = nil) {
        self.data = data; self.status = status; self.usedProxy = usedProxy
    }
}

public struct PublicIPService: Sendable {
    private let request: @Sendable (URL) async throws -> IPReply
    public init() { self.request = { try await Self.load($0) } }
    public init(request: @escaping @Sendable (URL) async throws -> IPReply) { self.request = request }

    public func measure(_ source: PublicIPSource) async throws -> PublicIPInfo {
        try Task.checkCancellation()
        let reply = try await request(source.url)
        try Task.checkCancellation()
        guard reply.status == 200 else { throw PublicIPError.httpStatus(reply.status) }
        var exit = try PublicIPInfo.decode(reply.data, source: source, usedProxy: reply.usedProxy)
        if source == .ipify {
            do {
                let metadata = try await request(PublicIPSource.ipwhois.url.appendingPathComponent(exit.ip))
                try Task.checkCancellation()
                guard metadata.status == 200 else { return exit }
                let details = try PublicIPInfo.decode(metadata.data, source: .ipwhois)
                guard details.ip == exit.ip else { return exit }
                exit.location = details.location
                exit.isp = details.isp
                exit.countryCode = details.countryCode
            } catch {
                try Task.checkCancellation()
            }
        }
        return exit
    }

    private static func load(_ url: URL) async throws -> IPReply {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6; config.timeoutIntervalForResource = 8
        config.waitsForConnectivity = false; config.urlCache = nil; config.httpCookieStorage = nil
        config.urlCredentialStorage = nil; config.httpShouldSetCookies = false
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("RouteLens/0.4 (macOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let metrics = ProxyMetrics()
        let (data, response) = try await session.data(for: request, delegate: metrics)
        return IPReply(data: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0, usedProxy: metrics.usedProxy)
    }
}

private final class ProxyMetrics: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var observation: Bool?
    var usedProxy: Bool? { lock.lock(); defer { lock.unlock() }; return observation }
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        lock.lock(); observation = metrics.transactionMetrics.last?.isProxyConnection; lock.unlock()
    }
}
