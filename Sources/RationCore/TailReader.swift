import Foundation

/// Reads the END of a large newline-delimited file without reading the whole thing.
///
/// The previous implementation shelled out to `grep 'rate_limits' file | tail -1`
/// once every 30 seconds. Session rollouts on a working machine reach 70 MB+ and
/// the sessions tree measured 1.9 GB here, so that read the entire history from
/// disk to find data that is always within the last few kilobytes. This walks
/// backwards in bounded chunks and stops at the first match.
public enum TailReader {
    public static let defaultChunkSize = 256 * 1024
    public static let defaultScanLimit = 8 * 1024 * 1024

    /// Last line in `url` containing `needle`, scanning backwards from EOF and
    /// giving up after `scanLimit` bytes.
    public static func lastLine(containing needle: String,
                               in url: URL,
                               scanLimit: Int = defaultScanLimit,
                               chunkSize: Int = defaultChunkSize) -> String? {
        guard let needleData = needle.data(using: .utf8), !needleData.isEmpty,
              let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd(), end > 0 else { return nil }

        let fileSize = Int64(end)
        let floor = max(0, fileSize - Int64(scanLimit))
        var offset = fileSize
        // Holds the partial line straddling the chunk boundary we have not
        // resolved yet. Bounded by one line, not by the file.
        var carry = Data()

        while offset > floor {
            let readSize = Int(min(Int64(chunkSize), offset - floor))
            let start = offset - Int64(readSize)
            guard (try? handle.seek(toOffset: UInt64(start))) != nil,
                  let chunk = try? handle.read(upToCount: readSize), !chunk.isEmpty else { return nil }
            offset = start

            var buffer = chunk
            buffer.append(carry)
            let atFloor = offset <= floor
            var lines = buffer.split(separator: 0x0A, omittingEmptySubsequences: false)
            // The first element is only a complete line once we have reached the
            // scan floor; before that its head is still on disk.
            let head = (!atFloor && !lines.isEmpty) ? lines.removeFirst() : Data()

            for line in lines.reversed() where line.range(of: needleData) != nil {
                return String(data: line, encoding: .utf8)
            }
            if atFloor { return nil }
            carry = Data(head)
        }
        return nil
    }
}
