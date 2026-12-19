import Foundation
import Testing
import AppKit
import SwiftUI
@testable import IPInfo
@testable import IPInfoCore

private struct Fixture {
    var data: [String: Any]
    init(_ id: String) throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/cases.json")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        data = (root["cases"] as! [[String: Any]]).first { $0["caseId"] as? String == id }!["data"] as! [String: Any]
    }
    func json(_ key: String) throws -> Data { try JSONSerialization.data(withJSONObject: data[key]!) }
    func string(_ key: String) -> String { data[key] as! String }
}

private struct SourceFixture: Sendable {
    var source: PublicIPSource
    var name: String
    var url: String
    var ip: String
    var location: String
    var response: Data
}
private func providers(_ caseId: String = "EXIT-001") throws -> [SourceFixture] {
    try (Fixture(caseId).data["providers"] as! [[String: Any]]).map {
        SourceFixture(source: PublicIPSource(rawValue: $0["id"] as! String)!, name: $0["name"] as! String,
                      url: $0["url"] as! String, ip: $0["ip"] as! String, location: $0["location"] as! String,
                      response: try JSONSerialization.data(withJSONObject: $0["response"]!))
    }
}
private func addresses(_ f: Fixture) -> [InterfaceAddress] {
    (f.data["interfaces"] as! [[String: Any]]).map {
        InterfaceAddress(name: $0["name"] as! String, ip: $0["ip"] as! String, active: $0["active"] as! Bool)
    }
}

@Test("EXIT-001 Decode each source's own IPv4 and geographic fields")
func decodeExit() throws {
    for row in try providers() {
        let value = try PublicIPInfo.decode(row.response, source: row.source)
        #expect(value.ip == row.ip && value.location == row.location)
    }
}

@Test("EXIT-002 Reject malformed, API-error and IPv6-only source results")
func rejectExit() throws {
    for row in try Fixture("EXIT-002").data["responses"] as! [[String: String]] {
        let source = PublicIPSource(rawValue: row["source"]!)!
        #expect(throws: (any Error).self) { try PublicIPInfo.decode(Data(row["text"]!.utf8), source: source) }
    }
}

