// LoopFollow
// InfoColoringTests.swift

import Foundation
@testable import LoopFollow
import SwiftUI
import Testing

struct InfoColoringTests {
    @Test("German display labels leave other info types unchanged")
    func germanLabels() {
        #expect(GermanInfoDisplay.label(for: .battery) == "iPhone-Akku")
        #expect(GermanInfoDisplay.label(for: .sage) == "Sensor")
        #expect(GermanInfoDisplay.label(for: .cage) == "Patch")
        #expect(GermanInfoDisplay.label(for: .pumpBattery) == nil)
    }

    @Test("G7 regular time, warning boundaries, grace and expiry")
    func germanSensorLifetime() {
        let lifetime = GermanInfoDisplay.lifetime
        #expect(lifetime(.sage, 7)?.color == .green)
        #expect(lifetime(.sage, 8)?.text == "2d 0h")
        #expect(lifetime(.sage, 8)?.color == .yellow)
        #expect(lifetime(.sage, 9)?.color == .yellow)
        #expect(lifetime(.sage, 9.25)?.text == "18h 0m")
        #expect(lifetime(.sage, 9.25)?.color == .red)
        #expect(lifetime(.sage, 10)?.text == "12h 0m*")
        #expect(lifetime(.sage, 10.25)?.text == "6h 0m*")
        #expect(lifetime(.sage, 10.25)?.color == .red)
        #expect(lifetime(.sage, 10.5)?.text == "Abgelaufen")
        #expect(lifetime(.sage, 11)?.color == .red)
    }

    @Test("Medtrum extended patch 112-hour display duration and separate 8-hour grace")
    func germanPatchLifetime() {
        let lifetime = GermanInfoDisplay.lifetime
        #expect(lifetime(.cage, 0)?.text == "4d 16h")
        #expect(lifetime(.cage, 3)?.color == .green)
        #expect(lifetime(.cage, 76.0 / 24)?.text == "1d 12h")
        #expect(lifetime(.cage, 76.0 / 24)?.color == .yellow)
        #expect(lifetime(.cage, 88.0 / 24)?.text == "1d 0h")
        #expect(lifetime(.cage, 88.0 / 24)?.color == .red)
        #expect(lifetime(.cage, (96.0 - 8.0 / 60) / 24)?.text == "16h 8m")
        #expect(lifetime(.cage, (96.0 - 8.0 / 60) / 24)?.color == .red)
        #expect(lifetime(.cage, 111.5 / 24)?.text == "30m")
        #expect(lifetime(.cage, 112.0 / 24)?.text == "8h 0m*")
        #expect(lifetime(.cage, 116.0 / 24)?.text == "4h 0m*")
        #expect(lifetime(.cage, 116.0 / 24)?.color == .red)
        #expect(lifetime(.cage, 5)?.text == "Abgelaufen")
        #expect(lifetime(.cage, 5.1)?.color == .red)
    }

    @Test("Minute display for sensor and patch before and during grace")
    func germanLifetimeMinuteDisplay() {
        let lifetime = GermanInfoDisplay.lifetime
        #expect(lifetime(.sage, (240 - 11.7) / 24)?.text == "11h 42m")
        #expect(lifetime(.sage, (252 - 11.7) / 24)?.text == "11h 42m*")
        #expect(lifetime(.sage, (252 - 0.7) / 24)?.text == "42m*")
        #expect(lifetime(.sage, (252 - 0.5 / 60) / 24)?.text == "<1m*")
        #expect(lifetime(.cage, (112 - 0.7) / 24)?.text == "42m")
        #expect(lifetime(.cage, (120 - 0.5 / 60) / 24)?.text == "<1m*")
        #expect(lifetime(.cage, (120 - 1.25) / 24)?.text == "1h 15m*")
        #expect(lifetime(.cage, 120.0 / 24)?.text == "Abgelaufen")
    }

