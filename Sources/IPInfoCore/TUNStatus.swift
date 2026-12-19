import Foundation
import Darwin

public enum TUNStatus: String, Sendable {
    case on = "On"
    case notDetected = "Not detected"
    case unknown = "Unknown"

    static let targets = ["1.1.1.1", "8.8.8.8"]

    static func resolve(_ interfaces: [String?]) -> TUNStatus {
        if interfaces.contains(where: { $0?.hasPrefix("utun") == true }) { return .on }
        return !interfaces.isEmpty && interfaces.allSatisfy { $0 != nil } ? .notDetected : .unknown
    }

    static func current() -> TUNStatus { resolve(targets.map(routeInterface)) }

    private static func routeInterface(_ destination: String) -> String? {
        let fd = socket(PF_ROUTE, SOCK_RAW, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = UInt8(AF_INET)
        guard inet_pton(AF_INET, destination, &address.sin_addr) == 1 else { return nil }
        var interface = sockaddr_dl()
        interface.sdl_len = UInt8(MemoryLayout<sockaddr_dl>.size)
        interface.sdl_family = UInt8(AF_LINK)
        var header = rt_msghdr()
        header.rtm_msglen = UInt16(MemoryLayout<rt_msghdr>.size + MemoryLayout<sockaddr_in>.size + MemoryLayout<sockaddr_dl>.size)
        header.rtm_version = UInt8(RTM_VERSION)
        header.rtm_type = UInt8(RTM_GET)
        header.rtm_flags = RTF_UP | RTF_HOST
        header.rtm_addrs = RTA_DST | RTA_IFP
        header.rtm_pid = getpid()
        header.rtm_seq = Int32.random(in: 1...Int32.max)
        var request = withUnsafeBytes(of: &header) { Data($0) }
        withUnsafeBytes(of: &address) { request.append(contentsOf: $0) }
        withUnsafeBytes(of: &interface) { request.append(contentsOf: $0) }
        // RTM_GET only queries the local kernel; no route is added, changed or deleted.
        guard request.withUnsafeBytes({ Darwin.write(fd, $0.baseAddress, $0.count) }) == request.count else { return nil }
        let deadline = DispatchTime.now().uptimeNanoseconds + 200_000_000
        var response = [UInt8](repeating: 0, count: 4096)
        while DispatchTime.now().uptimeNanoseconds < deadline {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline else { break }
            let remaining = Int32(max(1, (deadline - now) / 1_000_000))
            var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&event, 1, remaining)
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0, event.revents & Int16(POLLIN) != 0 else { return nil }
            let count = response.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            guard count >= MemoryLayout<rt_msghdr>.size else { return nil }
            let reply = response.withUnsafeBytes { $0.loadUnaligned(as: rt_msghdr.self) }
            guard reply.rtm_seq == header.rtm_seq && reply.rtm_pid == header.rtm_pid else { continue }
            guard reply.rtm_version == UInt8(RTM_VERSION), reply.rtm_type == UInt8(RTM_GET),
                  reply.rtm_errno == 0, reply.rtm_index > 0, Int(reply.rtm_msglen) <= count else { return nil }
            var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
            guard if_indextoname(UInt32(reply.rtm_index), &name) != nil else { return nil }
            return String(cString: name)
        }
        return nil
    }
}