@Test("EXIT-003 Query the exact source URLs and bind optional location to its echoed IP")
func measureSources() async throws {
    let f = try Fixture("EXIT-003"); let rows = try providers(f.string("sourceCase")); let metadata = try f.json("metadata")
    #expect(PublicIPSource.allCases == rows.map(\.source))
    for row in rows {
        let calls = Calls()
        let value = try await PublicIPService { url in
            await calls.record(url.absoluteString)
            if url.absoluteString == row.url { return IPReply(data: row.response) }
            if row.source == .ipify && url.absoluteString == "https://ipwho.is/" + row.ip { return IPReply(data: metadata) }
            throw PublicIPError.unavailable
        }.measure(row.source)
        #expect(row.source.name == row.name && row.source.url.absoluteString == row.url)
        #expect(value.ip == row.ip)
        #expect(value.location == (row.source == .ipify ? rows[0].location : row.location))
        let expected = row.source == .ipify ? [row.url, "https://ipwho.is/" + row.ip] : [row.url]
        #expect(await calls.values == expected)
        for url in expected { #expect(row.source.requestDetails(for: value).contains(url)) }
        let labels = f.data["helpLabels"] as! [String: String]
        #expect(row.source.requestDetails(for: value).contains(labels["request"]!))
        #expect(row.source.requestDetails(for: value).contains(labels["open"]!))
        if row.source == .ipify { #expect(row.source.requestDetails(for: value).contains(labels["location"]!)) }
    }
}

@Test("EXIT-004 Keep ipify's IP on lookup failure and never substitute a denied source")
func metadataFailure() async throws {
    let f = try Fixture("EXIT-004"); let rows = try providers(f.string("sourceCase"))
    let echo = rows.first { $0.source == .ipify }!; let mismatch = try f.json("mismatch")
    for failure in 0..<4 {
        let value = try await PublicIPService { url in
            if url.absoluteString == echo.url { return IPReply(data: echo.response, usedProxy: true) }
            switch failure {
            case 0: throw URLError(.cannotConnectToHost)
            case 1: return IPReply(data: mismatch, status: 429)
            case 2: return IPReply(data: Data("not-json".utf8))
            default: return IPReply(data: mismatch)
            }
        }.measure(.ipify)
        #expect(value.ip == echo.ip && value.usedProxy == true && value.location.isEmpty)
    }
    for row in rows {
        for status in f.data["httpStatuses"] as! [Int] {
            let calls = Calls()
            do {
                _ = try await PublicIPService { url in
                    await calls.record(url.absoluteString)
                    return IPReply(data: row.response, status: status)
                }.measure(row.source)
                Issue.record("Expected the source to reject the HTTP status")
            } catch {
                let labels = f.data["httpErrorLabels"] as! [String: String]
                #expect((error as? PublicIPError)?.errorDescription == labels[String(status)])
            }
            #expect(await calls.values == [row.url])
        }
    }
}

@Test("LAN-001 Keep active LAN IPv4/IPv6 and scoped link-local addresses")
func localAddresses() throws {
    let f = try Fixture("LAN-001")
    let rows = NetworkSnapshot.lanAddresses(addresses(f)).map { $0.name + "=" + $0.ip }
    #expect(rows == f.data["expected"] as! [String])
    #expect(NetworkSnapshot.lanAddresses([]).isEmpty)
}

@Test("LAN-002 Choose two local family rows with useful IPv6 scope priority")
func representativeAddresses() throws {
    let f = try Fixture("LAN-002"); let entries = NetworkSnapshot.lanAddresses(addresses(try Fixture(f.string("lanCase"))))
    let snapshot = NetworkSnapshot(addresses: entries)
    #expect(snapshot.address(for: .ipv4)?.ip == f.string("ipv4"))
    #expect(snapshot.address(for: .ipv4)?.displayIP == f.string("ipv4"))
    #expect(snapshot.address(for: .ipv6)?.displayIP == f.string("ipv6"))
    #expect(snapshot.address(for: .ipv6)?.ip == f.string("ipv6"))
    let local = NetworkSnapshot(addresses: entries.filter { [f.string("uniqueLocal"), f.string("linkLocal")].contains($0.ip) })
    #expect(local.address(for: .ipv6)?.ip == f.string("uniqueLocal"))
    let link = NetworkSnapshot(addresses: entries.filter { $0.ip == f.string("linkLocal") })
    #expect(link.address(for: .ipv6)?.ip == f.string("linkLocal"))
    #expect(link.address(for: .ipv6)?.displayIP == f.string("linkLocalDisplay"))
    #expect(NetworkSnapshot().address(for: .ipv4) == nil && NetworkSnapshot().address(for: .ipv6) == nil)
}

@Test("PROXY-001 Read active proxy settings without exposing PAC secrets")
func configuredProxies() throws {
    let f = try Fixture("PROXY-001")
    #expect(NetworkSnapshot.configuredProxies(f.data["settings"] as! [String: Any], activeInterfaces: Set(f.data["active"] as! [String])) == f.data["expected"] as! [String])
    #expect(NetworkSnapshot.configuredProxies([:], activeInterfaces: []).isEmpty)
}

@Test("PROXY-002 Attribute proxy evidence to the source echo rather than the location lookup")
func requestProxyEvidence() async throws {
    let f = try Fixture("PROXY-002"); let echo = try providers(f.string("sourceCase")).first { $0.source == .ipify }!
    let metadata = try Fixture("EXIT-003").json("metadata")
    for observation in f.data["observations"] as! [Any] {
        let used = observation as? Bool
        let value = try await PublicIPService { url in
            IPReply(data: url.absoluteString == echo.url ? echo.response : metadata,
                    usedProxy: url.absoluteString == echo.url ? used : !(used ?? false))
        }.measure(.ipify)
        #expect(value.usedProxy == used && !value.location.isEmpty)
    }
}

@Test("PROXY-003 Recognize cores without mistaking GUI helpers for running proxies")
func recognizeProxyCores() throws {
    let f = try Fixture("PROXY-003")
    #expect(ProxyCores.recognized(f.data["names"] as! [String]) == f.data["expected"] as! [String])
}

@Test("PROXY-004 Show core names or blank independently of system proxy configuration")
func proxyStatusSemantics() throws {
    let f = try Fixture("PROXY-004")
    for row in f.data["scenarios"] as! [[String: Any]] {
        let snapshot = NetworkSnapshot(proxies: row["proxies"] as? [String], proxyCores: row["cores"] as? [String])
        #expect(snapshot.proxyCoreDescription == row["coreLabel"] as! String && snapshot.systemProxyStatus == row["systemStatus"] as! String)
    }
    for row in f.data["proxyLabels"] as! [[String: Any]] {
        #expect(PublicIPInfo(ip: "", usedProxy: row["used"] as? Bool).proxyDescription == row["label"] as! String)
    }
}

@Test("PROXY-005 Derive TUN state from resolved routes without guessing from interface presence")
func tunRouteStatus() throws {
    let f = try Fixture("PROXY-005")
    #expect(TUNStatus.targets == f.data["targets"] as! [String])
    for row in f.data["scenarios"] as! [[String: Any]] {
        let interfaces = (row["interfaces"] as! [Any]).map { $0 as? String }
        #expect(TUNStatus.resolve(interfaces).rawValue == row["status"] as! String)
    }
}

private actor Calls {
    var values: [String] = []
    var counts: [PublicIPSource: Int] = [:]
    func record(_ value: String) { values.append(value) }
    func next(_ source: PublicIPSource) -> Int { counts[source, default: 0] += 1; return counts[source]! }
}
private actor SourceGate {
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?
    func wait() async { if !released { await withCheckedContinuation { continuation = $0 } } }
    func release() { released = true; continuation?.resume(); continuation = nil }
}
@MainActor private func waitForRefresh(_ model: AppModel) async throws {
    for _ in 0..<500 {
        if !model.refreshing { return }
        try await Task.sleep(for: .milliseconds(2))
    }
    throw PublicIPError.unavailable
}

@Test("RUN-001 Start once and suppress overlapping six-source refreshes")
@MainActor func launchAndRefresh() async throws {
    let f = try Fixture("RUN-001"); let rows = try providers(f.string("sourceCase")); let calls = Calls()
    var snapshots = 0
    let model = AppModel(snapshot: {
        snapshots += 1
        return NetworkSnapshot(addresses: [InterfaceAddress(name: "en0", ip: f.string("localIP"))])
    }, load: { source in
        _ = await calls.next(source); try await Task.sleep(for: .milliseconds(30))
        return PublicIPInfo(ip: rows.first { $0.source == source }!.ip)
    })
    model.start(); model.start(); model.refresh(); try await waitForRefresh(model)
    model.refresh(); try await waitForRefresh(model)
    for source in PublicIPSource.allCases { #expect(await calls.counts[source] == f.data["calls"] as? Int) }
    #expect(snapshots == f.data["calls"] as! Int && model.errors.isEmpty && model.publicIPs.count == rows.count)
    #expect(model.menuTitle == rows[0].ip)
}

@Test("RUN-002 Keep a failed source dated while updating other sources and local data")
@MainActor func failedRefresh() async throws {
    let f = try Fixture("RUN-002"); let rows = try providers(f.string("sourceCase")); let calls = Calls()
    let failed = PublicIPSource(rawValue: f.string("failedSource"))!; let updated = f.string("newExit")
    var snapshots = 0
    let model = AppModel(snapshot: {
        snapshots += 1
        return NetworkSnapshot(addresses: [InterfaceAddress(name: "en0", ip: f.string(snapshots == 1 ? "oldLocalIP" : "newLocalIP"))])
    }, load: { source in
        let run = await calls.next(source)
        if source == failed && run == 2 { throw URLError(.timedOut) }
        return PublicIPInfo(ip: run == 1 ? rows.first { $0.source == source }!.ip : updated)
    })
    model.start(); try await waitForRefresh(model); let previous = model.publicIPs[failed]
    model.refresh(); try await waitForRefresh(model)
    #expect(model.publicIPs[failed] == previous && Set(model.errors.keys) == [failed])
    #expect(model.errors[failed] == f.string("timeoutLabel"))
    for source in PublicIPSource.allCases where source != failed { #expect(model.publicIPs[source]?.ip == updated) }
    #expect(model.network.addresses.map(\.ip) == [f.string("newLocalIP")])
    model.refresh(); try await waitForRefresh(model)
    #expect(model.errors.isEmpty && model.publicIPs[failed]?.ip == updated)
}

@Test("RUN-003 Publish independent successes before a slow source and recover failures")
@MainActor func partialSources() async throws {
    let f = try Fixture("RUN-003"); let rows = try providers(f.string("sourceCase"))
    let slow = PublicIPSource(rawValue: f.string("slowSource"))!
    for names in f.data["available"] as! [[String]] {
        let available = Set(names.map { PublicIPSource(rawValue: $0)! }); let calls = Calls(); let gate = SourceGate()
        let model = AppModel(snapshot: { NetworkSnapshot() }, load: { source in
            if source == slow && available == [.ipwhois] { await gate.wait() }
            if await calls.next(source) == 1 && !available.contains(source) { throw PublicIPError.unavailable }
            return PublicIPInfo(ip: rows.first { $0.source == source }!.ip)
        })
        model.start()
        if available == [.ipwhois] {
            for _ in 0..<500 {
                if model.publicIPs[.ipwhois] != nil { break }
                try await Task.sleep(for: .milliseconds(2))
            }
            #expect(model.refreshing && model.publicIPs[.ipwhois] != nil)
        }
        await gate.release(); try await waitForRefresh(model)
        #expect(Set(model.publicIPs.keys) == available && Set(model.errors.keys) == Set(PublicIPSource.allCases).subtracting(available))
        #expect(model.menuTitle == (rows.first { available.contains($0.source) }?.ip ?? "RouteLens"))
        model.refresh(); try await waitForRefresh(model)
        #expect(model.errors.isEmpty && model.publicIPs.count == rows.count && model.menuTitle == rows[0].ip)
    }
}

@Test("UI-002 Fit complete content without scrolling and use circular native header icons")
@MainActor func panelHasVisibleContent() async throws {
    _ = NSApplication.shared
    let f = try Fixture("UI-002"); let rows = try providers(f.string("sourceCase"))
    let entries = NetworkSnapshot.lanAddresses(addresses(try Fixture(f.string("lanCase"))))
    let proxy = (try Fixture(f.string("proxyCase")).data["scenarios"] as! [[String: Any]])[0]
    var heights: [String: CGFloat] = [:]
    func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    func makeModel(_ state: String) -> AppModel {
        let calls = Calls()
        return AppModel(snapshot: {
            NetworkSnapshot(addresses: entries, proxies: proxy["proxies"] as? [String],
                            tunStatus: TUNStatus(rawValue: proxy["tunStatus"] as! String)!, proxyCores: proxy["cores"] as? [String])
        }, load: { source in
            let attempt = await calls.next(source)
            if state == "failed" || (state == "stale" && attempt == 2) { throw URLError(.notConnectedToInternet) }
            return try PublicIPInfo.decode(rows.first { $0.source == source }!.response, source: source)
        }, loadLocalEnv: nil)
    }
    for state in f.data["states"] as! [String] {
        let model = makeModel(state)
        if state != "initial" { model.start(); try await waitForRefresh(model) }
        if state == "stale" { model.refresh(); try await waitForRefresh(model) }
        for appearance in f.data["appearances"] as! [String] {
            let host = NSHostingController(rootView: NetworkPanel(model: model)
                .environment(\.colorScheme, appearance == "dark" ? .dark : .light))
            host.sizingOptions = [.preferredContentSize]
            let width = CGFloat(f.data["width"] as! Int)
            let size = host.sizeThatFits(in: CGSize(width: width, height: 0))
            print("UI-002 \(state) \(appearance) native minimum size: \(size.width) x \(size.height)")
            #expect(abs(size.width - width) < 1)
            #expect(size.height >= CGFloat(f.data["minimumHeight"] as! Int))
            if state == "completed" {
                #expect(size.height <= CGFloat(f.data["maximumCompletedHeight"] as! Int))
            }
            let generous = host.sizeThatFits(in: CGSize(width: width, height: 10000))
            #expect(abs(size.height - generous.height) < 1)
            heights[state + "-" + appearance] = size.height
            host.view.frame = NSRect(origin: .zero, size: size)
            host.view.layoutSubtreeIfNeeded()
            let views = descendants(host.view)
            let segmentedControls = views.compactMap { $0 as? NSSegmentedControl }
            #expect(segmentedControls.count >= 1)

            let side = CGFloat(f.data["buttonSide"] as! Int)
            let refreshHost = NSHostingController(rootView: HeaderIconButton(title: "刷新", symbol: "arrow.clockwise", shortcut: "r", action: {})
                .environment(\.colorScheme, appearance == "dark" ? .dark : .light))
            let refreshSize = refreshHost.sizeThatFits(in: CGSize(width: 100, height: 100))
            let quitHost = NSHostingController(rootView: HeaderIconButton(title: "退出", symbol: "power", shortcut: "q", action: {})
                .environment(\.colorScheme, appearance == "dark" ? .dark : .light))
            let quitSize = quitHost.sizeThatFits(in: CGSize(width: 100, height: 100))
            print("UI-002 native Liquid Glass header buttons: refresh=\(refreshSize) quit=\(quitSize)")
            #expect(abs(refreshSize.width - side) < 1 && abs(refreshSize.height - side) < 1)
            #expect(abs(quitSize.width - side) < 1 && abs(quitSize.height - side) < 1)

            let renderer = ImageRenderer(content: NetworkPanel(model: model)
                .environment(\.colorScheme, appearance == "dark" ? .dark : .light))
            renderer.proposedSize = ProposedViewSize(width: width, height: size.height)
            let imageData = try #require(renderer.nsImage?.tiffRepresentation)
            let bitmap = try #require(NSBitmapImageRep(data: imageData))
            let inset = try #require(bitmap.colorAt(x: 2, y: 2)?.usingColorSpace(.deviceRGB))
            print("UI-002 \(state) \(appearance) inset RGBA: \(inset.redComponent), \(inset.greenComponent), \(inset.blueComponent), \(inset.alphaComponent)")
            // Both Light and Dark modes paint the opaque window background so window captures keep it.
            #expect(inset.alphaComponent > 0.999)
        }
    }
    let tabModel = makeModel("completed")
    tabModel.start(); try await waitForRefresh(tabModel)
    tabModel.activeTab = .domainTrace
    let tabHost = NSHostingController(rootView: NetworkPanel(model: tabModel))
    tabHost.sizingOptions = [.preferredContentSize]
    let tabSize = tabHost.sizeThatFits(in: NSSize(width: NetworkPanel.width, height: 0))
    print("UI-002 domainTrace empty native size: \(tabSize.width) x \(tabSize.height)")
    #expect(abs(tabSize.width - NetworkPanel.width) < 1)
    #expect(tabSize.height >= CGFloat(f.data["emptyTabMinimumHeight"] as! Int))
    #expect(tabSize.height <= CGFloat(f.data["emptyTabMaximumHeight"] as! Int))
    tabHost.view.frame = NSRect(origin: .zero, size: tabSize)
    tabHost.view.layoutSubtreeIfNeeded()
    let searchFields = descendants(tabHost.view).compactMap { $0 as? NSSearchField }
    #expect(searchFields.count >= 1)
}


@MainActor
@Test("RUN-004 Decode LocalEnvReport, ISP fields, and split vs unified exit summary")
func localEnvAndSplitExitSummary() async throws {
    let f = try Fixture("RUN-004")
    let domIP = f.string("domesticIP")
    let glbIP = f.string("globalIP")

    let envJSON = """
    {
      "lan": {"interface": "en1", "ip": "192.168.1.20", "cidr": "192.168.1.20/24", "ipv6": "fe80::1", "ipv6_scoped": "fe80::1%en1", "gateway": "192.168.1.1", "mac": "aa:bb:cc:dd:ee:ff"},
      "dns": {"primary": {"id": 1, "nameservers": ["192.168.1.53"], "search_domains": ["example.internal"], "domain": "", "if_index": "19 (en1)"}, "resolvers": []},
      "proxy": {"http_enabled": false, "http": "", "https_enabled": false, "https": "", "socks_enabled": false, "socks": "", "pac_enabled": false, "pac_url": "", "env_proxies": {}},
      "hosts_custom": [{"ip": "127.0.0.1", "host": "local.test"}],
      "tuns": [{"interface": "utun4", "ips": ["198.18.0.1"], "is_fake_ip_tun": true, "route_count": 34, "captures_public": true, "policy_summary": "Captures all public traffic", "owner_summary": "ExampleProxy.app | Core: mihomo"}],
      "security_and_apps": [{"kernel": "ExampleVPN", "app": "ExampleVPN.app"}]
    }
    """
    let decodedEnv = try JSONDecoder().decode(LocalEnvReport.self, from: Data(envJSON.utf8))
    #expect(decodedEnv.lan.gateway == "192.168.1.1")
    #expect(decodedEnv.tuns.first?.interface == "utun4")
    #expect(decodedEnv.hostsCustom.count == 1)

    let model = AppModel(
        snapshot: { NetworkSnapshot() },
        load: { source in
            if source.group == .domestic {
                return PublicIPInfo(ip: domIP, location: "Example Country · Example City", isp: "Example ISP")
            }
            return PublicIPInfo(ip: glbIP, location: "US · Example City", isp: "AS64500 Example Transit")
        },
        loadLocalEnv: { decodedEnv }
    )
    model.start()
    try await waitForRefresh(model)
    #expect(model.localEnv == decodedEnv)
    let summary = try #require(model.exitSummary)
    #expect(summary.isSplit == true)
    #expect(summary.domesticIP == domIP)
    #expect(summary.globalIP == glbIP)
}

@MainActor
@Test("RUN-005 Parse domain targets and run Domain Trace independently from Feature 1")
func domainTraceIndependentFlow() async throws {
    let f = try Fixture("RUN-005")
    let parsed = DomainTraceInputParser.parse(f.string("rawInput"))
    #expect(parsed == ["example.com", "api.example.com", "cdn.example.com"])

    let reportJSON = """
    {
      "domains": [
        {
          "target": "example.com",
          "host": "example.com",
          "url": "https://example.com/",
          "connected_ip": "203.0.113.50",
          "connected_ip_type": "public",
          "is_private_target": false,
          "public_dns": "203.0.113.50",
          "local_dns": "203.0.113.50",
          "proxy_tun": "utun4 DIRECT",
          "route_hops": "utun4 -> 203.0.113.50",
          "egress": "203.0.113.10",
          "latency": "Ping 12ms",
          "cdn_origin": "openresty + OSS",
          "tls": "DigiCert"
        }
      ],
      "markdown": "| 维度 | example.com |",
      "mermaid": "flowchart LR",
      "cross_space_note": "cross space"
    }
    """
    let decodedReport = try JSONDecoder().decode(DomainTraceReport.self, from: Data(reportJSON.utf8))
    #expect(decodedReport.domains.first?.breakdownRows.count == 8)

    let model = AppModel(
        snapshot: { NetworkSnapshot() },
        load: { _ in throw PublicIPError.unavailable },
        loadLocalEnv: nil,
        runTrace: { targets in
            #expect(targets == ["example.com", "api.example.com", "cdn.example.com"])
            return decodedReport
        }
    )
    model.domainQuery = f.string("rawInput")
    model.traceDomains()
    for _ in 0..<200 where model.tracing {
        try await Task.sleep(nanoseconds: 10_000_000)
    }
    #expect(model.traceReport == decodedReport)
    #expect(model.selectedTraceTarget == "example.com")
    #expect(model.traceError == nil)
}

@Test("ToolRunner places -- separator before user targets")
func toolRunnerArgumentSeparation() {
    let normal = ToolRunner.buildDomainTraceArguments(targets: ["example.com", "-h", "--no-doh"], skipTrace: false)
    #expect(normal == ["--json", "--", "example.com", "-h", "--no-doh"])

    let skipped = ToolRunner.buildDomainTraceArguments(targets: ["-v"], skipTrace: true)
    #expect(skipped == ["--json", "--no-trace", "--", "-v"])
}
