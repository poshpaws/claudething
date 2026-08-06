import Foundation

/// Same incremental-offset/truncation/partial-line contract as
/// TranscriptFileReader, duplicated for CodexTranscriptRecord rather than
/// made generic over record type — refactoring the well-tested Claude path
/// to accommodate a still-unproven second provider isn't worth the risk at
/// spike stage. Unify later if Codex support graduates past spike.
final class CodexTranscriptFileReader {
    private var offsets: [URL: UInt64] = [:]

    func readNewRecords(in file: URL) throws -> [CodexTranscriptRecord] {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }

        let size = try handle.seekToEnd()
        var offset = offsets[file, default: 0]
        if offset > size {
            offset = 0
        }
        guard size > offset else { return [] }

        try handle.seek(toOffset: offset)
        let data = try handle.read(upToCount: Int(size - offset)) ?? Data()
        let consumed = consumableLength(of: data)
        offsets[file] = offset + UInt64(consumed)

        return parseLines(in: data.prefix(consumed))
    }

    private func consumableLength(of data: Data) -> Int {
        guard let lastNewline = data.lastIndex(of: UInt8(ascii: "\n")) else { return 0 }
        return data.index(after: lastNewline) - data.startIndex
    }

    private func parseLines(in data: Data) -> [CodexTranscriptRecord] {
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { CodexTranscriptRecord.parse(line: String($0)) }
    }
}
