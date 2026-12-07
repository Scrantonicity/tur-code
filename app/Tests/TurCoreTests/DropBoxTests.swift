import Testing
import Foundation
@testable import TurCore

private func capture(_ n: Int, _ text: String) -> PendingCapture {
    PendingCapture(id: "c\(n)", text: text, url: nil,
                   context: TicketContext(number: n, at: at(2026, 12, 9, 10, n), source: .phone, lane: nil, headingTo: nil), destination: .inbox)
}

@Test func dropsComeBackOldestFirstAndAFileThatCannotBeReadStays() throws {
    let dir = tempDir()
    let box = DropBox<PendingCapture>(directory: dir)
    try box.drop(capture(2, "שני"), at: at(2026, 12, 9, 10, 5))
    let first = try box.drop(capture(1, "ראשון"), at: at(2026, 12, 9, 10, 0))
    let bad = dir.appendingPathComponent("000000000001-bad.json")
    try Data("{".utf8).write(to: bad)
    #expect(box.take().map(\.item.text) == ["ראשון", "שני"])
    box.remove(name: first)
    #expect(box.take().map(\.item.text) == ["שני"])
    #expect(FileManager.default.fileExists(atPath: bad.path))
}

@Test func twoTicketsFromTheShareSheetGetDifferentNumbers() throws {
    let box = DropBox<PendingCapture>(directory: tempDir())
    let first = ContextLine.nextNumber(existingNotes: [], lastLogged: max(13, box.highestNumber()))
    try box.drop(capture(first, "א"), at: at(2026, 12, 9, 10, 1))
    let second = ContextLine.nextNumber(existingNotes: [], lastLogged: max(13, box.highestNumber()))
    #expect(first == 14)
    #expect(second == 15)
}

@Test func aDropFolderThatDoesNotExistYetIsEmptyAndIsMadeByTheFirstDrop() throws {
    let dir = tempDir().appendingPathComponent("drop")
    let box = DropBox<PendingCapture>(directory: dir)
    #expect(box.take().isEmpty)
    #expect(box.highestNumber() == 0)
    try box.drop(capture(7, "א"), at: at(2026, 12, 9, 10, 1))
    #expect(box.highestNumber() == 7)
}

@Test func aDropMarkedSavedSaysSoAndItsMarkGoesWithIt() throws {
    let dir = tempDir()
    let box = DropBox<PendingCapture>(directory: dir)
    let first = try box.drop(capture(1, "א"), at: at(2026, 12, 9, 10, 0))
    let second = try box.drop(capture(2, "ב"), at: at(2026, 12, 9, 10, 1))
    box.markSaved(name: first)
    #expect(box.isSaved(name: first))
    #expect(!box.isSaved(name: second))
    #expect(box.take().map(\.item.text) == ["א", "ב"])        // a mark is not an item
    #expect(box.exists(name: first))
    box.remove(name: first)
    #expect(!box.exists(name: first))
    #expect(!box.isSaved(name: first))
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == [second])
}
