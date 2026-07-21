import Foundation

/// Incremental JSONL reader: keeps a byte offset per file and only parses
/// bytes appended since the last read. A shrunk file (rotation/truncation)
/// is reparsed from the start. A partial trailing line (no newline yet) is
/// left in place until the writer completes it.
final class TranscriptFileReader {
    private var offsets: [URL: UInt64] = [:]

    func readNewRecords(in file: URL) throws -> [TranscriptRecord] {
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

    /// Bytes up to and including the last newline — a trailing partial line
    /// is not consumed.
    private func consumableLength(of data: Data) -> Int {
        guard let lastNewline = data.lastIndex(of: UInt8(ascii: "\n")) else { return 0 }
        return data.index(after: lastNewline) - data.startIndex
    }

    private func parseLines(in data: Data) -> [TranscriptRecord] {
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { TranscriptRecord.parse(line: String($0)) }
    }
}
