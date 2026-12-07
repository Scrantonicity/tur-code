import AppKit

/// A plain record of what the shield and the app did, in `debug.log` beside the other files, for the day something sticks.
/// It holds key codes and button names, never what was typed. It starts again when it passes a megabyte.
@MainActor
enum Trace {
    static var url: URL?
    private static let stamp: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f }()

    static func start(in dir: URL) {
        let file = dir.appendingPathComponent("debug.log")
        if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 1_000_000 { try? FileManager.default.removeItem(at: file) }
        if !FileManager.default.fileExists(atPath: file.path) {
            FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        url = file
        let center = NotificationCenter.default
        for (name, word) in [(NSApplication.didBecomeActiveNotification, "app active"), (NSApplication.didResignActiveNotification, "app not active"),
                             (NSApplication.didHideNotification, "app hidden"), (NSApplication.didUnhideNotification, "app shown")] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { log(word) } }
        }
        for (name, word) in [(NSWindow.didBecomeKeyNotification, "key"), (NSWindow.didResignKeyNotification, "not key")] {
            center.addObserver(forName: name, object: nil, queue: .main) { note in
                let kind = (note.object as? NSWindow).map { String(describing: type(of: $0)) } ?? "?"
                MainActor.assumeIsolated { log("window \(kind): \(word)") }
            }
        }
        log("---- tur started ----")
    }

    static func log(_ text: String) {
        guard let url, let handle = try? FileHandle(forWritingTo: url) else { return }
        // The calls that throw, not the older ones that raise: with the disk full every line would end tur.
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data("\(stamp.string(from: Date())) \(text)\n".utf8))
        try? handle.close()
    }
}
