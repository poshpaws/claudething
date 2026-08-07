import Foundation
import Observation

struct ReleaseInfo: Equatable, Sendable {
    let version: String
    let url: URL
}

enum UpdateCheckerError: Error, Equatable {
    case serverError(status: Int)
    case invalidResponse
}

/// Compares dotted numeric versions like "0.1.7". Missing or non-numeric
/// components compare as 0.
enum SemVer {
    static func isNewer(_ lhs: String, than rhs: String) -> Bool {
        let left = components(lhs)
        let right = components(rhs)
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func components(_ version: String) -> [Int] {
        version.split(separator: ".").map { Int($0) ?? 0 }
    }
}

/// Tolerant decoder for the GitHub "latest release" endpoint: only reads the
/// two fields this app uses.
enum ReleaseInfoDecoder {
    private struct DTO: Decodable {
        let tagName: String
        let htmlUrl: String
    }

    static func decode(_ data: Data) throws -> ReleaseInfo {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let dto = try decoder.decode(DTO.self, from: data)
        guard let url = URL(string: dto.htmlUrl) else { throw UpdateCheckerError.invalidResponse }
        let version = dto.tagName.hasPrefix("v") ? String(dto.tagName.dropFirst()) : dto.tagName
        return ReleaseInfo(version: version, url: url)
    }
}

protocol ReleaseClient: Sendable {
    func fetchLatestRelease() async throws -> ReleaseInfo
}

/// Client for `GET /repos/{owner}/{repo}/releases/latest`.
struct GitHubReleaseClient: ReleaseClient {
    private static let endpoint = URL(
        string: "https://api.github.com/repos/poshpaws/claudething/releases/latest"
    )!

    func fetchLatestRelease() async throws -> ReleaseInfo {
        var request = URLRequest(url: Self.endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw UpdateCheckerError.serverError(status: status)
        }
        return try ReleaseInfoDecoder.decode(data)
    }
}

/// Periodically checks GitHub releases for a newer version than the one running.
@MainActor
@Observable
final class UpdateChecker {
    private(set) var latestRelease: ReleaseInfo?
    private(set) var isUpdateAvailable = false

    private let client: ReleaseClient
    private let currentVersion: String

    @ObservationIgnored private nonisolated(unsafe) var pollTask: Task<Void, Never>?
    private static let checkInterval: TimeInterval = 6 * 60 * 60

    init(
        client: ReleaseClient = GitHubReleaseClient(),
        currentVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    ) {
        self.client = client
        self.currentVersion = currentVersion
    }

    deinit { pollTask?.cancel() }

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task {
            while !Task.isCancelled {
                await check()
                try? await Task.sleep(for: .seconds(Self.checkInterval))
            }
        }
    }

    func check() async {
        guard let release = try? await client.fetchLatestRelease() else { return }
        latestRelease = release
        isUpdateAvailable = SemVer.isNewer(release.version, than: currentVersion)
    }
}
