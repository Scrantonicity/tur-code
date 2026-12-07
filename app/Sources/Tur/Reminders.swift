import EventKit
import Foundation
import TurCore

/// Apple Reminders through EventKit. Reminders never leave the main actor: a fetch hands back plain values.
@MainActor
final class Reminders {
    struct Item: Sendable {
        let id: String
        var title: String
        let notes: String?
        let created: Date?
        let list: String
        let url: String?
        var due: Date? = nil
    }

    /// An event in the user's calendar today.
    struct Event: Sendable, Identifiable {
        let id: String
        let title: String
        let start: Date
        let end: Date
    }

    var calendarGranted: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func requestCalendar() async -> Bool {
        let ok = await withCheckedContinuation { (answer: CheckedContinuation<Bool, Never>) in
            store.requestFullAccessToEvents { @Sendable ok, _ in answer.resume(returning: ok) }
        }
        if ok { store.reset() }
        return ok
    }

    /// Today's timed events that have not ended, earliest first. tur only reads the calendar.
    func eventsToday(now: Date = Date()) -> [Event] {
        let dayStart = Calendar.current.startOfDay(for: now)
        guard let dayEnd = Calendar.current.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        return events(from: dayStart, to: dayEnd).filter { $0.end > now }
    }

    /// The timed events between two moments, earliest first: the week window. Nothing is asked of macOS here;
    /// without the user's yes to the calendar there are none.
    func events(from: Date, to: Date) -> [Event] {
        guard calendarGranted else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil))
            .filter { !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }
            .map { Event(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? "", start: $0.startDate, end: $0.endDate) }
    }

    /// Sets or clears the day a reminder is for. `planAlarm`: the time the day's plan gave it, when it did; the alarm
    /// the plan made for that time goes with the time.
    func setDue(id: String, day: Date?, planAlarm: Date? = nil) throws {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { throw CocoaError(.fileNoSuchFile) }
        reminder.dueDateComponents = day.map { Calendar.current.dateComponents([.year, .month, .day], from: $0) }
        dropPlanAlarm(of: reminder, at: planAlarm)
        try store.save(reminder, commit: true)
    }

    /// A time for a reminder: it is due then, with an alarm at that moment, so Reminders notifies on every device,
    /// on the iPhone's Lock Screen too. nil takes the day and the time away.
    /// `was`: the time the plan gave it before. Only the alarm the plan made for that time is taken off; every other
    /// alarm (an early alert, a place) is the user's and stays. An alarm that is already there for `at` is not doubled.
    func setAlarm(id: String, at: Date?, was: Date?) throws {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { throw CocoaError(.fileNoSuchFile) }
        reminder.dueDateComponents = at.map { Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: $0) }
        dropPlanAlarm(of: reminder, at: was)
        if let at, !(reminder.alarms ?? []).contains(where: { PlanAlarms.same($0.absoluteDate, at) }) { reminder.addAlarm(EKAlarm(absoluteDate: at)) }
        try store.save(reminder, commit: true)
    }

    private func dropPlanAlarm(of reminder: EKReminder, at was: Date?) {
        guard let was else { return }
        for alarm in reminder.alarms ?? [] where PlanAlarms.same(alarm.absoluteDate, was) { reminder.removeAlarm(alarm) }
    }

    private let store = EKEventStore()

    var granted: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }
    var undecided: Bool { EKEventStore.authorizationStatus(for: .reminder) == .notDetermined }   // the system's window can still open

    /// The system shows its prompt only while the answer is still open; afterwards this returns the answer.
    func requestAccess() async -> Bool {
        let ok = await withCheckedContinuation { (answer: CheckedContinuation<Bool, Never>) in
            store.requestFullAccessToReminders { @Sendable ok, _ in answer.resume(returning: ok) }
        }
        if ok { store.reset() }
        return ok
    }

    /// The open reminders in the lists with these names.
    func open(in lists: [String]) async -> [Item] {
        guard granted else { return [] }
        let calendars = store.calendars(for: .reminder).filter { lists.contains($0.title) }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: calendars)
        return await withCheckedContinuation { (found: CheckedContinuation<[Item], Never>) in
            _ = store.fetchReminders(matching: predicate) { @Sendable reminders in
                found.resume(returning: (reminders ?? []).map {
                    Item(id: $0.calendarItemIdentifier, title: $0.title ?? "", notes: $0.notes, created: $0.creationDate, list: $0.calendar?.title ?? "", url: $0.url?.absoluteString,
                         due: $0.dueDateComponents.flatMap { Calendar.current.date(from: $0) })
                })
            }
        }
    }

    /// Makes the lists that are missing, finding each by name first.
    func ensure(lists: [String]) {
        for name in lists { _ = try? list(name) }
    }

    /// `due` is a day. `alarm` is a moment: the reminder is due then, with one alarm, as `setAlarm` gives.
    func add(title: String, url: String?, notes: String, list: String, due: Date? = nil, alarm: Date? = nil) throws {
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.notes = notes
        reminder.dueDateComponents = due.map { Calendar.current.dateComponents([.year, .month, .day], from: $0) }
        if let alarm {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: alarm)
            reminder.addAlarm(EKAlarm(absoluteDate: alarm))
        }
        reminder.url = url.flatMap { URL(string: $0) }
        reminder.calendar = try self.list(list)
        try store.save(reminder, commit: true)
    }

    /// New notes, a new list, or both.
    func update(id: String, notes: String? = nil, list: String? = nil) throws {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { throw CocoaError(.fileNoSuchFile) }
        if let notes { reminder.notes = notes }
        if let list { reminder.calendar = try self.list(list) }
        try store.save(reminder, commit: true)
    }

    /// A new title. The notes, with tur's own line and the number in it, stay as they are.
    func rename(id: String, title: String) throws {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { throw CocoaError(.fileNoSuchFile) }
        reminder.title = title
        try store.save(reminder, commit: true)
    }

    /// Crosses a reminder off.
    func complete(id: String) throws {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { throw CocoaError(.fileNoSuchFile) }
        reminder.isCompleted = true
        try store.save(reminder, commit: true)
    }

    private func list(_ name: String) throws -> EKCalendar {
        if let found = store.calendars(for: .reminder).first(where: { $0.title == name && $0.allowsContentModifications }) { return found }
        let made = EKCalendar(for: .reminder, eventStore: store)
        made.title = name
        made.source = store.defaultCalendarForNewReminders()?.source ?? store.sources.first { $0.sourceType == .local }
        try store.saveCalendar(made, commit: true)
        return made
    }
}
