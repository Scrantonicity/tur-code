import Foundation

/// The checks on a model's `structured_output`. Whatever does not decode, or names something
/// the user does not have, is dropped; nothing here changes a ticket.
public enum AssistantCheck: Sendable {
    private static let dues: Set<String> = ["today", "tomorrow", "week"]
    private static let lengths = [10, 25, 50, 90]
    private static let maxLine = 160          // a goal, a first step, a note, a line of the brief
    private static let maxNoteTitle = 80
    private static let midnight = 24 * 60

    public static func sort(_ data: Data, input: AssistantInput) -> [SortItem] {
        struct Reply: Decodable { var items: [SortItem] }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return [] }
        return changes(reply.items, shown: Set(Prompts.inbox(input).map(\.index)), lanes: input.lanes)
    }

    /// Proposed changes, from a sort or inside an answer: only for tickets the model was shown, one per ticket (an
    /// index leaves the set when it is used), a lane only of the user's, a day only of the three, and nothing kept
    /// for a ticket in which nothing would change.
    private static func changes(_ items: [SortItem], shown: Set<Int>, lanes: [String]) -> [SortItem] {
        var free = shown
        return items.compactMap { item in
            let kept = SortItem(index: item.index, lane: lane(item.lane, in: lanes), due: due(item.due), title: title(item.title))
            guard kept.lane != nil || kept.due != nil || kept.title != nil, free.remove(item.index) != nil else { return nil }
            return kept
        }
    }

    public static func plan(_ data: Data, input: AssistantInput) -> DayPlan? {
        struct Reply: Decodable { var blocks: [PlannedBlock]; var firstStep: String?; var note: String? }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let now = minutes(String(input.now.suffix(5))) else { return nil }
        let known = indexes(input)
        // An end that does not read, or is not after the start (24:00, or past midnight), is the end of the day.
        // An event whose start does not read has no place in the day and blocks nothing.
        var taken = input.events.compactMap { event -> (start: Int, end: Int)? in
            guard let start = minutes(event.start) else { return nil }
            let end = minutes(event.end) ?? midnight
            return (start, end > start ? end : midnight)
        }
        let candidates = reply.blocks.enumerated()
            .compactMap { offset, block in minutes(block.start).map { (start: $0, offset: offset, block: block, goal: text(block.goal, max: maxLine)) } }
            .filter { $0.start >= now && input.lanes.contains($0.block.lane) && !$0.goal.isEmpty }
            .sorted { ($0.start, $0.offset) < ($1.start, $1.offset) }
        var blocks: [PlannedBlock] = []
        for c in candidates where blocks.count < 8 {
            let asked = min(max(c.block.minutes, 0), midnight)    // a wild number must not overflow the subtraction
            let length = lengths.min { abs($0 - asked) < abs($1 - asked) } ?? 25
            let end = c.start + length
            if end > midnight || taken.contains(where: { c.start < $0.end && $0.start < end }) { continue }
            taken.append((start: c.start, end: end))
            blocks.append(PlannedBlock(start: String(format: "%02d:%02d", c.start / 60, c.start % 60), minutes: length, lane: c.block.lane,
                                       goal: c.goal, ticket: c.block.ticket.flatMap { known.contains($0) ? $0 : nil }))
        }
        guard !blocks.isEmpty else { return nil }
        return DayPlan(date: String(input.now.prefix(10)), blocks: blocks,
                       firstStep: text(reply.firstStep ?? "", max: maxLine), note: text(reply.note ?? "", max: maxLine))
    }

    /// The brief is read at a glance: four rows at most, a label of 16 characters (a word or two), a fact of 45, a first step of 70.
    public static let briefRows = 4, briefLabel = 16, briefText = 45, briefStep = 70

    /// What is over its length is cut at a word, with an ellipsis. A row with no label or no fact, a row about a ticket
    /// the model was not shown, and a row that only says what is not there are dropped. No row left is no brief.
    public static func brief(_ data: Data, input: AssistantInput) -> Brief? {
        guard var brief = try? JSONDecoder().decode(Brief.self, from: data) else { return nil }
        let known = indexes(input)
        brief.rows = Array(brief.rows.compactMap { row -> BriefRow? in
            let label = cut(oneLine(row.label).trimmingCharacters(in: .punctuationCharacters), to: briefLabel)
            let fact = cut(oneLine(row.text), to: briefText)
            guard !label.isEmpty, !fact.isEmpty, !saysNothing(fact), row.ticket.map(known.contains) ?? true else { return nil }
            return BriefRow(label: label, text: fact, ticket: row.ticket)
        }.prefix(briefRows))
        guard !brief.rows.isEmpty else { return nil }
        if let first = brief.first, !known.contains(first) { brief.first = nil }
        brief.firstStep = cut(oneLine(brief.firstStep), to: briefStep)
        return brief
    }

    /// A row that only says what is not there: it starts with "אין" or "ללא", or it counts zero ("0 מתוך 6").
    /// A zero inside a time or a larger number ("14:00", "10") is not one.
    static func saysNothing(_ text: String) -> Bool {
        let first = text.split(whereSeparator: \.isWhitespace).first.map { $0.trimmingCharacters(in: .punctuationCharacters) } ?? ""
        return ["אין", "ללא", "אפס"].contains(first) || text.range(of: #"(?<![\d:.,])0(?![\d:.,])"#, options: .regularExpression) != nil
    }

    /// At most `max` characters: what is over is dropped back to the end of a word, and an ellipsis says so.
    static func cut(_ text: String, to max: Int) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > max else { return text }
        var kept = text.prefix(max - 1)
        if let space = kept.lastIndex(where: \.isWhitespace), kept.distance(from: kept.startIndex, to: space) >= max / 2 { kept = kept[..<space] }
        while let last = kept.last, last.isWhitespace || last.isPunctuation { kept = kept.dropLast() }
        return kept + "…"
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// An answer is read at a glance, never a paragraph: two sentences and 160 characters at most.
    public static let answerText = 160, answerSentences = 2

    /// The text is cut to its limit (`short`). The tickets keep the order they came in; one the model was not shown,
    /// or named twice, is dropped. The changes are checked as a sort's are, for any ticket it was shown.
    /// With no text and no change left, there is no answer.
    public static func answer(_ data: Data, input: AssistantInput) -> Answer? {
        guard var answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        answer.text = short(answer.text, sentences: answerSentences, max: answerText)
        answer.changes = changes(answer.changes, shown: indexes(input), lanes: input.lanes)
        guard !answer.text.isEmpty || !answer.changes.isEmpty else { return nil }
        var free = indexes(input)
        answer.tickets = answer.tickets.filter { free.remove($0) != nil }
        return answer
    }

    /// The first sentences of a text, as many as fit: at most `sentences` of them and `max` characters. When not even
    /// the first one fits, it is cut at a word, with an ellipsis. A full stop inside a number or a time ends nothing.
    static func short(_ text: String, sentences: Int, max: Int) -> String {
        let line = oneLine(text)
        var ends: [String.Index] = []
        for i in line.indices where ".?!…".contains(line[i]) {
            let next = line.index(after: i)
            if next == line.endIndex || line[next].isWhitespace { ends.append(next) }
        }
        if ends.last != line.endIndex { ends.append(line.endIndex) }
        guard let end = ends.prefix(sentences).last(where: { line.distance(from: line.startIndex, to: $0) <= max }) else { return cut(line, to: max) }
        return String(line[..<end])
    }

    public static func split(_ data: Data, lanes: [String]) -> [NewTicket] {
        struct Reply: Decodable { var tickets: [NewTicket] }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return [] }
        return Array(reply.tickets.compactMap { t in
            title(t.title).map { NewTicket(title: $0, lane: lane(t.lane, in: lanes), due: due(t.due)) }
        }.prefix(10))
    }

    /// A title of at most 80 characters on one line, a folder, and five tags at most, each written as a tag can be.
    /// A folder that is not there yet is allowed: it is made when the proposal is accepted. One that would leave
    /// the notes' folder, or hide the note in it, is dropped. Nothing left is nothing.
    public static func note(_ data: Data) -> NoteProposal? {
        struct Reply: Decodable { var title: String?; var folder: String?; var tags: [String]? }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return nil }
        let title = text((reply.title ?? "").split(whereSeparator: \.isNewline).joined(separator: " "), max: maxNoteTitle)
        let parts = (reply.folder ?? "").split(separator: "/").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let folder = parts.contains { $0.hasPrefix(".") } ? "" : text(parts.joined(separator: "/"), max: maxNoteTitle)
        var tags: [String] = []
        for raw in reply.tags ?? [] {
            let tag = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "#" })
            if tag.count <= 40, NoteText.tags(in: "#" + tag) == [tag], !tags.contains(tag) { tags.append(tag) }
        }
        guard !title.isEmpty || !folder.isEmpty || !tags.isEmpty else { return nil }
        return NoteProposal(title: title.isEmpty ? nil : title, folder: folder.isEmpty ? nil : folder, tags: Array(tags.prefix(5)))
    }

    /// The tickets the model was shown: the same cut as in the request. A sort is shown fewer (`Prompts.inbox`).
    private static func indexes(_ input: AssistantInput) -> Set<Int> {
        Set(Prompts.cut(input).tickets.map(\.index))
    }

    private static func lane(_ lane: String?, in lanes: [String]) -> String? {
        lane.flatMap { lanes.contains($0) ? $0 : nil }
    }

    private static func due(_ due: String?) -> String? {
        due.flatMap { dues.contains($0) ? $0 : nil }
    }

    private static func title(_ title: String?) -> String? {
        let kept = text(oneLine(title ?? ""), max: Prompts.maxText)      // a title is one line: it becomes a reminder's title
        return kept.isEmpty ? nil : kept
    }

    /// Trimmed, then cut to `max` characters.
    private static func text(_ text: String, max: Int) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(max))
    }

    /// Minutes since midnight for `HH:mm`.
    public static func minutes(_ time: String) -> Int? {
        let parts = time.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.count == 2, let h = parts[0], let m = parts[1], (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return h * 60 + m
    }
}
