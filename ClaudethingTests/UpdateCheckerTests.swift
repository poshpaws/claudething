import Foundation
import Testing

@testable import claudething

// MARK: - SemVer

struct SemVerTests {
    @Test(arguments: [
        ("0.1.7", "0.1.6", true),
        ("0.1.6", "0.1.7", false),
        ("0.1.6", "0.1.6", false),
        ("1.0.0", "0.9.9", true),
        ("0.2.0", "0.1.99", true),
        ("0.1.10", "0.1.9", true),
    ])
    func isNewer_compares_dotted_numeric_versions(lhs: String, rhs: String, expected: Bool) {
        #expect(SemVer.isNewer(lhs, than: rhs) == expected)
    }

    @Test func missing_components_compare_as_zero() {
        #expect(SemVer.isNewer("0.1.7.1", than: "0.1.7") == true)
        #expect(SemVer.isNewer("0.1", than: "0.1.0") == false)
    }
}

// MARK: - ReleaseInfoDecoder

struct ReleaseInfoDecoderTests {
    @Test func decodes_tag_name_and_html_url_stripping_v_prefix() throws {
        let json = #"{"tag_name": "v0.1.7", "html_url": "https://github.com/poshpaws/claudething/releases/tag/v0.1.7"}"#
        let release = try ReleaseInfoDecoder.decode(Data(json.utf8))
        #expect(release.version == "0.1.7")
        #expect(release.url.absoluteString == "https://github.com/poshpaws/claudething/releases/tag/v0.1.7")
    }

    @Test func tag_without_v_prefix_is_kept_as_is() throws {
        let json = #"{"tag_name": "0.1.7", "html_url": "https://example.com/release"}"#
        let release = try ReleaseInfoDecoder.decode(Data(json.utf8))
        #expect(release.version == "0.1.7")
    }

    @Test func malformed_json_throws() {
        #expect(throws: (any Error).self) {
            try ReleaseInfoDecoder.decode(Data("not json".utf8))
        }
    }
}

// MARK: - UpdateChecker

private struct StubReleaseClient: ReleaseClient {
    let result: Result<ReleaseInfo, Error>
    func fetchLatestRelease() async throws -> ReleaseInfo { try result.get() }
}

@MainActor
struct UpdateCheckerTests {
    @Test func newer_release_marks_update_available() async {
        let release = ReleaseInfo(version: "0.2.0", url: URL(string: "https://example.com")!)
        let sut = UpdateChecker(client: StubReleaseClient(result: .success(release)), currentVersion: "0.1.7")

        await sut.check()

        #expect(sut.isUpdateAvailable)
        #expect(sut.latestRelease == release)
    }

    @Test func same_or_older_release_leaves_update_unavailable() async {
        let release = ReleaseInfo(version: "0.1.7", url: URL(string: "https://example.com")!)
        let sut = UpdateChecker(client: StubReleaseClient(result: .success(release)), currentVersion: "0.1.7")

        await sut.check()

        #expect(!sut.isUpdateAvailable)
    }

    @Test func fetch_failure_leaves_state_unchanged() async {
        let sut = UpdateChecker(
            client: StubReleaseClient(result: .failure(UpdateCheckerError.serverError(status: 500))),
            currentVersion: "0.1.7"
        )

        await sut.check()

        #expect(!sut.isUpdateAvailable)
        #expect(sut.latestRelease == nil)
    }
}
