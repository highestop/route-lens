import Foundation
import Combine

public enum AppTab: String, CaseIterable, Sendable {
    case localEnv
    case domainTrace

    public var title: String {
        switch self {
        case .localEnv: return L10n.t("Local Network")
        case .domainTrace: return L10n.t("Domain Trace")
        }
    }

    public var symbol: String {
        switch self {
        case .localEnv: return "network"
        case .domainTrace: return "point.3.connected.trianglepath.dotted"
        }
    }
}

public struct ExitSummary: Equatable, Sendable {
    public var modeLabel: String
    public var isSplit: Bool
    public var domesticIP: String?
    public var domesticDetail: String?
    public var globalIP: String?
    public var globalDetail: String?
    public var hasIntraGroupDivergence: Bool

    public init(
        modeLabel: String,
        isSplit: Bool,
        domesticIP: String? = nil,
        domesticDetail: String? = nil,
        globalIP: String? = nil,
        globalDetail: String? = nil,
        hasIntraGroupDivergence: Bool = false
    ) {
        self.modeLabel = modeLabel
        self.isSplit = isSplit
        self.domesticIP = domesticIP
        self.domesticDetail = domesticDetail
        self.globalIP = globalIP
        self.globalDetail = globalDetail
        self.hasIntraGroupDivergence = hasIntraGroupDivergence
    }
}

@MainActor
public final class AppModel: ObservableObject {
    @Published public var activeTab: AppTab = .localEnv

    // Feature 1: Local network & 6-source public IP exits
    @Published public private(set) var network = NetworkSnapshot()
    @Published public private(set) var publicIPs: [PublicIPSource: PublicIPInfo] = [:]
    @Published public private(set) var errors: [PublicIPSource: String] = [:]
    @Published public private(set) var refreshing = false
    @Published public private(set) var localEnv: LocalEnvReport?
    @Published public private(set) var localEnvError: String?
    @Published public var showAllHosts = false
    @Published public var showSourceDetails = false

    // Feature 2: Independent domain trace tool
    @Published public var domainQuery: String = ""
    @Published public private(set) var searchFocusToken: Int = 0
    @Published public var selectedTraceTarget: String?
    @Published public private(set) var traceReport: DomainTraceReport?
    @Published public private(set) var traceError: String?
    @Published public private(set) var tracing = false

    // Transient clipboard feedback toast (in-memory only)
    @Published public var copiedFeedback: String?

    private var started = false
    private var job: Task<Void, Never>?
    private var traceJob: Task<Void, Never>?

    private let snapshot: () -> NetworkSnapshot
    private let load: @Sendable (PublicIPSource) async throws -> PublicIPInfo
    private let loadLocalEnv: (@Sendable () async throws -> LocalEnvReport)?
    private let runTrace: @Sendable ([String]) async throws -> DomainTraceReport

    public init(
        snapshot: @escaping () -> NetworkSnapshot = NetworkSnapshot.current,
        load: @escaping @Sendable (PublicIPSource) async throws -> PublicIPInfo = { try await PublicIPService().measure($0) },
        loadLocalEnv: (@Sendable () async throws -> LocalEnvReport)? = { try await ToolRunner.runLocalEnv() },
        runTrace: @escaping @Sendable ([String]) async throws -> DomainTraceReport = { try await ToolRunner.runDomainTrace(targets: $0) }
    ) {
        self.snapshot = snapshot
        self.load = load
        self.loadLocalEnv = loadLocalEnv
        self.runTrace = runTrace
    }

    public var menuTitle: String {
        guard let ip = PublicIPSource.allCases.compactMap({ publicIPs[$0] }).first else {
            return refreshing ? "Checking exit…" : "RouteLens"
        }
        return ip.ip + (ip.countryCode.map { " · " + $0 } ?? "")
    }

