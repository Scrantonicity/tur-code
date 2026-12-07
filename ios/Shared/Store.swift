import Foundation
import TurCore

/// What the phone remembers between launches. Every field added after `lastNumber` is optional,
/// so an older state.json still reads.
struct PhoneState: Codable, Equatable, Sendable {
    var block: Block?
    var lastNumber = 0          // the highest ticket number given on this phone or seen in Reminders
    var lastLaneID: String?
    var device: String?
    var configBornAt: Date?     // the first time lanes were saved on this phone
    var configChangedAt: Date?  // the last change to the settings after that
    var seen: [String]?         // tur's own things that were explained once already, as on the Mac
}

/// tur's files on the phone, as on the Mac: config.json, state.json, log.jsonl, pending.jsonl. The app is their one
/// writer. The share sheet hands a ticket over by dropping one file into `shareBox`.
struct Store: Sendable {
    let config: ConfigStore
    let log: EventLog
    let pending: PendingStore
    let shareBox: DropBox<PendingCapture>
    private let stateFile: URL
    private let configFile: URL

    init(home: URL = Paths.home) {
        config = ConfigStore(directory: home)
        log = EventLog(url: home.appendingPathComponent("log.jsonl"))
        pending = PendingStore(url: home.appendingPathComponent("pending.jsonl"))
        shareBox = DropBox(directory: home.appendingPathComponent("share", isDirectory: true))
        stateFile = home.appendingPathComponent("state.json")
        configFile = home.appendingPathComponent("config.json")
    }

    /// The settings as they are on disk, read without touching the file: for an extension, which writes nothing.
    /// The app loads through `config`, which may move an unreadable file aside.
    func peekConfig() -> Config {
        guard let data = try? Data(contentsOf: configFile), let config = try? JSONDecoder().decode(Config.self, from: data) else {
            return Config()
        }
        return config.validated().0
    }

    /// A state.json that cannot be read is kept aside, and the phone starts from an empty state.
    /// An extension passes `keepAside: false`: it only reads, and the file is the app's to move.
    func loadState(now: Date, keepAside: Bool = true) -> PhoneState {
        SafeFile.read(PhoneState.self, from: stateFile, now: now, keepAside: keepAside) ?? PhoneState()
    }

    func save(_ state: PhoneState) throws {
        try SafeFile.write(state, to: stateFile)
    }
}