    @Test("Deadlines come from insertion time and switch to grace at the regular expiry")
    func germanLifetimeDeadlines() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let insert = start.timeIntervalSince1970
        for (type, regular, total) in [(InfoType.sage, 240.0, 252.0), (.cage, 112.0, 120.0)] {
            let regularEnd = start.addingTimeInterval(regular * 3600)
            let finalEnd = start.addingTimeInterval(total * 3600)
            let before = GermanInfoDisplay.datedLifetime(for: type, insertTime: insert, at: regularEnd.addingTimeInterval(-60))
            #expect(before?.endDate == regularEnd)
            #expect(before?.regularEndDate == regularEnd)
            #expect(before?.finalEndDate == finalEnd)
            let kind: ReplacementCalendarPlan.Kind = type == .sage ? .sensor : .patch
            #expect(before?.finalEndDate == ReplacementCalendarPlan.date(kind: kind, slot: .expiry, insertTime: insert, now: start))
            #expect(before?.lifetime.text == "1m")
            let grace = GermanInfoDisplay.datedLifetime(for: type, insertTime: insert, at: regularEnd)
            #expect(grace?.endDate == finalEnd)
            #expect(grace?.regularEndDate == regularEnd)
            #expect(grace?.finalEndDate == finalEnd)
            #expect(grace?.lifetime.text.hasSuffix("*") == true)
            #expect(grace?.lifetime.color == .red)
            let expired = GermanInfoDisplay.datedLifetime(for: type, insertTime: insert, at: finalEnd)
            #expect(expired?.endDate == finalEnd)
            #expect(expired?.regularEndDate == regularEnd)
            #expect(expired?.finalEndDate == finalEnd)
            #expect(expired?.lifetime.text == "Abgelaufen")
        }
        #expect(GermanInfoDisplay.datedLifetime(for: .sage, insertTime: 0, at: start) == nil)
        #expect(GermanInfoDisplay.datedLifetime(for: .cage, insertTime: .nan, at: start) == nil)
        #expect(GermanInfoDisplay.datedLifetime(for: .sage, insertTime: insert + 1, at: start) == nil)
        #expect(GermanInfoDisplay.datedLifetime(for: .iage, insertTime: insert, at: start) == nil)
    }

    @Test("Deadline uses German date format and the chosen time zone")
    func germanDeadlineText() throws {
        let formatter = ISO8601DateFormatter()
        let end = try #require(formatter.date(from: "2026-12-09T10:23:00Z"))
        let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
        let utc = try #require(TimeZone(secondsFromGMT: 0))
        #expect(GermanInfoDisplay.endText(for: end, at: end.addingTimeInterval(-60), timeZone: berlin) == "09.12. 11:23")
        #expect(GermanInfoDisplay.endText(for: end, at: end, timeZone: berlin) == "09.12. 11:23")
        #expect(GermanInfoDisplay.endText(for: end, at: end, timeZone: utc) == "09.12. 10:23")
        let summer = try #require(formatter.date(from: "2026-07-09T10:23:00Z"))
        #expect(GermanInfoDisplay.endText(for: summer, at: summer, timeZone: berlin) == "09.07. 12:23")
    }

    @Test("Replacement calendar uses the final expiry including grace")
    func replacementCalendarDates() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for (kind, hours) in [(ReplacementCalendarPlan.Kind.sensor, 252.0), (.patch, 120.0)] {
            let insert = start.timeIntervalSince1970
            let expiry = start.addingTimeInterval(hours * 3600)
            let advance = expiry.addingTimeInterval(-86400)
            #expect(ReplacementCalendarPlan.date(kind: kind, slot: .advance, insertTime: insert, now: start) == advance)
            #expect(ReplacementCalendarPlan.date(kind: kind, slot: .expiry, insertTime: insert, now: start) == expiry)
            #expect(ReplacementCalendarPlan.date(kind: kind, slot: .advance, insertTime: insert, now: advance) == nil)
            #expect(ReplacementCalendarPlan.date(kind: kind, slot: .expiry, insertTime: insert, now: expiry) == nil)
            #expect(ReplacementCalendarPlan.date(kind: kind, slot: .expiry, insertTime: 0, now: start) == nil)
            #expect(ReplacementCalendarPlan.date(kind: kind, slot: .expiry, insertTime: insert + 1, now: start) == nil)
        }
        #expect(ReplacementCalendarPlan.alerts == [-3600, 0])
        #expect(!ReplacementCalendarPlan.owns(nil))
        #expect(!ReplacementCalendarPlan.owns(URL(string: "https://example.com")))
        #expect(ReplacementCalendarPlan.owns(ReplacementCalendarPlan.marker(.sensor, .advance)))
    }

    @Test("Both replacement appointments show the final expiry in local time")
    func replacementCalendarTitles() throws {
        let formatter = ISO8601DateFormatter()
        let expiry = try #require(formatter.date(from: "2026-12-17T04:33:00Z"))
        let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
        let utc = try #require(TimeZone(secondsFromGMT: 0))
        #expect(ReplacementCalendarPlan.eventTitle(kind: .sensor, slot: .advance, expiry: expiry, timeZone: berlin) == "Sensorwechsel in 24 Stunden · Ende 17.12.2026 05:33")
        #expect(ReplacementCalendarPlan.eventTitle(kind: .sensor, slot: .expiry, expiry: expiry, timeZone: berlin) == "Sensorwechsel fällig · Ende 17.12.2026 05:33")
        #expect(ReplacementCalendarPlan.eventTitle(kind: .patch, slot: .advance, expiry: expiry, timeZone: utc) == "Patchwechsel in 24 Stunden · Ende 17.12.2026 04:33")
        #expect(ReplacementCalendarPlan.eventTitle(kind: .patch, slot: .expiry, expiry: expiry, timeZone: berlin) == "Patchwechsel fällig · Ende 17.12.2026 05:33")
        let summer = try #require(formatter.date(from: "2026-07-17T04:33:00Z"))
        #expect(ReplacementCalendarPlan.expiryText(summer, timeZone: berlin) == "17.07.2026 06:33")
    }

    @Test("Missing or invalid ages do not invent remaining time")
    func germanUnknownLifetime() {
        #expect(GermanInfoDisplay.lifetime(for: .sage, ageDays: nil) == nil)
        #expect(GermanInfoDisplay.lifetime(for: .cage, ageDays: -1) == nil)
        #expect(GermanInfoDisplay.lifetime(for: .sage, ageDays: .nan) == nil)
        #expect(GermanInfoDisplay.lifetime(for: .cage, ageDays: .infinity) == nil)
        #expect(GermanInfoDisplay.lifetime(for: .iage, ageDays: 2) == nil)
    }

    @Test("disabled coloring returns nil regardless of value")
    func disabledReturnsNil() {
        let coloring = InfoColoring(enabled: false, warning: 30, urgent: 15)
        #expect(coloring.color(for: 5, direction: .below) == nil)
    }

    @Test("below: battery warn 30 / urgent 15, in-range is green")
    func belowDirection() {
        let coloring = InfoColoring(enabled: true, warning: 30, urgent: 15)
        #expect(coloring.color(for: 40, direction: .below) == .green)
        #expect(coloring.color(for: 30, direction: .below) == .yellow)
        #expect(coloring.color(for: 25, direction: .below) == .yellow)
        #expect(coloring.color(for: 15, direction: .below) == .red)
        #expect(coloring.color(for: 10, direction: .below) == .red)
    }

    @Test("above: SAGE warn 8 / urgent 9.5, in-range is green")
    func aboveDirection() {
        let coloring = InfoColoring(enabled: true, warning: 8, urgent: 9.5)
        #expect(coloring.color(for: 6, direction: .above) == .green)
        #expect(coloring.color(for: 8, direction: .above) == .yellow)
        #expect(coloring.color(for: 8.5, direction: .above) == .yellow)
        #expect(coloring.color(for: 9.5, direction: .above) == .red)
        #expect(coloring.color(for: 12, direction: .above) == .red)
    }

    @Test("nil thresholds are green when enabled")
    func nilThresholds() {
        let coloring = InfoColoring(enabled: true, warning: nil, urgent: nil)
        #expect(coloring.color(for: 999, direction: .above) == .green)
    }

    @Test("only urgent set still colors red, otherwise green")
    func onlyUrgent() {
        let coloring = InfoColoring(enabled: true, warning: nil, urgent: 15)
        #expect(coloring.color(for: 20, direction: .below) == .green)
        #expect(coloring.color(for: 15, direction: .below) == .red)
    }

    @Test("pump reservoir colors on the way down, and a capped 50+ reads green")
    func pumpReservoir() throws {
        let config = try #require(InfoType.pump.colorConfig)
        let coloring = InfoColoring(enabled: true, warning: config.defaultWarning, urgent: config.defaultUrgent)
        #expect(coloring.color(for: 50, direction: config.direction) == .green)
        #expect(coloring.color(for: 20, direction: config.direction) == .yellow)
        #expect(coloring.color(for: 10, direction: config.direction) == .red)
    }

    @Test("thresholds that need decimals get a fractional step")
    func fractionalSteps() {
        #expect(InfoType.recBolus.colorConfig?.step == 0.1)
        #expect(InfoType.iob.colorConfig?.step == 0.5)
        #expect(InfoType.sage.colorConfig?.fractionDigits == 1)
        #expect(InfoType.cob.colorConfig?.fractionDigits == 0)
    }

    @Test("non-numeric rows are not colorable")
    func notColorable() {
        #expect(InfoType.basal.isColorable == false)
        #expect(InfoType.minMax.isColorable == false)
        #expect(InfoType.pump.isColorable)
    }
}
