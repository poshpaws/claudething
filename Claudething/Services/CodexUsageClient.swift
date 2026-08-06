import Foundation
import os

private let codexLogger = Logger(
    subsystem: "com.swissunixsupport.claudething",
    category: "codex-app-server"
)

enum CodexUsageClientError: Error, Equatable, LocalizedError {
    case notInstalled
    case signedOut
    case unsupportedAuthentication
    case requestTimedOut
    case serverStopped
    case serverError(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notInstalled: "Install the Codex CLI to see Codex usage."
        case .signedOut: "Sign in to Codex to see usage."
        case .unsupportedAuthentication: "Codex account limits require ChatGPT sign-in."
        case .requestTimedOut: "Codex did not return usage in time."
        case .serverStopped: "The Codex usage service stopped unexpectedly."
        case .serverError(let message): message
        case .invalidResponse: "Codex returned an unsupported usage response."
        }
    }
}

/// Persistent JSONL/JSON-RPC client for `codex app-server --stdio`.
/// Codex owns and refreshes its credentials; this app never reads them.
actor LiveCodexUsageClient: CodexUsageClient {
    private struct AccountResponse: Decodable {
        struct Account: Decodable { let type: String }
        let account: Account?
    }

    private let executableURL: URL?
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var errorOutput: FileHandle?
    private var outputBuffer = Data()
    private var nextID = 1
    private var pending: [Int: CheckedContinuation<Data, any Error>] = [:]
    private var initialized = false

    init(executableURL: URL? = CodexExecutableLocator.find()) {
        self.executableURL = executableURL
    }

    func fetchUsage() async throws -> UsageSnapshot {
        try await ensureStarted()

        let account: AccountResponse = try await request(
            method: "account/read",
            params: ["refreshToken": false]
        )
        guard let account = account.account else { throw CodexUsageClientError.signedOut }
        guard account.type == "chatgpt" else {
            throw CodexUsageClientError.unsupportedAuthentication
        }

        let rateLimits: CodexRateLimitsResponse = try await request(
            method: "account/rateLimits/read"
        )
        let activity: CodexTokenUsageResponse = try await request(
            method: "account/usage/read"
        )
        return CodexUsageSnapshotDecoder.snapshot(
            rateLimits: rateLimits,
            activity: activity,
            fetchedAt: Date()
        )
    }

    private func ensureStarted() async throws {
        if initialized, process?.isRunning == true { return }
        guard let executableURL else { throw CodexUsageClientError.notInstalled }

        stop(with: CodexUsageClientError.serverStopped)

        let process = Process()
        let stdin = Pipe()
        let stdout = Pipe()
        let stderr = Pipe()
        process.executableURL = executableURL
        process.arguments = ["app-server", "--stdio"]
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task { await self?.receive(data) }
        }
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            codexLogger.debug("\(text, privacy: .public)")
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
            throw CodexUsageClientError.serverError(error.localizedDescription)
        }

        self.process = process
        input = stdin.fileHandleForWriting
        output = stdout.fileHandleForReading
        errorOutput = stderr.fileHandleForReading
        let _: InitializeResponse = try await requestWithoutStarting(
            method: "initialize",
            params: [
                "clientInfo": [
                    "name": "claudething",
                    "title": "claudething",
                    "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev",
                ],
            ]
        )
        try sendNotification(method: "initialized")
        initialized = true
    }

    private struct InitializeResponse: Decodable {}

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
            codexLogger.error("Failed to decode \(method, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw CodexUsageClientError.invalidResponse
        }
    }

    private func requestData(method: String, params: [String: Any]?) async throws -> Data {
        guard let input else { throw CodexUsageClientError.serverStopped }
        let id = nextID
        nextID += 1

        var message: [String: Any] = ["method": method, "id": id]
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
                try? await Task.sleep(for: .seconds(15))
                await self?.timeOut(id: id)
            }
        }
    }

    private func sendNotification(method: String) throws {
        try input?.write(contentsOf: encodeLine(["method": method]))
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
            let message = error["message"] as? String ?? "Codex request failed."
            continuation.resume(throwing: CodexUsageClientError.serverError(message))
            return
        }

        let result = object["result"] ?? [:]
        guard JSONSerialization.isValidJSONObject(result),
              let resultData = try? JSONSerialization.data(withJSONObject: result)
        else {
            continuation.resume(throwing: CodexUsageClientError.invalidResponse)
            return
        }
        continuation.resume(returning: resultData)
    }

    private func timeOut(id: Int) {
        guard let continuation = pending.removeValue(forKey: id) else { return }
        continuation.resume(throwing: CodexUsageClientError.requestTimedOut)
    }

    private func serverTerminated(processIdentity: ObjectIdentifier) {
        guard let process, ObjectIdentifier(process) == processIdentity else { return }
        stop(with: CodexUsageClientError.serverStopped, terminateProcess: false)
    }

    private func stop(with error: any Error, terminateProcess: Bool = true) {
        initialized = false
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

enum CodexExecutableLocator {
    static func find(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        var candidates: [String] = []
        if let override = environment["CODEX_BINARY"] { candidates.append(override) }
        candidates += (environment["PATH"] ?? "")
            .split(separator: ":")
            .map { String($0) + "/codex" }
        candidates += [
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
            home.appendingPathComponent(".local/bin/codex").path,
            home.appendingPathComponent(".npm-global/bin/codex").path,
        ]
        return candidates.lazy
            .map(URL.init(fileURLWithPath:))
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

struct CodexRateLimitsResponse: Decodable, Equatable {
    struct Snapshot: Decodable, Equatable {
        struct Window: Decodable, Equatable {
            let usedPercent: Int
            let windowDurationMins: Int64?
            let resetsAt: Int64?
        }

        struct IndividualLimit: Decodable, Equatable {
            let limit: String
            let used: String
            let remainingPercent: Int
            let resetsAt: Int64
        }

        let limitId: String?
        let limitName: String?
        let primary: Window?
        let secondary: Window?
        let individualLimit: IndividualLimit?
        let rateLimitReachedType: String?
    }

    let rateLimits: Snapshot
    let rateLimitsByLimitId: [String: Snapshot]?
}

struct CodexTokenUsageResponse: Decodable, Equatable {
    struct Summary: Decodable, Equatable {
        let lifetimeTokens: Int64?
        let peakDailyTokens: Int64?
        let currentStreakDays: Int64?
    }

    struct DailyBucket: Decodable, Equatable {
        let startDate: String
        let tokens: Int64
    }

    let summary: Summary
    let dailyUsageBuckets: [DailyBucket]?
}

enum CodexUsageSnapshotDecoder {
    static func snapshot(
        rateLimits response: CodexRateLimitsResponse,
        activity responseActivity: CodexTokenUsageResponse,
        fetchedAt: Date,
        calendar: Calendar = .current
    ) -> UsageSnapshot {
        let selected = response.rateLimitsByLimitId?["codex"] ?? response.rateLimits
        var limits: [LimitGauge] = []
        if let primary = selected.primary,
           let gauge = gauge(primary, id: "codex-primary", snapshot: selected) {
            limits.append(gauge)
        }
        if let secondary = selected.secondary,
           let gauge = gauge(secondary, id: "codex-secondary", snapshot: selected) {
            limits.append(gauge)
        }

        let creditUsage = selected.individualLimit.flatMap { limit -> CreditUsage? in
            guard let used = Decimal(string: limit.used),
                  let maximum = Decimal(string: limit.limit)
            else { return nil }
            return CreditUsage(
                used: used,
                limit: maximum,
                remainingPercent: limit.remainingPercent,
                resetsAt: Date(timeIntervalSince1970: TimeInterval(limit.resetsAt))
            )
        }
        if let creditUsage {
            limits.append(LimitGauge(
                id: "codex-monthly-credits",
                kind: .unknown,
                percent: max(0, min(100, 100 - creditUsage.remainingPercent)),
                severity: selected.rateLimitReachedType == nil ? .normal : .limited,
                resetsAt: creditUsage.resetsAt,
                isActive: true,
                title: "Monthly credits"
            ))
        }

        let daily = (responseActivity.dailyUsageBuckets ?? []).compactMap { bucket -> DailyTokenUsage? in
            guard let date = date(from: bucket.startDate, calendar: calendar) else { return nil }
            return DailyTokenUsage(date: date, tokens: bucket.tokens)
        }.sorted { $0.date < $1.date }
        let todayTokens = daily
            .filter { calendar.isDate($0.date, inSameDayAs: fetchedAt) }
            .reduce(Int64(0)) { $0 + $1.tokens }

        return UsageSnapshot(
            limits: limits,
            creditSpend: nil,
            fetchedAt: fetchedAt,
            tokenActivity: TokenActivity(
                todayTokens: todayTokens,
                lifetimeTokens: responseActivity.summary.lifetimeTokens,
                peakDailyTokens: responseActivity.summary.peakDailyTokens,
                currentStreakDays: responseActivity.summary.currentStreakDays,
                dailyTokens: daily
            ),
            creditUsage: creditUsage
        )
    }

    private static func gauge(
        _ window: CodexRateLimitsResponse.Snapshot.Window,
        id: String,
        snapshot: CodexRateLimitsResponse.Snapshot
    ) -> LimitGauge? {
        guard let reset = window.resetsAt else { return nil }
        let title = windowTitle(
            durationMinutes: window.windowDurationMins,
            limitName: snapshot.limitName
        )
        return LimitGauge(
            id: id,
            kind: .unknown,
            percent: max(0, min(100, window.usedPercent)),
            severity: snapshot.rateLimitReachedType == nil ? .normal : .limited,
            resetsAt: Date(timeIntervalSince1970: TimeInterval(reset)),
            isActive: true,
            title: title
        )
    }

    private static func windowTitle(durationMinutes: Int64?, limitName: String?) -> String {
        let window: String
        switch durationMinutes {
        case 300: window = "Session (5 h)"
        case 10_080: window = "Weekly"
        case 43_200, 43_800, 44_640: window = "Monthly"
        case let minutes?: window = "\(minutes) minute window"
        case nil: window = "Usage window"
        }
        guard let limitName, !limitName.isEmpty else { return window }
        return "\(window) — \(limitName)"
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
        return components.date
    }
}

struct UnavailableCodexUsageClient: CodexUsageClient {
    func fetchUsage() async throws -> UsageSnapshot {
        throw CodexUsageClientError.notInstalled
    }
}
