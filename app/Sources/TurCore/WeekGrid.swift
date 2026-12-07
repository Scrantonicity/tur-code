import Foundation

public struct WeekItem: Equatable, Sendable {
    public enum Kind: Sendable { case event, done, planned }

    public var kind: Kind
    public var title: String
    public var laneID: String?
    public var start: Date
    public var end: Date

    public init(kind: Kind, title: String, laneID: String?, start: Date, end: Date) {
        self.kind = kind
        self.title = title
        self.laneID = laneID
        self.start = start
        self.end = end
    }
}

public struct WeekSlot: Equatable, Sendable {
    public var item: WeekItem  // of several blocks drawn as one piece: from the first one's start to the last one's end
    public var day: Int        // 0 is the week's first day
    public var top: Double     // a fraction of the visible hours, from the first one
    public var height: Double  // a fraction of the visible hours
    public var column: Int     // the item's place among those that share its width
    public var columns: Int
    public var count: Int      // the blocks in this piece: more than one when blocks of one lane sat too close to draw apart
    public var minutes: Int    // their own lengths, added up

    public init(item: WeekItem, day: Int, top: Double, height: Double, column: Int, columns: Int, count: Int = 1, minutes: Int? = nil) {
        self.item = item
        self.day = day
        self.top = top
        self.height = height
        self.column = column
        self.columns = columns
        self.count = count
        self.minutes = minutes ?? Int((item.end.timeIntervalSince(item.start) / 60).rounded())
    }
}

public enum WeekGrid {
    /// Slots sorted by day, then by where they are drawn. An item belongs to the day it starts on and is cut at that day's
    /// visible hours; one that starts outside the week, or has nothing left after the cut, is dropped.
    ///
    /// `minHeight`, a fraction of the visible hours, is the least a piece is drawn: the height of one line of text.
    /// Blocks of one lane that would then overlap are one piece, with their count and their minutes added up.
    /// Anything else that overlaps as drawn stands side by side.
    public static func layout(_ items: [WeekItem], weekStart: Date, firstHour: Int, lastHour: Int, calendar: Calendar, minHeight: Double = 0) -> [WeekSlot] {
        struct Placed { var item: WeekItem; var day: Int; var top: Double; var height: Double; var count = 1; var minutes: Int; var order: Int }
        let weekDay = calendar.startOfDay(for: weekStart)
        var placed: [Placed] = []
        for (order, item) in items.enumerated() {
            // The hour is set on the day itself, not added to midnight: a day when the clocks change is not 24 hours long.
            var parts = calendar.dateComponents([.year, .month, .day], from: item.start)
            parts.hour = firstHour
            let open = calendar.date(from: parts)
            parts.hour = lastHour
            guard let open, let close = calendar.date(from: parts),
                  let day = calendar.dateComponents([.day], from: weekDay, to: calendar.startOfDay(for: item.start)).day,
                  (0..<7).contains(day) else { continue }
            let start = max(item.start, open), end = min(item.end, close)
            guard end > start else { continue }
            let span = close.timeIntervalSince(open)
            placed.append(Placed(item: item, day: day, top: start.timeIntervalSince(open) / span, height: end.timeIntervalSince(start) / span,
                                 minutes: Int((item.end.timeIntervalSince(item.start) / 60).rounded()), order: order))
        }
        // The place in `items` settles a tie, so the same input always gives the same columns.
        placed.sort { ($0.day, $0.item.start, $0.order) < ($1.day, $1.item.start, $1.order) }

        // Blocks of one lane, done or planned, that would touch as drawn become one piece. A calendar event never joins another.
        var pieces: [Placed] = []
        var last: [String: Int] = [:]
        for p in placed {
            if p.item.kind != .event, let lane = p.item.laneID {
                let key = "\(p.day) \(p.item.kind) \(lane)"
                if let i = last[key], p.top < pieces[i].top + max(pieces[i].height, minHeight) {
                    pieces[i].height = max(pieces[i].top + pieces[i].height, p.top + p.height) - pieces[i].top
                    pieces[i].item.end = max(pieces[i].item.end, p.item.end)
                    if !p.item.title.isEmpty, !pieces[i].item.title.components(separatedBy: " · ").contains(p.item.title) {
                        pieces[i].item.title += (pieces[i].item.title.isEmpty ? "" : " · ") + p.item.title
                    }
                    pieces[i].count += 1
                    pieces[i].minutes += p.minutes
                    continue
                }
                last[key] = pieces.count
            }
            pieces.append(p)
        }
        // Each piece gets its line of text, and stays inside the hours.
        for i in pieces.indices {
            pieces[i].height = max(pieces[i].height, min(minHeight, 1))
            pieces[i].top = min(pieces[i].top, 1 - pieces[i].height)
        }
        pieces.sort { ($0.day, $0.top, $0.order) < ($1.day, $1.top, $1.order) }

        // ponytail: a group's width is split by its size, as the plan says, so a chain a-b-c where a and c never meet
        // still gives three columns. Pack by the most that overlap at once if a busy day looks too narrow.
        let touch = 1e-9                       // a piece that starts where another ends does not overlap it
        var slots: [WeekSlot] = []
        var from = 0
        while from < pieces.count {
            var to = from + 1, groupEnd = pieces[from].top + pieces[from].height
            while to < pieces.count, pieces[to].day == pieces[from].day, pieces[to].top < groupEnd - touch {
                groupEnd = max(groupEnd, pieces[to].top + pieces[to].height)
                to += 1
            }
            for i in from..<to {
                let p = pieces[i]
                slots.append(WeekSlot(item: p.item, day: p.day, top: p.top, height: p.height, column: i - from, columns: to - from,
                                      count: p.count, minutes: p.minutes))
            }
            from = to
        }
        return slots
    }
}

