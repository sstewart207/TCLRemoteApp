import Foundation

enum TVControl {
    struct TVControlError: LocalizedError {
        var errorDescription: String?
    }

    struct TVOpResult: Decodable, Hashable {
        let ok: Bool
        let state: String?
        let host: String?
        let port: Int?
    }

    private static func scriptURL() throws -> URL {
        guard let url = Bundle.main.url(forResource: "tvctl", withExtension: "py") else {
            throw TVControlError(errorDescription: "Missing tvctl.py in app resources.")
        }
        return url
    }

    private static func pythonExecutableURL() -> URL {
        return URL(fileURLWithPath: "/usr/bin/python3")
    }

    private static func runJSONSync(args: [String], processTimeoutSeconds: TimeInterval) throws -> Data {
        let script = try scriptURL()

        let process = Process()
        process.executableURL = pythonExecutableURL()
        // Silence warnings (urllib3 NotOpenSSLWarning, etc).
        process.arguments = ["-W", "ignore", script.path] + args

        var env = ProcessInfo.processInfo.environment
        env["PYTHONWARNINGS"] = "ignore"
        env["PYTHONNOUSERSITE"] = "1"
        if let libs = Bundle.main.resourceURL?.appendingPathComponent("python/site-packages"), FileManager.default.fileExists(atPath: libs.path) {
            let existing = env["PYTHONPATH"] ?? ""
            env["PYTHONPATH"] = existing.isEmpty ? libs.path : "\(libs.path):\(existing)"
        }
        // Avoid writing __pycache__ into the app bundle.
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        process.environment = env

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        let sema = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            sema.signal()
        }

        try process.run()

        if sema.wait(timeout: .now() + processTimeoutSeconds) == .timedOut {
            process.terminate()
            _ = sema.wait(timeout: .now() + 1.0)
            throw TVControlError(errorDescription: "tvctl timed out after \(Int(processTimeoutSeconds))s.")
        }

        let outData = stdout.fileHandleForReading.readDataToEndOfFile()
        let errData = stderr.fileHandleForReading.readDataToEndOfFile()

        guard process.terminationStatus == 0 else {
            let err = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw TVControlError(errorDescription: err?.isEmpty == false ? err : "tvctl failed (exit \(process.terminationStatus)).")
        }

        return outData
    }

    private static func runJSON(args: [String], opTimeoutSeconds: TimeInterval) async throws -> Data {
        // pychromecast discovery/connect regularly exceeds the requested op timeout due to python startup
        // and zeroconf discovery overhead; keep the process timeout comfortably above it.
        let processTimeoutSeconds = max(8.0, opTimeoutSeconds + 8.0)
        return try await Task.detached(priority: .userInitiated) {
            try runJSONSync(args: args, processTimeoutSeconds: processTimeoutSeconds)
        }.value
    }

    static func listDevices(timeoutSeconds: TimeInterval) async throws -> [TVDevice] {
        let data = try await runJSON(args: ["list", "--timeout", String(timeoutSeconds)], opTimeoutSeconds: timeoutSeconds)
        let decoder = JSONDecoder()
        return try decoder.decode([TVDevice].self, from: data)
    }

    static func status(host: String, timeoutSeconds: TimeInterval) async throws -> TVStatus {
        let data = try await runJSON(args: ["status", "--host", host, "--timeout", String(timeoutSeconds)], opTimeoutSeconds: timeoutSeconds)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(TVStatus.self, from: data)
    }

    static func setVolume(host: String, percent: Double, timeoutSeconds: TimeInterval) async throws -> TVStatus {
        let clamped = max(0, min(100, percent))
        let data = try await runJSON(args: ["set-volume", "--host", host, "--percent", String(clamped), "--timeout", String(timeoutSeconds)], opTimeoutSeconds: timeoutSeconds)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(TVStatus.self, from: data)
    }

    static func setMute(host: String, muted: Bool, timeoutSeconds: TimeInterval) async throws -> TVStatus {
        let data = try await runJSON(args: ["set-mute", "--host", host, "--muted", muted ? "true" : "false", "--timeout", String(timeoutSeconds)], opTimeoutSeconds: timeoutSeconds)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(TVStatus.self, from: data)
    }

    static func setPower(host: String, state: String, timeoutSeconds: TimeInterval) async throws -> TVOpResult {
        let data = try await runJSON(args: ["power", "--host", host, "--state", state, "--timeout", String(timeoutSeconds)], opTimeoutSeconds: timeoutSeconds)
        let decoder = JSONDecoder()
        return try decoder.decode(TVOpResult.self, from: data)
    }
}
