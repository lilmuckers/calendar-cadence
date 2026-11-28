import Foundation

/// The MCP tools for the user's own meeting notes. Reading is free; appending only changes Cadence's
/// own data, so (like enrichments) it needs no approval card.
public enum NoteTools {
    public static let names: Set<String> = ["get_meeting_notes", "list_meeting_notes", "append_meeting_note"]

    public struct Outcome: Sendable {
        public var result: JSONValue
        /// The note that changed (save it, refresh the drawer, sync the phone, emit notes.saved).
        public var saved: MeetingNote?
    }

    /// What the tools need from the app.
    public struct Context {
        /// A loaded meeting by id (nil when unknown or hidden from assistants).
        public var meeting: (String) -> Meeting?
        /// The meeting in progress now, if any (the default for get and append).
        public var current: Meeting?
        /// Calendars whose meetings get notes by default.
        public var calendarDefaults: Set<String>
        /// Calendars hidden from assistants: their notes are out of reach.
        public var hiddenCalendar: (String) -> Bool

        public init(meeting: @escaping (String) -> Meeting?, current: Meeting?, calendarDefaults: Set<String>,
                    hiddenCalendar: @escaping (String) -> Bool = { _ in false }) {
            self.meeting = meeting
            self.current = current
            self.calendarDefaults = calendarDefaults
            self.hiddenCalendar = hiddenCalendar
        }
    }