    public var exitSummary: ExitSummary? {
        let domOrder: [PublicIPSource] = [.ipip, .upai]
        let glbOrder: [PublicIPSource] = [.ipinfo, .ipwhois, .ipify, .freeipapi]

        let domValues = domOrder.compactMap { publicIPs[$0] }
        let glbValues = glbOrder.compactMap { publicIPs[$0] }
        guard !domValues.isEmpty || !glbValues.isEmpty else { return nil }

        let domPrimary = domValues.first
        let glbPrimary = glbValues.first
        let domDistinct = Set(domValues.map(\.ip))
        let glbDistinct = Set(glbValues.map(\.ip))
        let divergence = domDistinct.count > 1 || glbDistinct.count > 1

        let isSplit: Bool
        let modeLabel: String
        if let d = domPrimary, let g = glbPrimary {
            isSplit = d.ip != g.ip
            modeLabel = isSplit ? L10n.t("Split Egress") : L10n.t("Unified Egress")
        } else if domPrimary != nil {
            isSplit = false
            modeLabel = L10n.t("Direct Exit Ready")
        } else {
            isSplit = false
            modeLabel = L10n.t("Global Exit Ready")
        }

        return ExitSummary(
            modeLabel: modeLabel,
            isSplit: isSplit,
            domesticIP: domPrimary?.ip,
            domesticDetail: domPrimary?.locationWithISP,
            globalIP: glbPrimary?.ip,
            globalDetail: glbPrimary?.locationWithISP,
            hasIntraGroupDivergence: divergence
        )
    }

    public func start() {
        guard !started else { return }
        started = true
        refresh()
    }

    public func refresh() {
        guard !refreshing else { return }
        network = snapshot()
        refreshing = true
        errors = [:]
        localEnvError = nil

        job = Task { [weak self, load, loadLocalEnv] in
            async let envResult: Result<LocalEnvReport, Error>? = {
                guard let loadLocalEnv else { return nil }
                do { return .success(try await loadLocalEnv()) }
                catch { return .failure(error) }
            }()

            await withTaskGroup(of: Measurement.self) { group in
                for source in PublicIPSource.allCases {
                    group.addTask {
                        do { return .success(source, try await load(source)) }
                        catch {
                            let message = (error as? URLError)?.code == .timedOut
                                ? "Timed out"
                                : ((error as? PublicIPError)?.errorDescription ?? "Unavailable")
                            return .failure(source, message)
                        }
                    }
                }
                for await result in group {
                    guard !Task.isCancelled else { continue }
                    switch result {
                    case let .success(source, value): self?.publicIPs[source] = value
                    case let .failure(source, message): self?.errors[source] = message
                    }
                }
            }

            if let outcome = await envResult, !Task.isCancelled {
                switch outcome {
                case let .success(report):
                    self?.localEnv = report
                    self?.localEnvError = nil
                case let .failure(err):
                    self?.localEnvError = err.localizedDescription
                }
            }

            self?.refreshing = false
        }
    }

    public func traceDomains(_ rawInput: String? = nil) {
        let query = (rawInput ?? domainQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        if let rawInput {
            domainQuery = rawInput
        }
        let targets = DomainTraceInputParser.parse(query)
        guard !targets.isEmpty else {
            traceError = L10n.t("Enter at least one domain or URL, e.g. example.com cdn.example.com")
            return
        }


        traceJob?.cancel()
        tracing = true
        traceError = nil

        traceJob = Task { [weak self, runTrace] in
            do {
                let report = try await runTrace(targets)
                guard !Task.isCancelled else { return }
                self?.traceReport = report
                self?.selectedTraceTarget = report.domains.first?.target
                self?.traceError = nil
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self?.traceError = error.localizedDescription
            }
            self?.tracing = false
        }
    }

    public func setCopiedFeedback(_ label: String) {
        copiedFeedback = label
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if self?.copiedFeedback == label {
                self?.copiedFeedback = nil
            }
        }
    }

    public func refreshAll() {
        refresh()
        if !DomainTraceInputParser.parse(domainQuery).isEmpty {
            traceDomains()
        } else if let existing = traceReport?.domains.map(\.target), !existing.isEmpty {
            traceDomains(existing.joined(separator: " "))
        }
    }

    public func requestSearchFocus() {
        searchFocusToken &+= 1
    }

    public func cancelTrace() {
        traceJob?.cancel()
        tracing = false
    }

    public func cancel() {
        job?.cancel()
        traceJob?.cancel()
    }
}

private enum Measurement: Sendable {
    case success(PublicIPSource, PublicIPInfo)
    case failure(PublicIPSource, String)
}
