import AppKit
import CadenceCore
import SwiftUI

extension RGBAColor {
    init(_ color: Color) {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .gray
        self.init(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent, alpha: c.alphaComponent)
    }
}

/// Settings → Calendars: the list of labels, each with a colour and a name, plus Add.
struct CalendarLabelsSection: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        Section {
            ForEach($state.prefs.calendarLabels.labels) { $label in
                HStack(spacing: 10) {
                    ColorPicker("", selection: Binding(get: { Color(label.color) }, set: { label.color = RGBAColor($0) }),
                                supportsOpacity: false)
                        .labelsHidden()
                        .fixedSize()
                    TextField("Label", text: $label.name)
                        .textFieldStyle(.plain)
                    Spacer()
                    Text(usage(label.id))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button {
                        state.prefs.calendarLabels.remove(labelID: label.id)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Delete this label. Calendars wearing it lose their label.")
                }
            }
            Button("Add Label") {
                let colors = CalendarLabelSettings.defaultLabels.map(\.color)
                let next = colors[state.prefs.calendarLabels.labels.count % colors.count]
                state.prefs.calendarLabels.labels.append(CalendarLabel(name: "New label", color: next))
            }
        } header: {
            Text("Labels")
        } footer: {
            Text("A short name shown on meetings in the menu, so you can tell Work from Personal whatever your calendars are called. Pick one per calendar with the tag on its row below, or right-click a meeting in the menu. Labels show only when the menu has more than one kind of meeting.")
                .foregroundStyle(.secondary)
        }
    }

    private func usage(_ labelID: String) -> String {
        let n = state.calendars.filter { state.prefs.calendarLabels.assignments[$0.id] == labelID }.count
        return n == 0 ? "" : n == 1 ? "1 calendar" : "\(n) calendars"
    }
}

/// The tag on a calendar's row in Settings: its label's name in colour, or a plain tag icon.
struct CalendarLabelPicker: View {
    @Environment(AppState.self) private var state
    let calendarID: String

    var body: some View {
        let settings = state.prefs.calendarLabels
        let current = settings.label(forCalendar: calendarID)
        Menu {
            CalendarLabelChoices(calendarID: calendarID)
        } label: {
            if let current {
                Text(current.name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(current.color))
            } else {
                Image(systemName: "tag")
                    .foregroundStyle(.secondary)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(current.map { "Label: \($0.name). Click to change." } ?? "Give this calendar a label, like Work or Personal")
    }
}

/// None + each label with a check on the current one; shared by Settings and the right-click menu.
struct CalendarLabelChoices: View {
    @Environment(AppState.self) private var state
    let calendarID: String

    var body: some View {
        let settings = state.prefs.calendarLabels
        let current = settings.assignments[calendarID]
        Button {
            state.setCalendar(calendarID, label: nil)
        } label: {
            if current == nil { Label("No Label", systemImage: "checkmark") } else { Text("No Label") }
        }
        Divider()
        ForEach(settings.labels) { label in
            Button {
                state.setCalendar(calendarID, label: label.id)
            } label: {
                Label { Text(current == label.id ? "\(label.name) ✓" : label.name) } icon: { Image(nsImage: EventActionsMenu.dot(label.color)) }
            }
        }
    }
}

/// Right-click → “Work” Calendar → Label in the menu: relabel the meeting's calendar, or edit the labels.
/// "“Work” Calendar ▸": what changes the whole calendar rather than this meeting (its label, agenda
/// only, kept from assistants), kept apart in the meeting menu so it isn't changed by mistake.
struct CalendarMenu: View {
    @Environment(AppState.self) private var state
    let meeting: Meeting

    var body: some View {
        let id = meeting.calendar.id
        Menu("“\(meeting.calendar.title)” Calendar") {
            CalendarLabelMenu(meeting: meeting)
            Divider()
            Toggle("Agenda Only (Never Alerts)", isOn: Binding(get: { state.isCalendarAgendaOnly(id) },
                                                              set: { state.setCalendar(id, agendaOnly: $0) }))
            if state.prefs.filters.hideDeclined {
                Toggle("Show Declined Meetings", isOn: Binding(get: { state.isCalendarShowingDeclined(id) },
                                                             set: { state.setCalendar(id, showsDeclined: $0) }))
            }
            if state.prefs.mcpEnabled {
                Toggle("Hidden from Assistants", isOn: Binding(get: { state.isCalendarHiddenFromAssistants(id) },
                                                              set: { state.setCalendar(id, hiddenFromAssistants: $0) }))
            }
        }
    }
}

struct CalendarLabelMenu: View {
    @Environment(AppState.self) private var state
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss
    let meeting: Meeting

    var body: some View {
        Menu("Label") {
            CalendarLabelChoices(calendarID: meeting.calendar.id)
            Divider()
            Button("Edit Labels…") {
                state.settingsTab = .calendars
                dismiss()
                DispatchQueue.main.async {
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
            }
        }
    }
}
