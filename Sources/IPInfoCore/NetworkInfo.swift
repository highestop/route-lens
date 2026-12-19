import Foundation
import Darwin

public struct InterfaceAddress: Equatable, Hashable, Sendable {
    public var name: String
    public var ip: String
    public var active: Bool
    public var family: IPFamily? { IPFamily(address: ip) }
    public var displayIP: String { family == .ipv6 ? String(ip.prefix { $0 != "%" }) : ip }
    public init(name: String, ip: String, active: Bool = true) {
        self.name = name; self.ip = ip; self.active = active
    }
}

public struct NetworkSnapshot: Equatable, Sendable {
    public var addresses: [InterfaceAddress]
    public var proxies: [String]?
    public var tunStatus: TUNStatus
    public var proxyCores: [String]?
    public init(addresses: [InterfaceAddress] = [], proxies: [String]? = nil, tunStatus: TUNStatus = .unknown, proxyCores: [String]? = nil) {
        self.addresses = addresses; self.proxies = proxies; self.tunStatus = tunStatus; self.proxyCores = proxyCores
    }
    public var proxyCoreDescription: String { proxyCores?.joined(separator: ", ") ?? "" }
    public var systemProxyStatus: String {
        proxies.map { $0.isEmpty ? "Not configured" : "Configured" } ?? "Unavailable"
    }

    public static func current() -> NetworkSnapshot {
        var list: UnsafeMutablePointer<ifaddrs>?
        var entries: [InterfaceAddress] = []
        if getifaddrs(&list) == 0 {
            defer { freeifaddrs(list) }
            var cursor = list
            while let pointer = cursor {
                let interface = pointer.pointee
                cursor = interface.ifa_next
                let name = String(cString: interface.ifa_name)
                let active = interface.ifa_flags & UInt32(IFF_UP) != 0 && interface.ifa_flags & UInt32(IFF_RUNNING) != 0
                guard let address = interface.ifa_addr,
                      address.pointee.sa_family == UInt8(AF_INET) || address.pointee.sa_family == UInt8(AF_INET6) else { continue }
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    entries.append(InterfaceAddress(name: name, ip: String(cString: host), active: active))
                }
            }
        }
        return NetworkSnapshot(addresses: lanAddresses(entries))
    }

    public static func lanAddresses(_ interfaces: [InterfaceAddress]) -> [InterfaceAddress] {
        let candidates = Set(interfaces.filter {
            $0.active && ($0.name.hasPrefix("en") || $0.name.hasPrefix("bridge")) &&
            validIP($0.ip) && $0.ip != "0.0.0.0" && !$0.ip.hasPrefix("127.") && $0.ip != "::" && $0.ip != "::1"
        })
        return candidates.filter {
            let ip = $0.ip.lowercased()
            if $0.family == .ipv6 { return !ip.hasPrefix("ff") }
            return (Int(ip.split(separator: ".").first ?? "") ?? 0) < 224
        }.sorted {
            if $0.name.hasPrefix("en") != $1.name.hasPrefix("en") { return $0.name.hasPrefix("en") }
            if $0.name != $1.name { return $0.name < $1.name }
            if $0.family != $1.family { return $0.family == .ipv4 }
            return $0.ip < $1.ip
        }
    }

    public func address(for family: IPFamily) -> InterfaceAddress? {
        addresses.filter { $0.family == family }.sorted {
            if $0.name.hasPrefix("en") != $1.name.hasPrefix("en") { return $0.name.hasPrefix("en") }
            func scope(_ ip: String) -> Int {
                let ip = ip.lowercased()
                if ip.hasPrefix("fe80:") { return 2 }
                if ip.hasPrefix("fc") || ip.hasPrefix("fd") { return 1 }
                return 0
            }
            if family == .ipv6, scope($0.ip) != scope($1.ip) { return scope($0.ip) < scope($1.ip) }
            return ($0.name, $0.ip) < ($1.name, $1.ip)
        }.first
    }

    public static func configuredProxies(_ settings: [String: Any], activeInterfaces: Set<String>) -> [String] {
        func descriptions(_ dictionary: [String: Any]) -> [String] {
            func enabled(_ key: String) -> Bool { (dictionary[key] as? NSNumber)?.boolValue == true }
            var result: [String] = []
            for kind in ["HTTP", "HTTPS", "SOCKS"] where enabled(kind + "Enable") {
                let host = dictionary[kind + "Proxy"] as? String ?? "Address unavailable"
                let port = (dictionary[kind + "Port"] as? NSNumber)?.intValue
                let endpoint = host.contains(":") ? "[\(host)]" : host
                result.append(kind + " " + endpoint + (port.map { ":\($0)" } ?? ""))
            }
            if enabled("ProxyAutoConfigEnable") { result.append("PAC (automatic)") }
            if enabled("ProxyAutoDiscoveryEnable") { result.append("WPAD (discovery)") }
            return result
        }
        var result = descriptions(settings)
        if let scoped = settings["__SCOPED__"] as? [String: [String: Any]] {
            for name in activeInterfaces.sorted() { if let settings = scoped[name] { result += descriptions(settings) } }
        }
        var seen: Set<String> = []
        return result.filter { seen.insert($0).inserted }
    }
}

public enum IPFamily: String, CaseIterable, Sendable {
    case ipv4 = "IPv4"
    case ipv6 = "IPv6"

    public init?(address: String) {
        let ip = address.components(separatedBy: "%")[0]
        var ipv4 = in_addr(); var ipv6 = in6_addr()
        if inet_pton(AF_INET, ip, &ipv4) == 1 { self = .ipv4 }
        else if inet_pton(AF_INET6, ip, &ipv6) == 1 { self = .ipv6 }
        else { return nil }
    }
}

func validIP(_ string: String) -> Bool { IPFamily(address: string) != nil }
