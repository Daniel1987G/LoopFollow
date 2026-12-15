// LoopFollow
// CalendarTask.swift

import EventKit
import Foundation

extension MainViewController {
    func scheduleCalendarTask(initialDelay: TimeInterval = 15) {
        let startTime = Date().addingTimeInterval(initialDelay)
        TaskScheduler.shared.scheduleTask(id: .calendarWrite, nextRun: startTime) { [weak self] in
            guard let self = self else { return }
            self.calendarTaskAction()
        }
    }

    func calendarTaskAction() {
        applyHubModeLimits()
        if !HubClient.shared.isHubMode,
           Storage.shared.writeCalendarEvent.value,
           !Storage.shared.calendarIdentifier.value.isEmpty
        {
            writeCalendar()
        }

        TaskScheduler.shared.rescheduleTask(id: .calendarWrite, to: Date().addingTimeInterval(30))
    }
}


/// Calendar estimates are independent of device alarms and include grace.
enum ReplacementCalendarPlan {
    enum Kind: String, CaseIterable {
        case sensor, patch
        var type: InfoType { self == .sensor ? .sage : .cage }
        var title: String { self == .sensor ? "Sensorwechsel" : "Patchwechsel" }
    }
    enum Slot: String, CaseIterable {
        case advance, expiry
        var offset: TimeInterval { self == .advance ? -86400 : 0 }
        var suffix: String { self == .advance ? " in 24 Stunden" : " fällig" }
    }
    static let alerts: [TimeInterval] = [-3600, 0]
    static func date(kind: Kind, slot: Slot, insertTime: TimeInterval, now: Date) -> Date? {
        guard insertTime.isFinite, insertTime > 0, insertTime <= now.timeIntervalSince1970,
              let limits = GermanInfoDisplay.hours(for: kind.type) else { return nil }
        let date = Date(timeIntervalSince1970: insertTime + limits.total * 3600 + slot.offset)
        return date > now ? date : nil
    }
    /// Both appointments show the same final expiry in the phone's local time zone.
    static func expiryText(_ expiry: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "dd.MM.yyyy HH:mm"
        return formatter.string(from: expiry)
    }

    static func eventTitle(kind: Kind, slot: Slot, expiry: Date, timeZone: TimeZone = .current) -> String {
        "\(kind.title)\(slot.suffix) · Ende \(expiryText(expiry, timeZone: timeZone))"
    }

    static func marker(_ kind: Kind, _ slot: Slot) -> URL {
        URL(string: "loopfollow://replacement-calendar/\(kind.rawValue)/\(slot.rawValue)")!
    }
    static func owns(_ url: URL?) -> Bool {
        guard let url else { return false }
        return Kind.allCases.contains { kind in
            Slot.allCases.contains { marker(kind, $0) == url }
        }
    }
}

@MainActor
enum ReplacementCalendar {
    private static let store = EKEventStore()
    private static var permitted: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    static func refresh() {
        let s = Storage.shared
        guard permitted, s.replacementCalendarEnabled.value,
              !s.replacementCalendarIdentifier.value.isEmpty,
              s.replacementCalendarIdentifier.value != s.calendarIdentifier.value,
              let controller = MainViewController.shared else { return }
        if s.replacementSensorEnabled.value { controller.webLoadNSSage() }
        if s.replacementPatchEnabled.value { controller.webLoadNSCage() }
    }

    /// Called only with a successfully decoded insertion timestamp.
    static func sync(_ kind: ReplacementCalendarPlan.Kind, insertTime: TimeInterval) {
        let s = Storage.shared
        let now = Date()
        let id = s.replacementCalendarIdentifier.value
        guard permitted, s.replacementCalendarEnabled.value,
              (kind == .sensor ? s.replacementSensorEnabled.value : s.replacementPatchEnabled.value),
              !id.isEmpty, id != s.calendarIdentifier.value,
              let calendar = store.calendar(withIdentifier: id), calendar.allowsContentModifications,
              let expiry = ReplacementCalendarPlan.date(kind: kind, slot: .expiry, insertTime: insertTime, now: now)
        else { return }
        let events = upcoming(calendar, now: now)
        for slot in ReplacementCalendarPlan.Slot.allCases {
            let marker = ReplacementCalendarPlan.marker(kind, slot)
            let owned = events.filter { $0.url == marker }
            guard let start = ReplacementCalendarPlan.date(kind: kind, slot: slot, insertTime: insertTime, now: now) else {
                remove(owned)
                continue
            }
            let zone = TimeZone.current
            let title = ReplacementCalendarPlan.eventTitle(kind: kind, slot: slot, expiry: expiry, timeZone: zone)
            let end = start.addingTimeInterval(900)
            let expiryText = ReplacementCalendarPlan.expiryText(expiry, timeZone: zone)
            let notes = "Voraussichtliches endgültiges Ende: \(expiryText) Uhr (\(zone.identifier)).\nEinschließlich Kulanzzeit. Tatsächlichen Geräteablauf und bestehende Alarme beachten."
            let event = owned.first(where: { $0.startDate == start }) ?? owned.first ?? EKEvent(eventStore: store)
            let alarms = event.alarms ?? []
            let matches = event.eventIdentifier != nil && event.title == title && event.notes == notes &&
                event.startDate == start && event.endDate == end && !event.isAllDay &&
                alarms.map(\.relativeOffset).sorted() == ReplacementCalendarPlan.alerts &&
                alarms.allSatisfy { $0.absoluteDate == nil }
            do {
                if !matches {
                    event.calendar = calendar
                    event.title = title
                    event.notes = notes
                    event.url = marker
                    event.startDate = start
                    event.endDate = end
                    event.isAllDay = false
                    event.alarms = ReplacementCalendarPlan.alerts.map { EKAlarm(relativeOffset: $0) }
                    try store.save(event, span: .thisEvent, commit: true)
                }
                remove(owned.filter { $0 !== event })
            } catch {
                LogManager.shared.log(category: .calendar, message: "Replacement calendar save failed: \(error.localizedDescription)")
            }
        }
    }

    static func clear(_ id: String, kind: ReplacementCalendarPlan.Kind? = nil) {
        guard permitted, !id.isEmpty, let calendar = store.calendar(withIdentifier: id),
              calendar.allowsContentModifications else { return }
        remove(upcoming(calendar, now: Date()).filter { event in
            guard let kind else { return true }
            return ReplacementCalendarPlan.Slot.allCases.contains {
                event.url == ReplacementCalendarPlan.marker(kind, $0)
            }
        })
    }

    private static func upcoming(_ calendar: EKCalendar, now: Date) -> [EKEvent] {
        let predicate = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(30 * 86400), calendars: [calendar])
        return store.events(matching: predicate).filter { $0.startDate > now && ReplacementCalendarPlan.owns($0.url) }
    }

    private static func remove(_ events: [EKEvent]) {
        for event in events {
            do {
                try store.remove(event, span: .thisEvent, commit: true)
            } catch {
                LogManager.shared.log(category: .calendar, message: "Replacement calendar cleanup failed: \(error.localizedDescription)")
            }
        }
    }
}
