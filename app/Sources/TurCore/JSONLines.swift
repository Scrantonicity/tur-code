import Foundation

/// One JSON object per line, sorted keys, dates as seconds since 1970.
enum JSONLines {
    private static func line<T: Encodable>(_ item: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(item) + Data([0x0A])
    }

    static func append<T: Encodable>(_ item: T, to url: URL) throws {
        var data = try line(item)
        guard FileManager.default.fileExists(atPath: url.path) else { return try AtomicFile.write(data, to: url) }
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        if end > 0 {
            // A line cut in the middle by a crash has no newline: add one, so it does not swallow this line.
            try handle.seek(toOffset: end - 1)
            if try handle.read(upToCount: 1) != Data([0x0A]) { data = Data([0x0A]) + data }
        }
        try handle.write(contentsOf: data)
        try handle.synchronize()
    }

    static func read<T: Decodable>(_ type: T.Type, from url: URL) -> (items: [T], skipped: Int) {
        guard let data = try? Data(contentsOf: url) else { return ([], 0) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        var items: [T] = []
        var skipped = 0
        for line in data.split(separator: 0x0A) {
            if let item = try? decoder.decode(T.self, from: Data(line)) { items.append(item) } else { skipped += 1 }
        }
        return (items, skipped)
    }

    /// Rewrites the file without the lines `drop` says yes to. Every other line keeps its bytes, a line that cannot
    /// be read too: a torn one, or one written by a newer version. The file as a whole can change: empty lines go,
    /// and a last line that had no newline gets one.
    static func removeLines(from url: URL, where drop: (Data) -> Bool) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let lines = try Data(contentsOf: url).split(separator: 0x0A)
        let kept = lines.filter { !drop(Data($0)) }
        if kept.count != lines.count { try AtomicFile.write(kept.reduce(into: Data()) { $0 += $1 + [0x0A] }, to: url) }
    }
}
