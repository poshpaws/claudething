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
    /// JSON-RPC -32601: this engine does not implement the requested method.
    case methodNotFound

    var errorDescription: String? {
        switch self {
        case .notInstalled: "Install the Kiro CLI to see Kiro usage."
        case .signedOut: "Sign in to Kiro CLI to see usage."
        case .requestTimedOut: "Kiro did not return usage in time."
        case .serverStopped: "The Kiro usage service stopped unexpectedly."
        case .serverError(let message): message
        case .invalidResponse: "Kiro returned an unsupported usage response."
        case .methodNotFound: "This Kiro CLI version cannot report usage."
        }
    }
}

/// How a running `kiro-cli acp` process serves usage.
/// The v3 engine (Kiro CLI 3.7+ default) exposes `_kiro/account/getUsage`
/// and rejects `_kiro.dev/commands/execute` with -32603 "Internal error".
/// The v2 engine only serves the session-scoped `/usage` command.
enum KiroUsageMethod: Equatable {
    case accountGetUsage
    case sessionCommand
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
    private var isInitialized = false
    private var sessionID: String?
    /// Learned per process: v3 first, falling back to v2 on -32601.
    private var usageMethod: KiroUsageMethod = .accountGetUsage

    init(executableURL: URL? = KiroExecutableLocator.find()) {
        self.executableURL = executableURL
    }

    func fetchUsage() async throws -> UsageSnapshot {
        let response = try await usageResponse()
        try KiroUsageResponseValidator.validate(response)
        return try KiroUsageSnapshotDecoder.snapshot(response, fetchedAt: Date())
    }

    private func usageResponse() async throws -> KiroACPUsageResponse {
        try await ensureStarted()
        guard usageMethod == .accountGetUsage else { return try await sessionCommandUsage() }
        do {
            return try await requestWithoutStarting(method: "_kiro/account/getUsage", params: [:])
        } catch KiroUsageClientError.methodNotFound {
            kiroLogger.info("Kiro ACP lacks _kiro/account/getUsage; using the /usage command")
            usageMethod = .sessionCommand
            return try await sessionCommandUsage()
        }
    }

    /// v2 engine path: `/usage` runs inside a session.
    private func sessionCommandUsage() async throws -> KiroACPUsageResponse {
        let sessionID = try await ensureSession()
        return try await requestWithoutStarting(
            method: "_kiro.dev/commands/execute",
            params: [
                "sessionId": sessionID,
                "command": [
                    "command": "usage",
                    "args": [:],
                ],
            ]
        )
    }

    private func ensureSession() async throws -> String {
        if let sessionID { return sessionID }
        let session: NewSessionResponse = try await requestWithoutStarting(
            method: "session/new",
            params: [
                "cwd": FileManager.default.temporaryDirectory.path,
                "mcpServers": [],
            ]
        )
        sessionID = session.sessionId
        return session.sessionId
    }

    private func ensureStarted() async throws {
        if isInitialized, process?.isRunning == true { return }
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
            isInitialized = true
        } catch {
            stop(with: error)
            throw error
        }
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
            continuation.resume(throwing: KiroJSONRPCError.clientError(from: error))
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
        isInitialized = false
        sessionID = nil
        usageMethod = .accountGetUsage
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

/// Maps JSON-RPC error objects from `kiro-cli acp` to client errors.
enum KiroJSONRPCError {
    static let methodNotFoundCode = -32601

    static func clientError(from error: [String: Any]) -> KiroUsageClientError {
        if error["code"] as? Int == methodNotFoundCode { return .methodNotFound }
        return .serverError(error["message"] as? String ?? "Kiro request failed.")
    }
}

/// Turns Kiro's application-level failures into actionable errors.
enum KiroUsageResponseValidator {
    private static let signedOutMarkers = ["sign in", "login", "authentication failed"]

    static func validate(_ response: KiroACPUsageResponse) throws {
        guard response.success else {
            let message = response.message ?? "Kiro could not retrieve usage."
            if signedOutMarkers.contains(where: message.localizedCaseInsensitiveContains) {
                throw KiroUsageClientError.signedOut
            }
            throw KiroUsageClientError.serverError(message)
        }
        // v3 reports success without data when the plan hides usage ("managed by admin").
        if response.data == nil, let message = response.message {
            throw KiroUsageClientError.serverError(message)
        }
    }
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

        let percent = usedPercent(credits)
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

    /// Derives the gauge from `used / limit`: the v3 engine truncates
    /// `percentage` to an integer (0.99% arrives as 0) and v2 sends a fraction.
    private static func usedPercent(_ credits: KiroACPUsageResponse.Payload.Breakdown) -> Int {
        let raw: Double
        if credits.limit > 0 {
            raw = NSDecimalNumber(decimal: credits.used / credits.limit * 100).doubleValue
        } else {
            raw = credits.percentage
        }
        return max(0, min(100, Int(raw.rounded())))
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
