import Foundation
import Darwin

enum ProxyCores {
    static func recognized(_ names: [String]) -> [String] {
        let known = ["mihomo": "Mihomo", "clash": "Clash", "clash-meta": "Clash Meta",
                     "clash-premium": "Clash Premium", "sing-box": "sing-box", "xray": "Xray",
                     "v2ray": "V2Ray", "ss-local": "Shadowsocks"]
        return Set(names.compactMap { known[$0.lowercased()] }).sorted()
    }

    static func current() -> [String]? {
        // Read kernel names rather than protected per-process details, including root-owned cores.
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        for _ in 0..<2 {
            var size = 0
            guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0 else { return nil }
            var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 32)
            var bytes = processes.count * MemoryLayout<kinfo_proc>.stride
            let result = processes.withUnsafeMutableBytes {
                sysctl(&mib, UInt32(mib.count), $0.baseAddress, &bytes, nil, 0)
            }
            if result == 0 {
                let names = processes.prefix(bytes / MemoryLayout<kinfo_proc>.stride).compactMap { process -> String? in
                    guard process.kp_proc.p_pid > 0, Int32(process.kp_proc.p_stat) != SZOMB else { return nil }
                    return withUnsafeBytes(of: process.kp_proc.p_comm) {
                        String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
                    }
                }
                return recognized(names)
            }
            if errno != ENOMEM { return nil }
        }
        return nil
    }
}
