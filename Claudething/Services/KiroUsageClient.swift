import Foundation
import os

private let kiroLogger = Logger(
    subsystem: "com.swissunixsupport.claudething",
    category: "kiro-acp"
)

enum KiroUsageClientError: Error, Equatable, LocalizedError {
    case notInstalled
    case signedOut
    case requestTimedOut
    case serverStopped
    case serverError(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notInstalled: "Install the Kiro CLI to see Kiro usage."
        case .signedOut: "Sign in to Kiro CLI to see usage."
        case .requestTimedOut: "Kiro did not return usage in time."
        case .serverStopped: "The Kiro usage service stopped unexpectedly."
        case .serverError(let message): message
        case .invalidResponse: "Kiro returned an unsupported usage response."
        }
    }
}

/// Persistent JSON-RPC client for `kiro-cli acp`.
/// Kiro owns and refreshes its credentials; this app never reads them.
actor LiveKiroUsageClient: KiroUsageClient {
    private struct InitializeResponse: Decodable {}
    private struct NewSessionResponse: Decodable { let sessionId: String }

    private let executableURL: URL?
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var errorOutput: FileHandle?
    private var outputBuffer = Data()
    private var nextID = 1
    private var pending: [Int: CheckedContinuation<Data, any Error>] = [:]
    private var sessionID: String?

    init(executableURL: URL? = KiroExecutableLocator.find()) {
        self.executableURL = executableURL
    }

    func fetchUsage() async throws -> UsageSnapshot {
        try await ensureStarted()
        guard let sessionID else { throw KiroUsageClientError.serverStopped }

        let response: KiroACPUsageResponse = try await request(
            method: "_kiro.dev/commands/execute",
            params: [
                "sessionId": sessionID,
                "command": [
                    "command": "usage",
                    "args": [:],
                ],
            ]
        )
        guard response.success else {
            let message = response.message ?? "Kiro could not retrieve usage."
            if message.localizedCaseInsensitiveContains("sign in")
                || message.localizedCaseInsensitiveContains("login") {
                throw KiroUsageClientError.signedOut
            }
            throw KiroUsageClientError.serverError(message)
        }
        return try KiroUsageSnapshotDecoder.snapshot(response, fetchedAt: Date())
    }

    private func ensureStarted() async throws {
        if sessionID != nil, process?.isRunning == true { return }
        guard let executableURL else { throw KiroUsageClientError.notInstalled }

        stop(with: KiroUsageClientError.serverStopped)

        let process = Process()
        let stdin = Pipe()
        let stdout = Pipe()
        let stderr = Pipe()
        process.executableURL = executableURL
        process.arguments = ["acp"]
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task { await self?.receive(data) }
        }
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            kiroLogger.debug("Kiro ACP wrote \(data.count, privacy: .public) stderr bytes")
        }
        let processIdentity = ObjectIdentifier(process)
        process.terminationHandler = { [weak self] _ in
            Task { await self?.serverTerminated(processIdentity: processIdentity) }
        }

        do {
            try process.run()
        } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            throw KiroUsageClientError.serverError(error.localizedDescription)
        }

        self.process = process
        input = stdin.fileHandleForWriting
        output = stdout.fileHandleForReading
        errorOutput = stderr.fileHandleForReading

        do {
            let _: InitializeResponse = try await requestWithoutStarting(
                method: "initialize",
                params: [
                    "protocolVersion": 1,
                    "clientCapabilities": [:],
                    "clientInfo": [
                        "name": "claudething",
                        "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev",
                    ],
                ]
            )
            let session: NewSessionResponse = try await requestWithoutStarting(
                method: "session/new",
                params: [
                    "cwd": FileManager.default.temporaryDirectory.path,
                    "mcpServers": [],
                ]
            )
            sessionID = session.sessionId
        } catch {
            stop(with: error)
            throw error
        }
    }

    private func request<Result: Decodable>(
        method: String,
        params: [String: Any]? = nil
    ) async throws -> Result {
        try await ensureStarted()
        return try await requestWithoutStarting(method: method, params: params)
    }

    private func requestWithoutStarting<Result: Decodable>(
        method: String,
        params: [String: Any]? = nil
    ) async throws -> Result {
        let response = try await requestData(method: method, params: params)
        do {
            return try JSONDecoder().decode(Result.self, from: response)
        } catch {
            kiroLogger.error("Failed to decode \(method, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw KiroUsageClientError.invalidResponse
        }
    }

    private func requestData(method: String, params: [String: Any]?) async throws -> Data {
        guard let input else { throw KiroUsageClientError.serverStopped }
        let id = nextID
        nextID += 1

        var message: [String: Any] = [
            "jsonrpc": "2.0",
            "method": method,
            "id": id,
        ]
        if let params { message["params"] = params }
        let data = try encodeLine(message)

        return try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            do {
                try input.write(contentsOf: data)
            } catch {
                pending.removeValue(forKey: id)
                continuation.resume(throwing: error)
                return
            }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                await self?.timeOut(id: id)
            }
        }
    }

    private func encodeLine(_ object: [String: Any]) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: object)
        data.append(0x0A)
        return data
    }

    private func receive(_ data: Data) {
        guard !data.isEmpty else { return }
        outputBuffer.append(data)
        while let newline = outputBuffer.firstIndex(of: 0x0A) {
            let line = outputBuffer[..<newline]
            outputBuffer.removeSubrange(...newline)
            handleLine(Data(line))
        }
    }

    private func handleLine(_ data: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = object["id"] as? Int,
              let continuation = pending.removeValue(forKey: id)
        else { return }

        if let error = object["error"] as? [String: Any] {
            let message = error["message"] as? String ?? "Kiro request failed."
            continuation.resume(throwing: KiroUsageClientError.serverError(message))
            return
        }

        let result = object["result"] ?? [:]
        guard JSONSerialization.isValidJSONObject(result),
              let resultData = try? JSONSerialization.data(withJSONObject: result)
        else {
            continuation.resume(throwing: KiroUsageClientError.invalidResponse)
            return
        }
        continuation.resume(returning: resultData)
    }

    private func timeOut(id: Int) {
        guard let continuation = pending.removeValue(forKey: id) else { return }
        continuation.resume(throwing: KiroUsageClientError.requestTimedOut)
    }

    private func serverTerminated(processIdentity: ObjectIdentifier) {
        guard let process, ObjectIdentifier(process) == processIdentity else { return }
        stop(with: KiroUsageClientError.serverStopped, terminateProcess: false)
    }

    private func stop(with error: any Error, terminateProcess: Bool = true) {
        sessionID = nil
        input = nil
        output?.readabilityHandler = nil
        errorOutput?.readabilityHandler = nil
        output = nil
        errorOutput = nil
        outputBuffer.removeAll(keepingCapacity: true)
        let current = process
        process = nil
        if terminateProcess, current?.isRunning == true { current?.terminate() }
        for continuation in pending.values { continuation.resume(throwing: error) }
        pending.removeAll()
    }
}

