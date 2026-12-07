import Testing
import Foundation
@testable import TurCore

private func cfg() -> Config {
    var c = Config()
    c.lanes = [Lane(id: "s", name: "לימודים"), Lane(id: "w", name: "עבודה", list: "Work")]
    c.learnedFiling = ["com.example.editor": "w"]
    return c
}

@Test func aBareLinkGoesToTheWatchList() {
    #expect(Filing.destination(text: "https://example.com/v", source: .shield, headingToBundleID: "com.example.editor", config: cfg()) == .watch)
}

@Test func aShieldTicketFollowsWhatWasLearned() {
    #expect(Filing.destination(text: "לתקן את הכפתור", source: .shield, headingToBundleID: "com.example.editor", config: cfg()) == .lane(id: "w"))
}

@Test func everythingElseGoesToTheInbox() {
    #expect(Filing.destination(text: "רעיון", source: .shield, headingToBundleID: "com.example.unknown", config: cfg()) == .inbox)
    #expect(Filing.destination(text: "רעיון", source: .hotkey, headingToBundleID: "com.example.editor", config: cfg()) == .inbox)
    #expect(Filing.destination(text: "רעיון", source: .phone, headingToBundleID: nil, config: cfg()) == .inbox)
}

@Test func learningAndListNames() {
    var c = cfg()
    Filing.learn(bundleID: "com.example.chat", laneID: "s", in: &c)
    #expect(c.learnedFiling["com.example.chat"] == "s")
    Filing.learn(bundleID: "com.example.chat", laneID: "missing", in: &c)
    #expect(c.learnedFiling["com.example.chat"] == "s")
    #expect(Filing.listName(for: .lane(id: "w"), config: c) == "Work")
    #expect(Filing.listName(for: .lane(id: "gone"), config: c) == "תיבה")
    #expect(Filing.listName(for: .watch, config: c) == "לצפייה")
    #expect(Filing.listName(for: .inbox, config: c) == "תיבה")
}

@Test func onlyAWebLinkIsEverOpened() {
    #expect(LinkDetector.webLink("https://example.com/v?x=1")?.absoluteString == "https://example.com/v?x=1")
    #expect(LinkDetector.webLink(" http://example.com ")?.absoluteString == "http://example.com")
    // A reminder's link can be set by another app or by someone a list is shared with. None of these is handed to the system.
    for other in ["file:///Applications/Calculator.app", "smb://example.com/share", "ssh://example.com",
                  "shortcuts://run-shortcut?name=x", "javascript:alert(1)", "tel:0000", "https://", "example.com", "", "two words"] {
        #expect(LinkDetector.webLink(other) == nil, "\(other)")
    }
    #expect(LinkDetector.webLink(nil) == nil)
}
