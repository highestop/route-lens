import Foundation

public enum ToolRunnerError: LocalizedError, Sendable {
    case toolNotFound(String)
    case executionFailed(String)
    case decodeFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .toolNotFound(name):
            return L10n.f("Built-in tool script not found: %@", name)
        case let .executionFailed(msg):
            return msg.isEmpty ? L10n.t("Tool execution failed") : msg
        case let .decodeFailed(msg):
            return L10n.f("Failed to decode tool output: %@", msg)
        }
    }
}

public enum ToolRunner {
    /// Locate a bundled or SwiftPM-local CLI tool script (`net-env` / `trace-domain`).
    public static func resolveToolURL(named name: String, bundle: Bundle = .main) -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let resURL = bundle.resourceURL {
            let bundled = resURL.appendingPathComponent("tools").appendingPathComponent(name)
            if fm.fileExists(atPath: bundled.path) {
                return bundled
            }
            // When running from an .app bundle, never fall back to external working directories.
            if bundle.bundleURL.pathExtension == "app" {
                return nil
            }
            candidates.append(bundled)
        }

        // Walk up from executable path for local `swift run` / `swift test` checkouts.
        if let execURL = bundle.executableURL {
            var dir = execURL.deletingLastPathComponent()
            for _ in 0..<5 {
                let packageManifest = dir.appendingPathComponent("Package.swift")
                if fm.fileExists(atPath: packageManifest.path) {
                    candidates.append(dir.appendingPathComponent("tools").appendingPathComponent(name))
                    break
                }
                dir = dir.deletingLastPathComponent()
            }
        }

        for url in candidates where fm.fileExists(atPath: url.path) {
            return url
        }
        return nil
    }

    public static func buildDomainTraceArguments(targets: [String], skipTrace: Bool = false) -> [String] {
        var args = ["--json"]
        if skipTrace {
            args.append("--no-trace")
        }
        args.append("--")
        args.append(contentsOf: targets)
        return args
    }

    public static func runLocalEnv() async throws -> LocalEnvReport {
        let data = try await executeTool(named: "net-env", arguments: ["--no-egress", "--json"])
        do {
            return try JSONDecoder().decode(LocalEnvReport.self, from: data)
        } catch {
            throw ToolRunnerError.decodeFailed(error.localizedDescription)
        }
    }

    public static func runDomainTrace(targets: [String], skipTrace: Bool = false) async throws -> DomainTraceReport {
        let args = buildDomainTraceArguments(targets: targets, skipTrace: skipTrace)
        let data = try await executeTool(named: "trace-domain", arguments: args)
        do {
            return try JSONDecoder().decode(DomainTraceReport.self, from: data)
        } catch {
            throw ToolRunnerError.decodeFailed(error.localizedDescription)
        }
    }

    public static func executeTool(named name: String, arguments: [String]) async throws -> Data {
        guard let toolURL = resolveToolURL(named: name) else {
            throw ToolRunnerError.toolNotFound(name)
        }
        try Task.checkCancellation()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [toolURL.path] + arguments

        var env = ProcessInfo.processInfo.environment
        let defaultPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        if let existing = env["PATH"], !existing.isEmpty {
            env["PATH"] = existing + ":" + defaultPath
        } else {
            env["PATH"] = defaultPath
        }
        env["PYTHONIOENCODING"] = "utf-8"
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        try process.run()
                        // Drain both pipes before waitUntilExit to avoid pipe buffer deadlocks.
                        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                        process.waitUntilExit()

                        if process.terminationReason == .uncaughtSignal && Task.isCancelled {
                            continuation.resume(throwing: CancellationError())
                            return
                        }
                        if process.terminationStatus != 0 {
                            let errText = String(data: errData, encoding: .utf8)?
                                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            continuation.resume(throwing: ToolRunnerError.executionFailed(errText))
                            return
                        }
                        continuation.resume(returning: outData)
                    } catch {
                        continuation.resume(throwing: ToolRunnerError.executionFailed(error.localizedDescription))
                    }
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }
}