    public static func call(_ name: String, _ a: [String: JSONValue], book: inout NotesBook, context ctx: Context,
                            now: Date = Date()) throws -> Outcome {
        let visible = book.notes.values.filter { !ctx.hiddenCalendar($0.calendarID) }
        let givenID = a["meeting_id"]?.stringValue?.trimmingCharacters(in: .whitespaces).nilIfEmpty

        switch name {
        case "get_meeting_notes":
            if let id = givenID {
                let m = ctx.meeting(id)
                let note = book.notes[id].flatMap { ctx.hiddenCalendar($0.calendarID) ? nil : $0 }
                guard m != nil || note != nil else { throw unknown(id) }
                return Outcome(result: dto(note: note, meeting: m, book: book, ctx: ctx), saved: nil)
            }
            if let m = ctx.current {
                return Outcome(result: dto(note: book.notes[m.id], meeting: m, book: book, ctx: ctx), saved: nil)
            }
            guard let latest = visible.filter({ !$0.isEmpty && $0.start <= now }).max(by: { $0.start < $1.start })
                ?? visible.filter({ !$0.isEmpty }).max(by: { $0.start < $1.start }) else {
                throw MCPToolError("No meeting is in progress and there are no saved meeting notes.")
            }
            return Outcome(result: dto(note: latest, meeting: ctx.meeting(latest.meetingID), book: book, ctx: ctx), saved: nil)

        case "list_meeting_notes":
            let from = try date(a["from"])
            let to = try date(a["to"], endOfDay: true)
            let list = visible.filter { n in !n.isEmpty && (from.map { n.end > $0 } ?? true) && (to.map { n.start < $0 } ?? true) }
                .sorted { $0.start > $1.start }
            return Outcome(result: ["notes": .array(list.map { n in
                ["meeting_id": .string(n.meetingID), "title": .string(n.title),
                 "start": .string(MeetingDTO.format(n.start)), "end": .string(MeetingDTO.format(n.end)),
                 "updated": .string(MeetingDTO.format(n.updated)), "characters": .number(Double(n.markdown.count))]
            })], saved: nil)

        case "append_meeting_note":
            guard let text = a["text"]?.stringValue, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw MCPToolError("text is required.")
            }
            let note: MeetingNote
            if let id = givenID {
                if let m = ctx.meeting(id) {
                    note = try book.append(text, to: m, now: now)
                } else if let existing = book.notes[id], !ctx.hiddenCalendar(existing.calendarID) {
                    note = try book.append(text, meetingID: id, now: now)
                } else {
                    throw unknown(id)
                }
            } else if let m = ctx.current {
                note = try book.append(text, to: m, now: now)
            } else {
                throw MCPToolError("No meeting is in progress; pass meeting_id.")
            }
            return Outcome(result: ["done": true, "notes": dto(note: note, meeting: ctx.meeting(note.meetingID), book: book, ctx: ctx)],
                           saved: note)

        default:
            throw MCPToolError("Unknown tool \(name).")
        }
    }

    static func dto(note: MeetingNote?, meeting m: Meeting?, book: NotesBook, ctx: Context) -> JSONValue {
        let id = m?.id ?? note?.meetingID ?? ""
        let enabled = m.map { book.isEnabled($0, calendarDefaults: ctx.calendarDefaults) } ?? (book.overrides[id] ?? (note != nil))
        return [
            "meeting_id": .string(id),
            "title": .string(m?.title ?? note?.title ?? ""),
            "start": .string(MeetingDTO.format(m?.start ?? note?.start ?? .distantPast)),
            "end": .string(MeetingDTO.format(m?.end ?? note?.end ?? .distantPast)),
            "enabled": .bool(enabled),
            "markdown": .string(note?.markdown ?? ""),
            "updated": note.map { .string(MeetingDTO.format($0.updated)) } ?? .null,
        ]
    }

    /// The event assistants get each time the notes are saved.
    public static func savedEvent(_ note: MeetingNote) -> MCPEvent {
        MCPEvent(type: "notes.saved", message: "Meeting notes saved (\(note.title))",
                 data: ["meeting_id": .string(note.meetingID), "updated": .string(MeetingDTO.format(note.updated))])
    }

    private static func unknown(_ id: String) -> MCPToolError {
        MCPToolError("No meeting or notes with id \(id). Get ids from get_agenda or list_meeting_notes.")
    }

    /// "2026-11-18" (whole day) or an ISO 8601 date-time.
    static func date(_ v: JSONValue?, endOfDay: Bool = false) throws -> Date? {
        guard let s = v?.stringValue?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if let d = ISO8601DateFormatter().date(from: s) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        if let d = f.date(from: s) { return endOfDay ? Calendar.current.date(byAdding: .day, value: 1, to: d) : d }
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        if let d = f.date(from: s) { return d }
        throw MCPToolError("Couldn't read the date \"\(s)\". Use ISO 8601, e.g. 2026-11-18 or 2026-11-18T14:00.")
    }

    // MARK: Catalog

    static var tools: [MCPTool] {
        let optionalMeeting: JSONValue = ["type": "string", "description": "A meeting id from get_agenda or list_meeting_notes. Defaults to the meeting in progress."]
        return [
            MCPTool(name: "get_meeting_notes", title: "Read meeting notes",
                    description: "The markdown notes the user typed for a meeting in Cadence's drawer. Defaults to the meeting in progress, else the latest meeting with notes. Mentions of attendees are mailto links. enabled says whether notes are switched on for it.",
                    inputSchema: MCPCatalog.schema(["meeting_id": optionalMeeting]), isAction: false),
            MCPTool(name: "list_meeting_notes", title: "List meeting notes",
                    description: "Meetings the user has written notes for (kept 90 days), newest first, without the text; read one with get_meeting_notes.",
                    inputSchema: MCPCatalog.schema(["from": MCPCatalog.date, "to": MCPCatalog.date]), isAction: false),
            MCPTool(name: "append_meeting_note", title: "Add to meeting notes",
                    description: "Add markdown to the end of the user's notes for a meeting, on a new line (it switches notes on for the meeting if they were off). The user sees it in the drawer straight away. Use it for action items, summaries or anything they asked you to note. No confirmation needed.",
                    inputSchema: MCPCatalog.schema([
                        "meeting_id": optionalMeeting,
                        "text": ["type": "string", "description": "Markdown to add."],
                    ], required: ["text"]), isAction: false, writes: true),
        ]
    }
}