extension WeekGrid {
    /// The blocks that ended, each from its start to its end, with its goal as its title.
    public static func done(_ entries: [LogEntry]) -> [WeekItem] {
        entries.compactMap {
            guard case .blockEnded(let s) = $0.event, s.endedAt > s.startedAt else { return nil }
            return WeekItem(kind: .done, title: s.goal, laneID: s.laneID, start: s.startedAt, end: s.endedAt)
        }
    }

    /// The rows of a day's plan that are still ahead at `now`: not done, not over, and on a lane the user still has.
    /// `laneIDs` gives a lane's id for its name. The plan's date is a day of the Gregorian calendar (yyyy-MM-dd).
    public static func planned(_ plan: DayPlan, done: Set<Int>, now: Date, laneIDs: [String: String], calendar: Calendar) -> [WeekItem] {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let day = plan.date.split(separator: "-").map { Int($0) }
        guard day.count == 3, let year = day[0], let month = day[1], let dayOfMonth = day[2] else { return [] }
        return plan.blocks.enumerated().compactMap { row, block in
            guard !done.contains(row), let laneID = laneIDs[block.lane], let minutes = AssistantCheck.minutes(block.start),
                  let start = gregorian.date(from: DateComponents(year: year, month: month, day: dayOfMonth, hour: minutes / 60, minute: minutes % 60))
            else { return nil }
            let end = start.addingTimeInterval(Double(block.minutes * 60))
            return end > now ? WeekItem(kind: .planned, title: block.goal, laneID: laneID, start: start, end: end) : nil
        }
    }

    /// The bricks of ten minutes laid in the seven days from `weekStart`. A block belongs to the day it started on.
    public static func bricks(_ entries: [LogEntry], weekStart: Date, calendar: Calendar) -> Int {
        let from = calendar.startOfDay(for: weekStart)
        guard let to = calendar.date(byAdding: .day, value: 7, to: from) else { return 0 }
        return entries.reduce(0) { sum, entry in
            guard case .blockEnded(let s) = entry.event, s.startedAt >= from, s.startedAt < to else { return sum }
            return sum + s.focusedSeconds / Measures.countedSeconds
        }
    }
}
