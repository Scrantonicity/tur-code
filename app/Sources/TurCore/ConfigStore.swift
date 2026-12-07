import Foundation

public enum ConfigStoreError: Error, Equatable { case newerVersionOnDisk }

public struct ConfigStore: Sendable {
    private let url: URL

    public init(directory: URL) { url = directory.appendingPathComponent("config.json") }

    public func load(now: Date) -> (config: Config, issues: [ConfigIssue], readOnly: Bool) {
        guard FileManager.default.fileExists(atPath: url.path) else { return (Config(), [], false) }
        guard let data = try? Data(contentsOf: url), let config = try? JSONDecoder().decode(Config.self, from: data) else {
            let aside = url.deletingLastPathComponent()
                .appendingPathComponent("config.json.bad-\(Int(now.timeIntervalSince1970))")
            // If the file cannot be moved aside it is still there, so the caller must not save over it.
            let moved = (try? FileManager.default.moveItem(at: url, to: aside)) != nil
            return (Config(), [.unreadable], !moved)
        }
        let (valid, issues) = config.validated()
        let newer = config.version > Config.currentVersion
        return (valid, (newer ? [.newerVersion(config.version)] : []) + issues, newer)
    }

    public func save(_ config: Config) throws {
        struct Versioned: Decodable { var version: Int }
        if let data = try? Data(contentsOf: url), let onDisk = try? JSONDecoder().decode(Versioned.self, from: data),
           onDisk.version > Config.currentVersion {
            throw ConfigStoreError.newerVersionOnDisk
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try AtomicFile.write(try encoder.encode(config), to: url)
    }
}
