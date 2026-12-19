import Foundation

public enum ToolRunnerError: LocalizedError, Sendable {
    case toolNotFound(String)
    case executionFailed(String)
    case decodeFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .toolNotFound(name):
            return "未找到内置脚本工具：\(name)"
        case let .executionFailed(msg):
            return msg.isEmpty ? "脚本执行失败" : msg
        case let .decodeFailed(msg):
            return "解析工具输出失败：\(msg)"
        }
    }
}

public enum ToolRunner {
    /// Locate a bundled or repo-local CLI tool script (`net-env` / `trace-domain`).
    public static func resolveToolURL(named name: String, bundle: Bundle = .main) -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let resURL = bundle.resourceURL {
            candidates.append(resURL.appendingPathComponent("tools").appendingPathComponent(name))
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        candidates.append(cwd.appendingPathComponent("tools").appendingPathComponent(name))

        // Walk up from executable path (useful for `swift run` / `.build/debug/IPInfo`)
        if let execURL = bundle.executableURL {
            var dir = execURL.deletingLastPathComponent()
            for _ in 0..<5 {
                candidates.append(dir.appendingPathComponent("tools").appendingPathComponent(name))
                dir = dir.deletingLastPathComponent()
            }
        }

        // Fallback to user Workspace location
        let home = fm.homeDirectoryForCurrentUser
        candidates.append(home.appendingPathComponent("Workspace/route-lens/tools").appendingPathComponent(name))

        for url in candidates where fm.fileExists(atPath: url.path) {
            return url
        }
        return nil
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
        var args = targets + ["--json"]
        if skipTrace {
            args.append("--no-trace")
        }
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