enum KiroExecutableLocator {
    static func find(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        var candidates: [String] = []
        if let override = environment["KIRO_CLI_BIN"] ?? environment["KIRO_BINARY"] {
            candidates.append(override)
        }
        candidates += (environment["PATH"] ?? "")
            .split(separator: ":")
            .flatMap { path in
                [String(path) + "/kiro-cli", String(path) + "/kiro"]
            }
        candidates += [
            "/Applications/Kiro CLI.app/Contents/MacOS/kiro-cli",
            "/opt/homebrew/bin/kiro-cli",
            "/usr/local/bin/kiro-cli",
            home.appendingPathComponent(".local/bin/kiro-cli").path,
        ]
        return candidates.lazy
            .map(URL.init(fileURLWithPath:))
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

struct KiroACPUsageResponse: Decodable, Equatable {
    struct Payload: Decodable, Equatable {
        struct Breakdown: Decodable, Equatable {
            let resourceType: String
            let displayName: String
            let used: Decimal
            let limit: Decimal
            let percentage: Double
            let hasLimit: Bool
        }

        let planName: String?
        let billingCycleReset: String
        let usageBreakdowns: [Breakdown]
    }

    let success: Bool
    let message: String?
    let data: Payload?
}

enum KiroUsageSnapshotDecoder {
    static func snapshot(
        _ response: KiroACPUsageResponse,
        fetchedAt: Date,
        calendar: Calendar = .current
    ) throws -> UsageSnapshot {
        guard let payload = response.data,
              let credits = payload.usageBreakdowns.first(where: {
                  $0.resourceType.caseInsensitiveCompare("CREDIT") == .orderedSame
              }),
              credits.hasLimit,
              let reset = date(from: payload.billingCycleReset, calendar: calendar)
        else { throw KiroUsageClientError.invalidResponse }

        let percent = max(0, min(100, Int(credits.percentage.rounded())))
        let creditUsage = CreditUsage(
            used: credits.used,
            limit: credits.limit,
            remainingPercent: 100 - percent,
            resetsAt: reset,
            planName: payload.planName
        )
        return UsageSnapshot(
            limits: [LimitGauge(
                id: "kiro-monthly-credits",
                kind: .unknown,
                percent: percent,
                severity: .normal,
                resetsAt: reset,
                isActive: true,
                title: credits.displayName
            )],
            creditSpend: nil,
            fetchedAt: fetchedAt,
            creditUsage: creditUsage
        )
    }

    private static func date(from raw: String, calendar: Calendar) -> Date? {
        let parts = raw.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        return calendar.date(from: components)
    }
}

struct UnavailableKiroUsageClient: KiroUsageClient {
    func fetchUsage() async throws -> UsageSnapshot {
        throw KiroUsageClientError.notInstalled
    }
}
