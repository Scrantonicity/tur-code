import Testing
import Foundation
@testable import TurCore

private struct Thing: Codable, Equatable { var n: Int; var at: Date }

@Test func writesAndReadsBack() throws {
    let url = tempDir().appendingPathComponent("tur/state.json")
    try SafeFile.write(Thing(n: 7, at: at(2026, 12, 9, 10)), to: url)
    #expect(SafeFile.read(Thing.self, from: url, now: at(2026, 12, 9, 11)) == Thing(n: 7, at: at(2026, 12, 9, 10)))
    #expect(mode(url) == 0o600)
}

@Test func anUnreadableFileIsKeptAsideAndNilComesBack() throws {
    let url = tempDir().appendingPathComponent("state.json")
    try Data("{broken".utf8).write(to: url)
    let now = at(2026, 12, 9, 11)
    #expect(SafeFile.read(Thing.self, from: url, now: now) == nil)
    let aside = url.deletingLastPathComponent().appendingPathComponent("state.json.bad-\(Int(now.timeIntervalSince1970))")
    #expect(try String(contentsOf: aside, encoding: .utf8) == "{broken")
}

@Test func aMissingFileIsNilAndNothingIsCreated() {
    let url = tempDir().appendingPathComponent("none.json")
    #expect(SafeFile.read(Thing.self, from: url, now: at(2026, 12, 9, 11)) == nil)
    #expect(!FileManager.default.fileExists(atPath: url.path))
}

@Test func aSecondBadFileInTheSameSecondIsKeptToo() throws {
    let url = tempDir().appendingPathComponent("state.json")
    let now = at(2026, 12, 9, 11)
    let stamp = Int(now.timeIntervalSince1970)
    for text in ["{first", "{second"] {
        try Data(text.utf8).write(to: url)
        #expect(SafeFile.read(Thing.self, from: url, now: now) == nil)
    }
    let dir = url.deletingLastPathComponent()
    #expect(try String(contentsOf: dir.appendingPathComponent("state.json.bad-\(stamp)"), encoding: .utf8) == "{first")
    #expect(try String(contentsOf: dir.appendingPathComponent("state.json.bad-\(stamp + 1)"), encoding: .utf8) == "{second")
    #expect(!FileManager.default.fileExists(atPath: url.path))
}

@Test func withoutKeepAsideAnUnreadableFileStaysWhereItIs() throws {
    let url = tempDir().appendingPathComponent("state.json")
    try Data("{broken".utf8).write(to: url)
    #expect(SafeFile.read(Thing.self, from: url, now: at(2026, 12, 9, 11), keepAside: false) == nil)
    #expect(try String(contentsOf: url, encoding: .utf8) == "{broken")
    #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path) == ["state.json"])
}
