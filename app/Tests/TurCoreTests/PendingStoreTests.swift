import Testing
import Foundation
@testable import TurCore

private func capture(_ id: String, _ n: Int) -> PendingCapture {
    PendingCapture(id: id, text: "רעיון \(n)", url: nil,
                   context: TicketContext(number: n, at: at(2026, 12, 9, 10, 47), source: .hotkey, lane: nil, headingTo: nil),
                   destination: .inbox)
}

@Test func addListRemove() throws {
    let url = tempDir().appendingPathComponent("pending.jsonl")
    let store = PendingStore(url: url)
    #expect(store.all().isEmpty)
    try store.add(capture("a", 1))
    try store.add(capture("b", 2))
    #expect(store.all().map(\.id) == ["a", "b"])
    #expect(mode(url) == 0o600)
    try store.remove(id: "a")
    #expect(store.all() == [capture("b", 2)])
    try store.remove(id: "a")
    #expect(store.all().map(\.id) == ["b"])
}

@Test func aCaptureKeepsItsDayAndAnOlderLineHasNone() throws {
    let url = tempDir().appendingPathComponent("pending.jsonl")
    let store = PendingStore(url: url)
    try store.add(capture("a", 1))                              // as every line was written before a capture could have a day
    var dated = capture("b", 2)
    dated.destination = .lane(id: "study")
    dated.due = at(2026, 12, 10)
    try store.add(dated)
    #expect(store.all() == [capture("a", 1), dated])
    #expect(store.all().map(\.due) == [nil, at(2026, 12, 10)])
    #expect(!(try String(contentsOf: url, encoding: .utf8)).split(separator: "\n")[0].contains("due"))
}

@Test func aTornLineDoesNotHideTheOthers() throws {
    let url = tempDir().appendingPathComponent("pending.jsonl")
    let store = PendingStore(url: url)
    try store.add(capture("a", 1))
    let h = try FileHandle(forWritingTo: url)
    h.seekToEndOfFile()
    h.write(Data(#"{"id":"x""#.utf8))
    try h.close()
    try store.add(capture("b", 2))
    #expect(store.all().map(\.id) == ["a", "b"])
}

@Test func removingKeepsALineItCannotRead() throws {
    let url = tempDir().appendingPathComponent("pending.jsonl")
    let store = PendingStore(url: url)
    try store.add(capture("a", 1))
    let h = try FileHandle(forWritingTo: url)
    h.seekToEndOfFile()
    h.write(Data("{\"id\":\"future\",\"shape\":2}\n".utf8))
    try h.close()
    try store.add(capture("b", 2))
    try store.remove(id: "a")
    #expect(store.all().map(\.id) == ["b"])
    #expect(try String(contentsOf: url, encoding: .utf8).contains("\"future\""))
}

@Test func aCaptureThatCanBeKeptNowhereIsNowhere() {
    var asked = 0
    func save(_ ok: Bool) -> () -> Bool { { asked += 1; return ok } }
    // Written to pending.jsonl: it waits there, and Reminders is not asked.
    #expect(CaptureHome.decide(pendingWritten: true, remindersGranted: false, saveToReminders: save(false)) == .pending)
    // The write failed and Reminders is not granted: nowhere, and Reminders is not asked.
    #expect(CaptureHome.decide(pendingWritten: false, remindersGranted: false, saveToReminders: save(true)) == .nowhere)
    #expect(asked == 0)
    // The write failed and the save to Reminders failed too.
    #expect(CaptureHome.decide(pendingWritten: false, remindersGranted: true, saveToReminders: save(false)) == .nowhere)
    // The write failed, and Reminders took it at once.
    #expect(CaptureHome.decide(pendingWritten: false, remindersGranted: true, saveToReminders: save(true)) == .reminders)
    #expect(asked == 2)
}
