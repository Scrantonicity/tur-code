import Foundation

public enum TicketSource: String, Codable, Sendable { case shield = "מגן", hotkey = "מקש", phone = "טלפון" }

public struct TicketContext: Codable, Equatable, Sendable {
    public var number: Int
    public var at: Date
    public var source: TicketSource
    public var lane: String?          // the lane's name when a block was running
    public var headingTo: String?     // the app's display name, from the shield only

    public init(number: Int, at: Date, source: TicketSource, lane: String?, headingTo: String?) {
        self.number = number
        self.at = at
        self.source = source
        self.lane = lane
        self.headingTo = headingTo
    }
}

/// Which of the open tickets is the one a block took.
public enum TicketMatch {
    /// By its number and its title together. Then by its title alone, when exactly one open ticket has it: after a
    /// renumbering the block's ticket has a new number, and the old one is on another ticket. Only when no open ticket
    /// has the title (a sort gave the ticket a clearer one in the middle of the block), by the number alone, and only
    /// when exactly one has it. nil when the ticket is not there, or cannot be told from another.
    public static func index(number: Int, title: String, in open: [(number: Int?, title: String)]) -> Int? {
        if let exact = open.firstIndex(where: { $0.number == number && $0.title == title }) { return exact }
        let titled = open.indices.filter { open[$0].title == title }
        guard titled.isEmpty else { return titled.count == 1 ? titled[0] : nil }
        let same = open.indices.filter { open[$0].number == number }
        return same.count == 1 ? same[0] : nil
    }
}

public enum ContextLine {
    private static let prefix = "טור #"

    public static func format(_ c: TicketContext, calendar: Calendar) -> String {
        let t = calendar.dateComponents([.day, .month, .hour, .minute], from: c.at)
        func two(_ n: Int?) -> String { String(format: "%02d", n ?? 0) }
        var parts = [prefix + String(format: "%03d", c.number),
                     "\(t.day ?? 0).\(t.month ?? 0) \(two(t.hour)):\(two(t.minute))",
                     c.source.rawValue]
        if let lane = c.lane { parts.append(lane) }
        if let app = c.headingTo { parts.append("בדרך ל-" + app) }
        return parts.joined(separator: " · ")
    }

    /// The last line that starts with "טור #" and a digit.
    public static func line(in notes: String?) -> String? {
        notes?.split(whereSeparator: \.isNewline).last { digits(in: $0) != nil }.map(String.init)
    }

    public static func number(in notes: String?) -> Int? {
        line(in: notes).flatMap { digits(in: Substring($0)) }.flatMap { Int($0) }
    }

    public static func nextNumber(existingNotes: [String?], lastLogged: Int) -> Int {
        max(existingNotes.compactMap(number(in:)).max() ?? 0, lastLogged) + 1
    }

    /// The indexes of every note after the first that carries a number already seen, in the order given.
    public static func repeats(in notes: [String?]) -> [Int] {
        var seen: Set<Int> = []
        return notes.indices.filter { i in number(in: notes[i]).map { !seen.insert($0).inserted } ?? false }
    }

    /// The notes with `number` in tur's line, the one `line(in:)` reads. Every other line stays, and notes without tur's line come back as they are.
    public static func renumbered(_ notes: String, to number: Int) -> String {
        var lines = notes.components(separatedBy: "\n")
        guard let i = lines.lastIndex(where: { digits(in: Substring($0)) != nil }),
              let old = digits(in: Substring(lines[i])) else { return notes }
        lines[i] = prefix + String(format: "%03d", number) + lines[i].dropFirst(prefix.count + old.count)
        return lines.joined(separator: "\n")
    }

    public static func appending(_ line: String, to notes: String?) -> String {
        guard let notes, !notes.isEmpty else { return line }
        return notes + "\n" + line
    }

    public static func isSaved(_ c: TicketContext, in existingNotes: [String?], calendar: Calendar) -> Bool {
        let wanted = format(c, calendar: calendar)
        return existingNotes.contains { line(in: $0) == wanted }
    }

    private static func digits(in line: Substring) -> Substring? {
        guard line.hasPrefix(prefix) else { return nil }
        let d = line.dropFirst(prefix.count).prefix { ("0"..."9").contains($0) }
        return d.isEmpty ? nil : d
    }
}

public enum LinkDetector {
    public static func isBareLink(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.contains(where: \.isWhitespace), let u = URLComponents(string: t),
              let scheme = u.scheme?.lowercased(), let host = u.host else { return false }
        return (scheme == "http" || scheme == "https") && !host.isEmpty
    }

    /// The link to open for a ticket, and only a web link: http or https with a host. A reminder's link field can be
    /// written by another app, another device or a person the list is shared with, so anything else (a file, a network
    /// share, another app's scheme) is never handed to the system.
    public static func webLink(_ text: String?) -> URL? {
        guard let text, isBareLink(text) else { return nil }
        return URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The first web link inside a longer text, such as a caption an app shared with its address in it.
    public static func firstWebLink(in text: String?) -> URL? {
        guard let text, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).lazy
            .compactMap { match in Range(match.range, in: text).flatMap { webLink(String(text[$0])) } }
            .first
    }
}
