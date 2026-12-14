// LoopFollow
// CalendarSettingsView.swift

import EventKit
import SwiftUI

@MainActor
struct CalendarSettingsView: View {
    // MARK: Storage bindings

    @ObservedObject private var writeCalendarEvent = Storage.shared.writeCalendarEvent
    @ObservedObject private var calendarIdentifier = Storage.shared.calendarIdentifier
    @ObservedObject private var watchLine1 = Storage.shared.watchLine1
    @ObservedObject private var watchLine2 = Storage.shared.watchLine2

    @ObservedObject private var replacementEnabled = Storage.shared.replacementCalendarEnabled
    @ObservedObject private var replacementSensor = Storage.shared.replacementSensorEnabled
    @ObservedObject private var replacementPatch = Storage.shared.replacementPatchEnabled
    @ObservedObject private var replacementID = Storage.shared.replacementCalendarIdentifier

    // MARK: Local state

    @State private var calendars: [EKCalendar] = []
    @State private var accessDenied = false

    // MARK: Body

    var body: some View {
        Form {
            // ------------- Calendar write -------------
            if HubClient.shared.isHubMode {
                Section {
                    Label(HubModeLimits.calendarNote, systemImage: "xmark.circle")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }

            Section {
                Toggle("Save BG to Calendar",
                       isOn: $writeCalendarEvent.value)
                    .disabled(accessDenied || HubClient.shared.isHubMode) // prevent use when no access
            } footer: {
                Text("""
                Add the Apple-Calendar complication to your watch or CarPlay \
                to see BG readings. Create a separate calendar (e.g. “Follow”) \
                — this view will **delete** events on the same calendar each time \
                it writes new readings.
                """)
            }

            // ------------- Access / calendar picker -------------
            if accessDenied {
                Text("Calendar access denied")
                    .foregroundColor(.red)
            } else {
                if !calendars.isEmpty {
                    Picker("Calendar",
                           selection: $calendarIdentifier.value)
                    {
                        Text("None").tag("")
                        ForEach(calendars.filter { $0.calendarIdentifier != replacementID.value }, id: \.calendarIdentifier) { cal in
                            Text(cal.title).tag(cal.calendarIdentifier)
                        }
                    }
                }
            }

            Section {
                Toggle("Automatische Kalendereinträge", isOn: $replacementEnabled.value)
                    .disabled(accessDenied)
                    .onChange(of: replacementEnabled.value) { _, enabled in
                        if enabled { ReplacementCalendar.refresh() }
                        else { ReplacementCalendar.clear(replacementID.value) }
                    }
                if replacementEnabled.value {
                    Toggle("Sensor", isOn: $replacementSensor.value)
                        .onChange(of: replacementSensor.value) { _, enabled in
                            if enabled { ReplacementCalendar.refresh() }
                            else { ReplacementCalendar.clear(replacementID.value, kind: .sensor) }
                        }
                    Toggle("Patch", isOn: $replacementPatch.value)
                        .onChange(of: replacementPatch.value) { _, enabled in
                            if enabled { ReplacementCalendar.refresh() }
                            else { ReplacementCalendar.clear(replacementID.value, kind: .patch) }
                        }
                    Picker("Wechselkalender", selection: $replacementID.value) {
                        Text("Bitte auswählen").tag("")
                        ForEach(calendars.filter { $0.calendarIdentifier != calendarIdentifier.value && $0.allowsContentModifications }, id: \.calendarIdentifier) { cal in
                            Text(cal.title).tag(cal.calendarIdentifier)
                        }
                    }
                    .onChange(of: replacementID.value) { old, _ in
                        ReplacementCalendar.clear(old)
                        ReplacementCalendar.refresh()
                    }
                    Button("Jetzt synchronisieren") { ReplacementCalendar.refresh() }
                        .disabled(accessDenied || replacementID.value.isEmpty)
                }
            } header: {
                Text("Sensor & Patch Kalender")
            } footer: {
                Text("Termine 24 Stunden vor und zum geschätzten Ende einschließlich Kulanzzeit (G7: 252 h, Patch: 120 h). Jeweils Erinnerung 1 Stunde vorher und zum Termin. Separater Kalender erforderlich. Im Hub-Modus kann sich die Aktualisierung bei geschlossener App verzögern.")
            }

            // ------------- Template lines -------------
            Section("Calendar Text") {
                TextField("Line 1", text: $watchLine1.value)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)

                TextField("Line 2", text: $watchLine2.value)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
            }

            // ------------- Variable cheat-sheet -------------
            Section("Available Variables") {
                ForEach(variableDescriptions, id: \.self) { desc in
                    Text(desc)
                }
            }
        }
        .task { // runs once on appear
            await requestCalendarAccessAndLoad()
        }
        .preferredColorScheme(Storage.shared.appearanceMode.value.colorScheme)
        .navigationBarTitle("Calendar", displayMode: .inline)
    }

    // MARK: - Helpers

    /// Returns array of “%TOKEN% : Explanation” strings used in the cheat-sheet.
    private var variableDescriptions: [String] {
        [
            "%BG% : Blood-glucose reading",
            "%DIRECTION% : Dexcom trend arrow",
            "%DELTA% : Difference from last reading",
            "%IOB% : Insulin-on-Board",
            "%COB% : Carbs-on-Board",
            "%BASAL% : Current basal U/h",
            "%LOOP% : Loop status symbol",
            "%OVERRIDE% : Active override %",
            "%MINAGO% : Minutes since last reading",
        ]
    }

    /// Ask for calendar permission, then pull the user’s calendars.
    private func requestCalendarAccessAndLoad() async {
        let store = EKEventStore()
        do {
            let granted = try await store.requestFullAccessToEvents()
            accessDenied = !granted
            guard granted else { return }
            calendars = store.calendars(for: .event)
                .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        } catch {
            accessDenied = true
            return
        }

        // If the previously-saved calendar no longer exists, blank it out
        if !calendarIdentifier.value.isEmpty,
           !calendars.contains(where: { $0.calendarIdentifier == calendarIdentifier.value })
        {
            calendarIdentifier.value = ""
        }
        if !replacementID.value.isEmpty,
           !calendars.contains(where: { $0.calendarIdentifier == replacementID.value && $0.allowsContentModifications }) {
            replacementID.value = ""
        }
        ReplacementCalendar.refresh()
    }
}
