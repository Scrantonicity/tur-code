import Foundation

/// A folder where an extension leaves one small file per event, and the app collects them when it is next open.
/// Every file has one writer and is written once, so nothing here needs a lock.
public struct DropBox<T: Codable & Sendable>: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// Writes one item as its own file, named by its moment so the files sort oldest first. Returns the file's name.
    @discardableResult
    public func drop(_ item: T, at: Date, id: String = UUID().uuidString) throws -> String {
        let seconds = String(max(0, Int(at.timeIntervalSince1970)))
        let name = String(repeating: "0", count: max(0, 12 - seconds.count)) + seconds + "-\(id).json"
        try SafeFile.write(item, to: directory.appendingPathComponent(name))
        return name
    }

    /// Every item in the folder, oldest first. A file that cannot be read is skipped and left where it is.
    public func take() -> [(name: String, item: T)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return names.filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.sorted().compactMap { name in
            guard let data = try? Data(contentsOf: directory.appendingPathComponent(name)),
                  let item = try? decoder.decode(T.self, from: data) else { return nil }
            return (name, item)
        }
    }

    /// Removes a file that `take` named, once what it held is safe elsewhere. Its mark goes with it.
    public func remove(name: String) {
        try? FileManager.default.removeItem(at: file(name))
        try? FileManager.default.removeItem(at: mark(name))
    }

    /// The writer's word that the item is already safe elsewhere (the share sheet wrote the reminder itself): a second
    /// small file beside the first, so the writer never rewrites a file and the collector does not write the item again.
    public func markSaved(name: String) {
        FileManager.default.createFile(atPath: mark(name).path, contents: nil)
    }

    public func isSaved(name: String) -> Bool {
        FileManager.default.fileExists(atPath: mark(name).path)
    }

    /// False once the collector took the file: its writer must not put it back.
    public func exists(name: String) -> Bool {
        FileManager.default.fileExists(atPath: file(name).path)
    }

    private func file(_ name: String) -> URL { directory.appendingPathComponent((name as NSString).lastPathComponent) }
    private func mark(_ name: String) -> URL { file(name).appendingPathExtension("saved") }
}

extension DropBox where T == PendingCapture {
    /// The highest ticket number waiting in the folder; 0 when it is empty. The next number must be above it.
    public func highestNumber() -> Int {
        take().map(\.item.context.number).max() ?? 0
    }
}
