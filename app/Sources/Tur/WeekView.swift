import AppKit
import SwiftUI
import TurCore

/// The week: the calendar in grey, the blocks that were done in their lane's colour, today's planned blocks as outlines,
/// and over each day the tickets that are for it. It only shows: nothing here changes the calendar.
/// Here the lanes' colours are the content, so they are on paper.
struct WeekView: View {
    @EnvironmentObject var model: AppModel
    @State var offset = 0                        // weeks from this one
    @State var items: [WeekItem] = []            // the calendar's events and the blocks that were done
    @State var bricks = 0                        // laid in the week on screen
    var fixedNow: Date? = nil                    // the snapshot's moment; nil is the clock
    var live = true                              // false: the snapshot's made-up week is drawn as given

    private static let firstHour = 7, lastHour = 23
    // An hour is high enough to read what is in it, so the hours scroll. A piece is never lower than one line of 12 points.
    private static let hour: CGFloat = 48, head: CGFloat = 82, piece: CGFloat = 20
    private static let letters = ["א", "ב", "ג", "ד", "ה", "ו", "ש"]
    private var gridHeight: CGFloat { CGFloat(Self.lastHour - Self.firstHour) * Self.hour }

    var body: some View {
        TimelineView(.everyMinute) { clock in
            let now = fixedNow ?? clock.date
            let calendar = Calendar.current
            let start = weekStart(now, calendar)
            let slots = WeekGrid.layout(items + planned(now, calendar), weekStart: start, firstHour: Self.firstHour, lastHour: Self.lastHour,
                                        calendar: calendar, minHeight: Double(Self.piece / gridHeight))
            let today = offset == 0 ? calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: now)).day : nil
            VStack(alignment: .leading, spacing: 0) {
                header(start, slots, calendar).padding(.bottom, 16)
                HStack(alignment: .top, spacing: 8) {
                    Color.clear.frame(width: 36, height: 1)
                    ForEach(0..<7, id: \.self) { day in dayHead(day, start, today == day, calendar) }
                }
                ScrollViewReader { hours in
                    ScrollView(.vertical) {
                        // An hour's name is at the middle of its row, on the hour's own line: the days start half a row lower.
                        HStack(alignment: .top, spacing: 8) {
                            self.hours
                            ForEach(0..<7, id: \.self) { day in
                                column(slots.filter { $0.day == day }, now: today == day ? now : nil, calendar)
                                    .frame(height: gridHeight).padding(.vertical, Self.hour / 2)
                            }
                        }
                    }
                    // It opens where the day is: an hour before now, or at eight in a week that is not this one.
                    .onAppear { hours.scrollTo(opensAt(now, calendar), anchor: .top) }
                    .onChange(of: offset) { hours.scrollTo(opensAt(now, calendar), anchor: .top) }
                }
                .overlay { if slots.isEmpty { nothing } }
            }
        }
        .padding(.horizontal, 40).padding(.top, 4).padding(.bottom, 24)
        // The window is 900 by 660 where the screen has room. On a smaller one the day columns get narrower and fewer
        // hours show at once; nothing is cut.
        .frame(minWidth: 560, idealWidth: 900, maxWidth: .infinity, minHeight: 360, idealHeight: 660, maxHeight: .infinity, alignment: .topLeading)
        .onAppear(perform: load)
        .onChange(of: offset) { load() }
        .onChange(of: model.state.block?.id) { load() }       // a block that just ended is on the grid
        .onChange(of: model.state.showCalendar) { load() }
    }

    /// The hour at the top when the window opens.
    private func opensAt(_ now: Date, _ calendar: Calendar) -> Int {
        offset == 0 ? min(max(calendar.component(.hour, from: now) - 1, Self.firstHour), Self.lastHour - 1) : 8
    }

    private func weekStart(_ now: Date, _ calendar: Calendar) -> Date {
        let this = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        return calendar.date(byAdding: .weekOfYear, value: offset, to: this) ?? this
    }

    /// The log and the calendar of the week on screen. The developer tools read neither.
    private func load() {
        guard live, !model.dryRun else { return }
        let calendar = Calendar.current
        let start = weekStart(Date(), calendar)
        let entries = model.eventLog.read().entries
        var found = WeekGrid.done(entries)
        if model.state.showCalendar == true, let end = calendar.date(byAdding: .day, value: 7, to: start) {
            found += model.reminders.events(from: start, to: end).map { WeekItem(kind: .event, title: $0.title, laneID: nil, start: $0.start, end: $0.end) }
        }
        items = found
        bricks = WeekGrid.bricks(entries, weekStart: start, calendar: calendar)
    }

    /// Today's plan, when the assistant made one: the rows still ahead.
    private func planned(_ now: Date, _ calendar: Calendar) -> [WeekItem] {
        guard model.assistantReady, let plan = model.plan else { return [] }
        let ids = Dictionary(model.config.lanes.map { ($0.name, $0.id) }, uniquingKeysWith: { first, _ in first })
        return WeekGrid.planned(plan, done: model.planDone, now: now, laneIDs: ids, calendar: calendar)
    }

    // MARK: The head: which week, what was laid in it, what the colours are, and the way to another week

    private func header(_ start: Date, _ slots: [WeekSlot], _ calendar: Calendar) -> some View {
        let title = offset == 0 ? "השבוע" : (offset == -1 ? "השבוע שעבר" : (offset == 1 ? "השבוע הבא" : (offset < 0 ? "לפני \(-offset) שבועות" : "בעוד \(offset) שבועות")))
        var facts = [range(start, calendar)]
        if bricks > 0 { facts.append(bricks == 1 ? "לבנה אחת" : "\(bricks) לבנים") }
        if offset == 0, model.today.closed > 0 { facts.append(model.today.closed == 1 ? "היום נסגר דבר אחד" : "היום נסגרו \(model.today.closed) מטרות ופתקים") }
        let used = Set(slots.compactMap(\.item.laneID))
        let marks = (slots.contains { $0.item.kind == .planned } ? ["מתוכנן"] : []) + (slots.contains { $0.item.kind == .event } ? ["יומן"] : [])
        return HStack(alignment: .bottom, spacing: 16) {
            Text(title).font(Theme.headline(52)).lineLimit(1).fixedSize()
            Text(facts.joined(separator: " · ")).font(Theme.body(14.5)).foregroundStyle(Theme.paperInk2).lineLimit(1).fixedSize().padding(.bottom, 8)
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {            // with many lanes, or a narrow window, the names give way first
                legend(model.config.lanes.filter { used.contains($0.id) }, marks)
                legend([], marks)
                Color.clear.frame(width: 0, height: 0)
            }
            .padding(.bottom, 8)
            HStack(spacing: 4) {
                if offset != 0 { Button("לחזור לשבוע הזה") { offset = 0 }.buttonStyle(ActButton()).frame(height: 32) }
                arrow("chevron.backward", "לעבור לשבוע הקודם") { offset -= 1 }
                arrow("chevron.forward", "לעבור לשבוע הבא") { offset += 1 }
            }
        }
    }

    /// "6 עד 12 בדצמבר", or with both months when the week crosses one.
    private func range(_ start: Date, _ calendar: Calendar) -> String {
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        func day(_ date: Date) -> String { "\(calendar.component(.day, from: date))" }
        func month(_ date: Date) -> String { "ב" + date.formatted(.dateTime.month(.wide).locale(Locale(identifier: "he"))) }
        let sameMonth = calendar.component(.month, from: start) == calendar.component(.month, from: end)
        return sameMonth ? "\(day(start)) עד \(day(end)) \(month(end))" : "\(day(start)) \(month(start)) עד \(day(end)) \(month(end))"
    }

    private func legend(_ lanes: [Lane], _ marks: [String]) -> some View {
        HStack(spacing: 16) {
            ForEach(lanes) { lane in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3).fill(Color(hex: lane.colorHex)).frame(width: 16, height: 10)
                    Text(lane.name)
                }
            }
            ForEach(marks, id: \.self) { mark in
                HStack(spacing: 6) {
                    if mark == "יומן" {
                        RoundedRectangle(cornerRadius: 3).fill(Theme.paper2).frame(width: 16, height: 10)
                    } else {
                        RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.ink2, lineWidth: 1.6).frame(width: 16, height: 10)
                    }
                    Text(mark)
                }
            }
        }
        .font(Theme.body(12.5)).foregroundStyle(Theme.paperInk2).lineLimit(1).fixedSize()
    }

    private func arrow(_ icon: String, _ says: String, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 32, height: 32)
                .overlay(shape.strokeBorder(Theme.paperLine, lineWidth: 1)).contentShape(shape)
        }
        .buttonStyle(.plain).help(says).accessibilityLabel(says)
    }

    // MARK: A day: its name, and the tickets that are for it

    private func dayHead(_ day: Int, _ start: Date, _ today: Bool, _ calendar: Calendar) -> some View {
        let date = calendar.date(byAdding: .day, value: day, to: start) ?? start
        let tickets = model.items.filter { $0.due.map { calendar.isDate($0, inSameDayAs: date) } ?? false }
        let rows = tickets.count > 3 ? Array(tickets.prefix(2)) : tickets
        let name = Self.letters[(calendar.component(.weekday, from: date) + 6) % 7] + "׳ \(calendar.component(.day, from: date))"
        return VStack(alignment: .leading, spacing: 4) {
            Text(name).font(Theme.body(13, bold: true)).foregroundStyle(today ? Theme.paper : Theme.ink)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(today ? Theme.ink : .clear, in: RoundedRectangle(cornerRadius: 6))
                .padding(.leading, -6)
                .accessibilityAddTraits(today ? .isSelected : [])
            ForEach(rows, id: \.id) { item in
                let row = HStack(spacing: 5) {
                    Circle().strokeBorder(Theme.paperInk2, lineWidth: 1.2).frame(width: 12, height: 12)
                    Text(item.title).font(Theme.body(12)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                // Between blocks a ticket is the way into a block on it, as in the waiting window.
                if model.state.block == nil {
                    Button { begin(item) } label: { row }.buttonStyle(.plain).help(item.title).accessibilityHint("להתחיל על זה בלוק")
                } else {
                    row.help(item.title)
                }
            }
            if tickets.count > rows.count {
                Text("ועוד \(tickets.count - rows.count)").font(Theme.body(12)).foregroundStyle(Theme.paperInk2).padding(.leading, 17)
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.head, maxHeight: Self.head, alignment: .topLeading)
    }

    /// The ticket becomes the goal on the start card, on its own lane when it is in one. Nothing starts by itself.
    private func begin(_ item: Reminders.Item) {
        if let lane = model.config.lanes.first(where: { $0.list == item.list }) { model.pick(lane) }
        model.goal = item.title
        model.windows.close("week")
        MenuBar.current?.open()
    }

    // MARK: The hours, and what sits on them

    /// Every hour is named, at its own line, beside the first day. A row is the half hour before the line and the half after it.
    private var hours: some View {
        VStack(spacing: 0) {
            ForEach(Self.firstHour...Self.lastHour, id: \.self) { h in
                Text("\(h)").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(Theme.paperInk2)
                    .frame(width: 36, height: Self.hour, alignment: .trailing)
                    .id(h)
            }
        }
        .accessibilityHidden(true)
    }

    private func column(_ slots: [WeekSlot], now: Date?, _ calendar: Calendar) -> some View {
        GeometryReader { box in
            ZStack(alignment: .topLeading) {
                if now != nil { Theme.paper2.opacity(0.55) }
                ForEach(0...(Self.lastHour - Self.firstHour), id: \.self) { h in
                    Rectangle().fill(Theme.paperLine).frame(height: 1).padding(.top, CGFloat(h) * Self.hour)
                }
                ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
                    let width = box.size.width / CGFloat(slot.columns)
                    block(slot, width: width - (slot.columns > 1 ? 2 : 0), height: slot.height * gridHeight - 2)
                        .padding(.leading, width * CGFloat(slot.column))
                        .padding(.top, slot.top * gridHeight + 1)
                }
                if let now, let line = nowLine(now, calendar) {
                    Rectangle().fill(Theme.ink).frame(height: 2)
                        .overlay(alignment: .leading) { Circle().fill(Theme.ink).frame(width: 8, height: 8).padding(.leading, -3) }
                        .padding(.horizontal, -4).padding(.top, line - 1)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: box.size.width, height: gridHeight, alignment: .topLeading)
        }
    }

    /// How far down the visible hours the moment is; nil outside them.
    private func nowLine(_ now: Date, _ calendar: Calendar) -> CGFloat? {
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        let hours = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60 - Double(Self.firstHour)
        return hours >= 0 && hours <= Double(Self.lastHour - Self.firstHour) ? CGFloat(hours) * Self.hour : nil
    }

    /// A piece of the grid says what it is. A block: its goal, or its lane's name when it had none, and its minutes;
    /// several blocks of one lane drawn as one: how many, and their minutes together. An event: its title and when it starts.
    /// One line that is cut with an ellipsis, or two when the piece is high enough; the whole of it is in the hover.
    private func block(_ slot: WeekSlot, width: CGFloat, height: CGFloat) -> some View {
        let item = slot.item
        let lane = item.laneID.flatMap { id in model.config.lanes.first { $0.id == id } }
        let color = lane.map { Color(hex: $0.colorHex) } ?? Theme.ink2
        let shape = RoundedRectangle(cornerRadius: 4)
        let ink: Color = item.kind == .event ? Theme.paperInk2 : (item.kind == .done ? (lane.map { Theme.onWall($0.colorHex) } ?? Theme.paper) : Theme.ink)
        let starts = item.start.formatted(date: .omitted, time: .shortened)
        let minutes = slot.minutes == 1 ? "דקה" : "\(slot.minutes) דק׳"
        let title = item.kind == .event ? item.title : (slot.count > 1 ? "\(slot.count) בלוקים" : (item.title.isEmpty ? (lane?.name ?? "בלוק") : item.title))
        let fact = item.kind == .event ? starts : minutes
        let kind = item.kind == .event ? "ביומן" : (item.kind == .done ? (lane?.name ?? "בלוק") : "מתוכנן, " + (lane?.name ?? "בלוק"))
        let whole = [kind, item.title, starts + " עד " + item.end.formatted(date: .omitted, time: .shortened), item.kind == .event ? "" : minutes]
            .filter { !$0.isEmpty }.joined(separator: ", ")
        return ZStack(alignment: .topLeading) {
            switch item.kind {
            case .event: shape.fill(Theme.paper2)
            case .done: shape.fill(color)
            case .planned: shape.fill(Theme.paper).overlay(shape.strokeBorder(color, lineWidth: 1.6))
            }
            Group {
                if height >= 36 {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).font(Theme.medium(12)).lineLimit(1)
                        Text(fact).font(Theme.body(11)).opacity(0.8).lineLimit(1)
                    }
                    .padding(.top, 3)
                } else {
                    HStack(spacing: 4) {
                        Text(title).font(Theme.medium(12)).lineLimit(1)
                        Text(fact).font(Theme.body(11)).opacity(0.8).lineLimit(1).fixedSize().layoutPriority(1)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: max(width, 0), height: height)
        .clipShape(shape)
        .help(whole)
        .accessibilityElement()
        .accessibilityLabel(whole)
    }

    /// A week with nothing on it: one line, and the calendar when it is still off.
    private var nothing: some View {
        VStack(spacing: 12) {
            Text(offset > 0 ? "עוד אין כלום בשבוע הזה" : "אין בלוקים בשבוע הזה").font(Theme.body(15)).foregroundStyle(Theme.ink2)
            if model.state.showCalendar != true {
                Button("להציג כאן את היומן") { model.turnCalendarOn() }.buttonStyle(TurButton(small: true, quiet: true))
            }
        }
        .padding(24).background(Theme.paper, in: RoundedRectangle(cornerRadius: 12))
    }
}
