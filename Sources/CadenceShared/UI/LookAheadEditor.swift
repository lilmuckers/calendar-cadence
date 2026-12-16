import CadenceCore
import SwiftUI

/// The "how far ahead" setting: a number of days, this week, or a number of weeks, and what a week
/// is. Shared by the Mac's Calendars tab and the iPhone's Calendars screen; drop it inside a grouped `Form`.
struct LookAheadEditor: View {
    @Binding var lookAhead: LookAhead
    /// On the phone while paired: the Mac's setting, shown but not editable here.
    var readOnly = false

    var body: some View {
        Section {
            Picker("Load meetings for", selection: $lookAhead.mode) {
                ForEach(LookAhead.Mode.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            switch lookAhead.mode {
            case .days:
                Stepper(value: $lookAhead.days, in: LookAhead.dayRange) {
                    Text(lookAhead.days == 1 ? "1 day (today)" : "\(lookAhead.days) days, including today")
                }
            case .thisWeek:
                EmptyView()
            case .weeks:
                Stepper(value: $lookAhead.weeks, in: LookAhead.weekRange) {
                    Text("\(lookAhead.weeks) weeks, including this one")
                }
            }
            if lookAhead.mode != .days {
                Picker("A week runs", selection: $lookAhead.week) {
                    ForEach(WeekSpan.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
        } header: {
            Text("How far ahead")
        } footer: {
            Text("Cadence loads \(lookAhead.summary). Anything further off stays out of sight, so next week's holiday doesn't follow you around. Invitations have their own setting."
                 + (lookAhead.mode != .days && lookAhead.week == .mondayToFriday ? " At the weekend, \"this week\" means the coming one." : ""))
                .foregroundStyle(.secondary)
        }
        .disabled(readOnly)
    }
}
