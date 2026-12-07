import Foundation

/// One JSON value in one file, dates as seconds since 1970. Written atomically with mode 0600.
/// A file that cannot be read is never written over: it is moved aside first, named as `ConfigStore` names its own.
public enum SafeFile {
    /// nil when there is no file, or when it cannot be read. `keepAside: false` leaves an unreadable file where it is:
    /// for a caller that will not write, such as the developer tools.
    public static func read<T: Decodable>(_ type: T.Type, from url: URL, now: Date, keepAside: Bool = true) -> T? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        if let data = try? Data(contentsOf: url), let value = try? decoder.decode(T.self, from: data) { return value }
        if keepAside {
            // A name already taken (a second bad file in the same second) is never written over: the seconds go up until one is free.
            var stamp = Int(now.timeIntervalSince1970)
            var aside: URL { url.deletingLastPathComponent().appendingPathComponent("\(url.lastPathComponent).bad-\(stamp)") }
            while fm.fileExists(atPath: aside.path) { stamp += 1 }
            // If it cannot be moved, a copy still keeps it from the caller's next write.
            if (try? fm.moveItem(at: url, to: aside)) == nil { try? fm.copyItem(at: url, to: aside) }
        }
        return nil
    }

    public static func write<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        try AtomicFile.write(try encoder.encode(value), to: url)
    }
}
