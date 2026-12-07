import Testing
import Foundation
@testable import TurCore

@Test func savesAndLoadsWithPrivateModes() throws {
    let dir = tempDir().appendingPathComponent("tur")
    let store = ConfigStore(directory: dir)
    var c = Config()
    c.lanes = [Lane(id: "a", name: "עבודה")]
    try store.save(c)
    let loaded = store.load(now: at(2026, 12, 9, 10))
    #expect(loaded.config == c)
    #expect(loaded.issues.isEmpty)
    #expect(!loaded.readOnly)
    #expect(mode(dir) == 0o700)
    #expect(mode(dir.appendingPathComponent("config.json")) == 0o600)
}

@Test func aMissingFileGivesDefaults() {
    let loaded = ConfigStore(directory: tempDir()).load(now: at(2026, 12, 9, 10))
    #expect(loaded.config == Config())
    #expect(loaded.issues.isEmpty)
}

@Test func aCorruptFileIsKeptAside() throws {
    let dir = tempDir()
    try Data("{not json".utf8).write(to: dir.appendingPathComponent("config.json"))
    let now = at(2026, 12, 9, 10)
    let loaded = ConfigStore(directory: dir).load(now: now)
    #expect(loaded.config == Config())
    #expect(loaded.issues == [.unreadable])
    let aside = dir.appendingPathComponent("config.json.bad-\(Int(now.timeIntervalSince1970))")
    #expect(try String(contentsOf: aside, encoding: .utf8) == "{not json")
}

@Test func aNewerVersionIsNeverOverwritten() throws {
    let dir = tempDir()
    let newer = #"{"version":2,"lanes":[{"id":"a","name":"עבודה"}],"future":true}"#
    try Data(newer.utf8).write(to: dir.appendingPathComponent("config.json"))
    let store = ConfigStore(directory: dir)
    let loaded = store.load(now: at(2026, 12, 9, 10))
    #expect(loaded.readOnly)
    #expect(loaded.issues == [.newerVersion(2)])
    #expect(loaded.config.lanes.map(\.name) == ["עבודה"])
    #expect(throws: ConfigStoreError.newerVersionOnDisk) { try store.save(Config()) }
    #expect(try String(contentsOf: dir.appendingPathComponent("config.json"), encoding: .utf8) == newer)
}

@Test func loadingRepairsBadValues() throws {
    let dir = tempDir()
    try Data(#"{"version":1,"exits":{"holdSeconds":45}}"#.utf8).write(to: dir.appendingPathComponent("config.json"))
    let loaded = ConfigStore(directory: dir).load(now: at(2026, 12, 9, 10))
    #expect(loaded.config.exits.holdSeconds == 3)
    #expect(loaded.issues == [.badHold])
}
