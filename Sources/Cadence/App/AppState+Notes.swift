import CadenceCore
import Foundation

/// Meeting notes: the user types them in the drawer; assistants read and append over MCP; the phone mirrors them.
extension AppState {
    func notesEnabled(for m: Meeting) -> Bool {
        !m.isAllDay && notes.book.isEnabled(m, calendarDefaults: prefs.notesCalendarIDs)
    }

    /// Switches notes on or off for this one meeting (the context menu's "Take Notes").
    func setNotes(_ m: Meeting, enabled: Bool) {
        notes.mutate { $0.setEnabled(m, enabled) }
        companion.pushSnapshot()
        if enabled { onShowNotes?(m) }
    }

    func note(for m: Meeting) -> MeetingNote? { notes.book.note(for: m.id) }

    /// Whether there's anything written for `m`.
    func hasNotes(_ m: Meeting) -> Bool { notes.book.nonEmptyNote(for: m.id) != nil }

    /// What the editor holds. Saves, tells the phone and assistants.
    func saveNote(_ m: Meeting, markdown: String) {
        guard notes.mutate({ $0.save(m, markdown: markdown) }), let note = notes.book.note(for: m.id) else { return }
        companion.pushSnapshot()
        emit(NoteTools.savedEvent(note), about: [m])
    }

    /// The meeting the drawer offers notes for: the live one with notes on (latest started), else one
    /// starting within `leadMinutes`.
    func notesFocus(leadMinutes: Double = 5) -> Meeting? {
        let candidates = activeMeetings.filter { !$0.isCanceled && notesEnabled(for: $0) }
        if let live = candidates.filter({ $0.isInProgress(at: now) }).max(by: { $0.start < $1.start }) { return live }
        return candidates.first { $0.start > now && $0.start.timeIntervalSince(now) <= leadMinutes * 60 }
    }

    /// Runs a meeting-notes MCP tool.
    func noteTool(_ name: String, _ arguments: [String: JSONValue]) throws -> JSONValue {
        if name == "append_meeting_note", !prefs.mcpEnrichments {
            throw MCPToolError("The user turned off assistant attachments in Cadence (Settings → Assistants).", kind: .denied)
        }
        let all = meetings + allMeetings + invites
        let ctx = NoteTools.Context(
            meeting: { id in all.first { $0.id == id && !self.isHiddenFromAssistants($0) } },
            current: current.filter { !isHiddenFromAssistants($0) }.max { $0.start < $1.start },
            calendarDefaults: prefs.notesCalendarIDs,
            hiddenCalendar: { self.isCalendarHiddenFromAssistants($0) })
        let outcome = try notes.mutate { book in try NoteTools.call(name, arguments, book: &book, context: ctx) }
        if let saved = outcome.saved {
            companion.pushSnapshot()
            emit(NoteTools.savedEvent(saved), about: all.filter { $0.id == saved.meetingID })
        }
        return outcome.result
    }
}
