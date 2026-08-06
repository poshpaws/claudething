import CoreServices
import Foundation

/// Watches `~/.codex/sessions` and streams token-count-based spend estimates
/// (no $ cost — see CodexSpendRollup). Structurally mirrors TranscriptStore;
/// duplicated rather than made generic over record type — see
/// CodexTranscriptFileReader for the rationale.
actor CodexTranscriptStore: TranscriptStoring {
    nonisolated let estimates: AsyncStream<SpendEstimate>
    private nonisolated let continuation: AsyncStream<SpendEstimate>.Continuation

    private let root: URL
    private let now: @Sendable () -> Date
    private let reader = CodexTranscriptFileReader()
    private var rollup = CodexSpendRollup()
    private var watcher: CodexDirectoryWatcher?

    init(root: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.root = root
        self.now = now
        (estimates, continuation) = AsyncStream.makeStream()
    }

    /// Initial full scan, then FSEvents-driven incremental rescans.
    func start() async {
        continuation.yield(scanOnce())
        watcher = CodexDirectoryWatcher(url: root) { [weak self] in
            Task { await self?.rescan() }
        }
    }

    /// Parse anything new under the root and return the fresh estimate.
    @discardableResult
    func scanOnce() -> SpendEstimate {
        for file in transcriptFiles() {
            if let records = try? reader.readNewRecords(in: file) {
                rollup.add(records)
            }
        }
        return rollup.estimate(now: now())
    }

    private func rescan() {
        continuation.yield(scanOnce())
    }

    private func transcriptFiles() -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return enumerator.compactMap { item in
            guard let url = item as? URL, url.pathExtension == "jsonl" else { return nil }
            return url
        }
    }
}

/// Duplicate of TranscriptStore's private DirectoryWatcher — see
/// CodexTranscriptFileReader for why this isn't shared.
private final class CodexDirectoryWatcher {
    private var stream: FSEventStreamRef?

    init(url: URL, latency: TimeInterval = 2, onChange: @escaping @Sendable () -> Void) {
        let callback = Trampoline(onChange: onChange)
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passRetained(callback).toOpaque(),
            retain: nil,
            release: { info in Unmanaged<Trampoline>.fromOpaque(info!).release() },
            copyDescription: nil
        )
        stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            { _, info, _, _, _, _ in
                Unmanaged<Trampoline>.fromOpaque(info!).takeUnretainedValue().onChange()
            },
            &context,
            [url.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            latency,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone)
        )
        if let stream {
            FSEventStreamSetDispatchQueue(stream, DispatchQueue.global(qos: .utility))
            FSEventStreamStart(stream)
        }
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }

    private final class Trampoline {
        let onChange: @Sendable () -> Void
        init(onChange: @escaping @Sendable () -> Void) { self.onChange = onChange }
    }
}
