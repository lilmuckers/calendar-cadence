import Foundation

// MARK: - Model

/// The user's own markdown notes for one meeting occurrence, typed in the drawer.
/// A copy of the meeting's title and times is kept so a note can be read (and exported) after the
/// meeting has dropped out of the agenda.
public struct MeetingNote: Codable, Equatable, Identifiable, Sendable {
    public var meetingID: String
    public var seriesID: String?
    public var calendarID: String
    public var title: String
    public var start: Date
    public var end: Date
    public var markdown: String
    public var created: Date
    public var updated: Date

    public var id: String { meetingID }

    public init(meetingID: String, seriesID: String? = nil, calendarID: String, title: String, start: Date, end: Date,
                markdown: String = "", created: Date = Date(), updated: Date = Date()) {
        self.meetingID = meetingID
        self.seriesID = seriesID
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.markdown = markdown
        self.created = created
        self.updated = updated
    }

    public init(meeting m: Meeting, markdown: String = "", now: Date = Date()) {
        self.init(meetingID: m.id, seriesID: m.recurs ? m.seriesID : nil, calendarID: m.calendar.id, title: m.title,
                  start: m.start, end: m.end, markdown: markdown, created: now, updated: now)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        meetingID = try c.decode(String.self, forKey: .meetingID)
        seriesID = try c.decodeIfPresent(String.self, forKey: .seriesID)
        calendarID = try c.decodeIfPresent(String.self, forKey: .calendarID) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        start = try c.decodeIfPresent(Date.self, forKey: .start) ?? .distantPast
        end = try c.decodeIfPresent(Date.self, forKey: .end) ?? start
        markdown = try c.decodeIfPresent(String.self, forKey: .markdown) ?? ""
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? start
        updated = try c.decodeIfPresent(Date.self, forKey: .updated) ?? created
    }

    /// Nothing but whitespace.
    public var isEmpty: Bool { markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// A stand-in for the meeting, from the copy kept with the note, for when it's no longer loaded.
    /// `calendar` is the meeting's calendar if it's still connected.
    public func placeholder(calendar: CalendarInfo?) -> Meeting {
        Meeting(id: meetingID, title: title.isEmpty ? "Meeting" : title, start: start, end: end,
                calendar: calendar ?? CalendarInfo(id: calendarID, title: "Calendar", sourceTitle: "", color: .gray),
                recurs: seriesID != nil, series: seriesID)
    }

    /// Keeps the meeting's latest title and times (it may have moved).
    mutating func refresh(from m: Meeting) {
        title = m.title
        start = m.start
        end = m.end
        calendarID = m.calendar.id
        if m.recurs { seriesID = m.seriesID }
    }
}

// MARK: - Book

/// Every meeting note, and which meetings the user switched notes on or off for. Pure value type;
/// the Mac persists it and sends the phone a slice.
public struct NotesBook: Codable, Equatable, Sendable {
    public static let maxLength = 50_000
    /// Notes (and on/off choices) are kept this long after their meeting ends.
    public static let retention: TimeInterval = 90 * 86_400

    /// Meeting id → note.
    public var notes: [String: MeetingNote]
    /// Meeting id → switched on or off from the context menu. Wins over the calendar default.
    public var overrides: [String: Bool]
    /// Meeting id → when that meeting ends, so overrides can be pruned like notes.
    public var overrideEnds: [String: Date]

    public init(notes: [String: MeetingNote] = [:], overrides: [String: Bool] = [:], overrideEnds: [String: Date] = [:]) {
        self.notes = notes
        self.overrides = overrides
        self.overrideEnds = overrideEnds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        notes = (try? c.decodeIfPresent([String: MeetingNote].self, forKey: .notes)) ?? [:]
        overrides = (try? c.decodeIfPresent([String: Bool].self, forKey: .overrides)) ?? [:]
        overrideEnds = (try? c.decodeIfPresent([String: Date].self, forKey: .overrideEnds)) ?? [:]
    }

    public var isEmpty: Bool { notes.isEmpty && overrides.isEmpty }

    /// Whether the drawer offers notes for `m`: the user's choice for it, else its calendar's default.
    public func isEnabled(_ m: Meeting, calendarDefaults: Set<String>) -> Bool {
        overrides[m.id] ?? calendarDefaults.contains(m.calendar.id)
    }

    public func note(for meetingID: String) -> MeetingNote? { notes[meetingID] }

    /// The note for `meetingID` if it has any text.
    public func nonEmptyNote(for meetingID: String) -> MeetingNote? {
        notes[meetingID].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Notes with text, newest meeting first.
    public var written: [MeetingNote] {
        notes.values.filter { !$0.isEmpty }.sorted { ($0.start, $0.meetingID) > ($1.start, $1.meetingID) }
    }

    /// The meetings with written notes: the loaded meeting when there is one, else a stand-in made
    /// from the note (see `MeetingNote.placeholder`).
    public func writtenMeetings(known: [Meeting], calendars: [CalendarInfo]) -> [Meeting] {
        let byID = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let cals = Dictionary(calendars.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return written.map { byID[$0.meetingID] ?? $0.placeholder(calendar: cals[$0.calendarID]) }
    }

    public mutating func setEnabled(_ m: Meeting, _ on: Bool) {
        overrides[m.id] = on
        overrideEnds[m.id] = m.end
    }

    /// Stores what the editor holds. Returns whether anything changed.
    @discardableResult
    public mutating func save(_ m: Meeting, markdown: String, now: Date = Date()) -> Bool {
        let text = String(markdown.prefix(Self.maxLength))
        if var note = notes[m.id] {
            guard note.markdown != text else { return false }
            note.markdown = text
            note.refresh(from: m)
            note.updated = now
            notes[m.id] = note
        } else {
            guard !text.isEmpty else { return false }
            notes[m.id] = MeetingNote(meeting: m, markdown: text, now: now)
        }
        return true
    }

    /// Adds `text` on a new line at the end of the note (an assistant's append), creating it if needed,
    /// and switches notes on for the meeting. Throws when the note would grow past the limit.
    @discardableResult
    public mutating func append(_ text: String, to m: Meeting, now: Date = Date()) throws -> MeetingNote {
        var note = notes[m.id] ?? MeetingNote(meeting: m, now: now)
        note.refresh(from: m)
        try Self.append(text, into: &note, now: now)
        notes[m.id] = note
        if overrides[m.id] != true { setEnabled(m, true) }
        return note
    }

    /// Appends to an existing note whose meeting is no longer loaded.
    @discardableResult
    public mutating func append(_ text: String, meetingID: String, now: Date = Date()) throws -> MeetingNote {
        guard var note = notes[meetingID] else { throw MCPToolError("No notes for meeting \(meetingID).") }
        try Self.append(text, into: &note, now: now)
        notes[meetingID] = note
        return note
    }

    private static func append(_ text: String, into note: inout MeetingNote, now: Date) throws {
        let addition = text.trimmingCharacters(in: .newlines)
        guard !addition.trimmingCharacters(in: .whitespaces).isEmpty else { throw MCPToolError("text is required.") }
        let joined = note.markdown.isEmpty ? addition
            : note.markdown + (note.markdown.hasSuffix("\n") ? "" : "\n") + addition
        guard joined.count <= maxLength else {
            throw MCPToolError("Meeting notes are limited to \(maxLength) characters; this would make them \(joined.count).")
        }
        note.markdown = joined
        note.updated = now
    }

    /// Drops notes and on/off choices 90 days after their meeting ends.
    public mutating func prune(now: Date = Date()) {
        notes = notes.filter { now.timeIntervalSince($0.value.end) <= Self.retention }
        let expired = Set(overrideEnds.filter { now.timeIntervalSince($0.value) > Self.retention }.keys)
        for id in expired { overrides[id] = nil; overrideEnds[id] = nil }
        // An override without an end date (shouldn't happen) is kept only while its note is.
        for id in overrides.keys where overrideEnds[id] == nil && notes[id] == nil { overrides[id] = nil }
    }

    /// Only what belongs to these meetings (what the phone gets).
    public func slice(for meetings: [Meeting]) -> NotesBook {
        let ids = Set(meetings.map(\.id))
        return NotesBook(notes: notes.filter { ids.contains($0.key) },
                         overrides: overrides.filter { ids.contains($0.key) },
                         overrideEnds: overrideEnds.filter { ids.contains($0.key) })
    }
}

// MARK: - Formatting

public enum MarkdownStyle: String, CaseIterable, Sendable {
    case bold, italic, h1, h2, bullet, numbered, quote

    var isInline: Bool { self == .bold || self == .italic }
}

/// What the editor's toolbar (and ⌘B / ⌘I) does to the text. Ranges are UTF-16, like NSTextView's.
public enum MarkdownFormatting {
    public static func apply(_ style: MarkdownStyle, to text: String, selection: NSRange) -> (text: String, selection: NSRange) {
        let ns = text as NSString
        let sel = NSRange(location: min(max(0, selection.location), ns.length),
                          length: max(0, min(selection.length, ns.length - min(max(0, selection.location), ns.length))))
        switch style {
        case .bold: return wrap("**", text: ns, selection: sel)
        case .italic: return wrap("_", text: ns, selection: sel)
        default: return lines(style, text: ns, selection: sel)
        }
    }

    // MARK: Inline

    /// Wraps the selection in `marker`, or unwraps it when it's already wrapped (markers inside the
    /// selection or right around it).
    private static func wrap(_ marker: String, text ns: NSString, selection sel: NSRange) -> (String, NSRange) {
        let m = marker as NSString
        let l = m.length
        let selected = ns.substring(with: sel)
        if sel.length >= 2 * l, selected.hasPrefix(marker), selected.hasSuffix(marker) {
            let inner = (selected as NSString).substring(with: NSRange(location: l, length: sel.length - 2 * l))
            return (ns.replacingCharacters(in: sel, with: inner), NSRange(location: sel.location, length: sel.length - 2 * l))
        }
        if sel.location >= l, sel.location + sel.length + l <= ns.length,
           ns.substring(with: NSRange(location: sel.location - l, length: l)) == marker,
           ns.substring(with: NSRange(location: sel.location + sel.length, length: l)) == marker {
            let outer = NSRange(location: sel.location - l, length: sel.length + 2 * l)
            return (ns.replacingCharacters(in: outer, with: selected), NSRange(location: sel.location - l, length: sel.length))
        }
        return (ns.replacingCharacters(in: sel, with: marker + selected + marker), NSRange(location: sel.location + l, length: sel.length))
    }

    // MARK: Lines

    private struct Line {
        var indent: String
        var body: String
    }

    private static let headingPrefix = try! NSRegularExpression(pattern: "^#{1,6} ")
    private static let bulletPrefix = try! NSRegularExpression(pattern: "^[-*+] (\\[[ xX]\\] )?")
    private static let numberPrefix = try! NSRegularExpression(pattern: "^\\d{1,3}[.)] ")
    private static let quotePrefix = try! NSRegularExpression(pattern: "^> ?")

    private static func prefixLength(_ re: NSRegularExpression, _ s: String) -> Int? {
        let ns = s as NSString
        return re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)).map(\.range.length)
    }

    private static func strip(_ re: NSRegularExpression, _ s: String) -> String {
        guard let n = prefixLength(re, s) else { return s }
        return (s as NSString).substring(from: n)
    }

    private static func has(_ style: MarkdownStyle, _ body: String) -> Bool {
        switch style {
        case .h1: return body.hasPrefix("# ")
        case .h2: return body.hasPrefix("## ")
        case .bullet: return prefixLength(bulletPrefix, body) != nil
        case .numbered: return prefixLength(numberPrefix, body) != nil
        case .quote: return prefixLength(quotePrefix, body) != nil
        case .bold, .italic: return false
        }
    }

    private static func remove(_ style: MarkdownStyle, _ body: String) -> String {
        switch style {
        case .h1, .h2: return strip(headingPrefix, body)
        case .bullet: return strip(bulletPrefix, body)
        case .numbered: return strip(numberPrefix, body)
        case .quote: return strip(quotePrefix, body)
        case .bold, .italic: return body
        }
    }

    private static func add(_ style: MarkdownStyle, _ body: String, number: Int) -> String {
        switch style {
        case .h1: return "# " + strip(headingPrefix, body)
        case .h2: return "## " + strip(headingPrefix, body)
        case .bullet: return "- " + strip(numberPrefix, body)
        case .numbered: return "\(number). " + strip(bulletPrefix, body)
        case .quote: return "> " + body
        case .bold, .italic: return body
        }
    }

    /// Toggles a line prefix on every line the selection touches.
    private static func lines(_ style: MarkdownStyle, text ns: NSString, selection sel: NSRange) -> (String, NSRange) {
        var block = ns.lineRange(for: sel)
        var raw = ns.substring(with: block)
        if raw.hasSuffix("\n") { raw.removeLast() }
        var lines = raw.components(separatedBy: "\n").map { s -> Line in
            let indent = String(s.prefix { $0 == " " || $0 == "\t" })
            return Line(indent: indent, body: String(s.dropFirst(indent.count)))
        }
        let targets = lines.indices.filter { !lines[$0].body.trimmingCharacters(in: .whitespaces).isEmpty }
        let affected = targets.isEmpty ? Array(lines.indices) : targets
        let turnOff = !targets.isEmpty && targets.allSatisfy { has(style, lines[$0].body) }

        // Numbered lists carry on from a numbered line just above.
        var number = 1
        if style == .numbered, block.location > 0 {
            let above = ns.substring(with: ns.lineRange(for: NSRange(location: block.location - 1, length: 0)))
            let trimmed = above.drop { $0 == " " || $0 == "\t" }
            if let n = Int(trimmed.prefix { $0.isNumber }), prefixLength(numberPrefix, String(trimmed)) != nil { number = n + 1 }
        }
        let firstBefore = lines.first.map { $0.indent + $0.body } ?? ""
        for i in affected {
            lines[i].body = turnOff ? remove(style, lines[i].body) : add(style, lines[i].body, number: number)
            number += 1
        }
        let replacement = lines.map { $0.indent + $0.body }.joined(separator: "\n")
        var out = ns.replacingCharacters(in: NSRange(location: block.location, length: (raw as NSString).length), with: replacement)
        block.length = (replacement as NSString).length
        if style == .numbered || style == .bullet { out = renumber(out, around: block) }

        let newSelection: NSRange
        if sel.length == 0 {
            let firstAfter = lines.first.map { $0.indent + $0.body } ?? ""
            let delta = (firstAfter as NSString).length - (firstBefore as NSString).length
            newSelection = NSRange(location: max(block.location, sel.location + delta), length: 0)
        } else {
            newSelection = NSRange(location: block.location, length: block.length)
        }
        return (out, newSelection)
    }

    /// Renumbers each run of top-level numbered lines that touches `block` or sits right next to it,
    /// so adding or removing an item keeps the list in order. A run keeps its first number, except one
    /// that starts straight after the block (whose numbered lines were just turned off): that restarts at 1.
    static func renumber(_ text: String, around block: NSRange) -> String {
        var lines = text.components(separatedBy: "\n")
        var offset = 0, first = 0, last = 0
        for (i, l) in lines.enumerated() {
            if offset <= block.location { first = i }
            if offset <= block.location + block.length { last = i }
            offset += (l as NSString).length + 1
        }
        func isNumbered(_ i: Int) -> Bool { i >= 0 && i < lines.count && prefixLength(numberPrefix, lines[i]) != nil }
        var i = max(0, first - 1)
        while i <= min(lines.count - 1, last + 1) {
            guard isNumbered(i) else { i += 1; continue }
            var start = i
            while isNumbered(start - 1) { start -= 1 }
            var n = start == last + 1 ? 1 : (Int(lines[start].prefix { $0.isNumber }) ?? 1)
            var j = start
            while isNumbered(j) {
                lines[j] = "\(n). " + strip(numberPrefix, lines[j])
                n += 1
                j += 1
            }
            i = j
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Mentions

/// "@" mentions of attendees while typing notes.
public enum MentionMatcher {
    public static let maxQuery = 40

    /// What starts a mention: "@" for people, "#" for links and files.
    public enum Trigger: Character, CaseIterable, Sendable {
        case person = "@"
        case reference = "#"
    }

    /// The `@word` the caret is at the end of, if any: the range includes the "@". The "@" must start
    /// a line or follow whitespace, so an email address doesn't trigger it.
    public static func activeQuery(_ text: String, caret: Int) -> (range: NSRange, query: String)? {
        guard let found = activeMention(text, caret: caret), found.trigger == .person else { return nil }
        return (found.range, found.query)
    }

    /// The `@word` or `#word` the caret is at the end of, if any (the range includes the trigger).
    /// The trigger must start a line or follow whitespace, so an email address or a `#` inside a URL
    /// doesn't open the list; a heading's "# " ends it at the space.
    public static func activeMention(_ text: String, caret: Int) -> (trigger: Trigger, range: NSRange, query: String)? {
        let ns = text as NSString
        guard caret > 0, caret <= ns.length else { return nil }
        var i = caret
        while i > 0 {
            let c = ns.character(at: i - 1)
            if let scalar = Unicode.Scalar(c), let trigger = Trigger(rawValue: Character(scalar)) {
                if i - 1 > 0, let before = Unicode.Scalar(ns.character(at: i - 2)),
                   !CharacterSet.whitespacesAndNewlines.contains(before) { return nil }
                let range = NSRange(location: i - 1, length: caret - (i - 1))
                return (trigger, range, ns.substring(with: NSRange(location: i, length: caret - i)))
            }
            guard let scalar = Unicode.Scalar(c), isQueryCharacter(scalar), caret - i < maxQuery else { return nil }
            i -= 1
        }
        return nil
    }

    private static func isQueryCharacter(_ s: Unicode.Scalar) -> Bool {
        CharacterSet.alphanumerics.contains(s) || s == "." || s == "-" || s == "_" || s == "'"
    }

    /// Attendees matching `query`, best first (see `suggestions(_:people:limit:)`). Rooms and equipment
    /// are left out.
    public static func suggestions(_ query: String, attendees: [Attendee], limit: Int = 8) -> [Attendee] {
        suggestions(query, people: people(attendees: attendees), limit: limit).compactMap(\.attendee)
    }

    /// Who can be mentioned: the meeting's attendees (not rooms), with what an assistant's attendee
    /// briefs say about them (matched by email, else by name), plus anyone briefed who isn't on the
    /// invite.
    public static func people(attendees: [Attendee], briefs: [PersonBrief] = []) -> [MentionPerson] {
        var seen = Set<String>()
        var out: [MentionPerson] = attendees.filter { !$0.isResource && seen.insert($0.email ?? $0.label.lowercased()).inserted }
            .map { MentionPerson(name: $0.label, email: $0.email, attendee: $0) }
        for brief in briefs {
            let email = brief.email?.lowercased()
            let name = brief.name.trimmingCharacters(in: .whitespaces).lowercased()
            let match = out.firstIndex { p in
                if let email, let theirs = p.email { return email == theirs }
                return p.name.lowercased() == name
            } ?? out.firstIndex { $0.brief == nil && $0.name.lowercased() == name }
            if let i = match {
                guard out[i].brief == nil else { continue }
                out[i].brief = brief
                // A real name beats an address used as one.
                if out[i].attendee?.name == nil { out[i].name = brief.name }
                if out[i].email == nil { out[i].email = email }
            } else if seen.insert(email ?? name).inserted {
                out.append(MentionPerson(name: brief.name, email: email, brief: brief))
            }
        }
        return out
    }

    /// People matching `query`, best first: name starts with it, then a later name word, then the
    /// email address, then anywhere in the name.
    public static func suggestions(_ query: String, people: [MentionPerson], limit: Int = 8) -> [MentionPerson] {
        let q = query.lowercased()
        func rank(_ p: MentionPerson) -> Int? {
            if q.isEmpty { return 0 }
            let name = p.name.lowercased()
            if name.hasPrefix(q) { return 0 }
            if name.split(whereSeparator: { $0 == " " || $0 == "-" }).dropFirst().contains(where: { $0.hasPrefix(q) }) { return 1 }
            if let email = p.email, email.hasPrefix(q) { return 2 }
            if name.contains(q) || (p.email?.split(separator: "@").first?.contains(q) ?? false) { return 3 }
            return nil
        }
        return people.compactMap { p in rank(p).map { (p, $0) } }
            .sorted { ($0.1, $0.0.name.lowercased()) < ($1.1, $1.0.name.lowercased()) }
            .prefix(limit).map(\.0)
    }

    /// What a picked attendee becomes in the note: a mailto link named for them, or just the name.
    public static func insertion(for a: Attendee) -> String {
        insertion(for: MentionPerson(name: a.label, email: a.email, attendee: a))
    }

    public static func insertion(for p: MentionPerson) -> String {
        guard let email = p.email else { return p.name }
        return "[\(p.name)](mailto:\(email))"
    }

    // MARK: References

    /// What "#" can link to: the links an assistant attached, the documents and pages it cited, links
    /// in its notes and agenda, and the event's own URL. One entry per URL, in drawer order.
    public static func references(enrichments: [Enrichment], meeting: Meeting? = nil) -> [MentionReference] {
        var seen = Set<String>()
        var out: [MentionReference] = []
        func add(_ title: String?, _ url: URL?, _ kind: MentionReference.Kind, from: String?, note: String? = nil) {
            guard let url, let scheme = url.scheme?.lowercased(), ["http", "https", "file"].contains(scheme) else { return }
            guard seen.insert(url.absoluteString.lowercased()).inserted else { return }
            let name = title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            out.append(MentionReference(title: name ?? MentionReference.fallbackTitle(url), url: url, kind: kind,
                                        from: from?.nilIfEmpty, note: note?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty))
        }
        for e in enrichments {
            switch e.content {
            case .links(let links):
                for l in links { add(l.title, l.url, MentionReference.looksLikeFile(l.url) ? .file : .link, from: e.title, note: l.note) }
            case .markdown(let text):
                for (title, url) in links(in: text) { add(title, url, MentionReference.looksLikeFile(url) ? .file : .link, from: e.title) }
            case .agenda(let items):
                for item in items { for (title, url) in links(in: item.title) { add(title, url, .link, from: e.title) } }
            default: break
            }
        }
        for e in enrichments {
            for s in e.sources { add(s.name, s.url, .file, from: e.title, note: s.detail) }
        }
        if let meeting, let url = meeting.url, url != meeting.joinLink?.url { add(meeting.title, url, .event, from: "Calendar event") }
        return out
    }

    /// References matching `query`, best first: title starts with it, then a later title word, then
    /// the host, then anywhere in the title or address.
    public static func suggestions(_ query: String, references: [MentionReference], limit: Int = 8) -> [MentionReference] {
        let q = query.lowercased()
        func rank(_ r: MentionReference) -> Int? {
            if q.isEmpty { return 0 }
            let title = r.title.lowercased()
            if title.hasPrefix(q) { return 0 }
            if title.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).dropFirst().contains(where: { $0.hasPrefix(q) }) { return 1 }
            if r.host.lowercased().hasPrefix(q) { return 2 }
            if title.contains(q) || r.url.absoluteString.lowercased().contains(q) { return 3 }
            return nil
        }
        return references.enumerated().compactMap { i, r in rank(r).map { (r, $0, i) } }
            .sorted { ($0.1, $0.2) < ($1.1, $1.2) }
            .prefix(limit).map(\.0)
    }

    /// What a picked reference becomes in the note: a markdown link named for it.
    public static func insertion(for r: MentionReference) -> String {
        let title = r.title.replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
        let url = r.url.absoluteString.replacingOccurrences(of: " ", with: "%20").replacingOccurrences(of: ")", with: "%29")
        return "[\(title)](\(url))"
    }

    /// `[title](url)` links and bare http(s) URLs in some markdown, in order.
    static func links(in text: String) -> [(String?, URL)] {
        var out: [(String?, URL)] = []
        let ns = text as NSString
        var covered = IndexSet()
        if let re = try? NSRegularExpression(pattern: #"\[([^\]\n]+)\]\(([^)\s]+)\)"#) {
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                covered.insert(integersIn: Range(m.range)!)
                if let url = URL(string: ns.substring(with: m.range(at: 2))) { out.append((ns.substring(with: m.range(at: 1)), url)) }
            }
        }
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            for m in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard let url = m.url, !covered.contains(m.range.location),
                      ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { continue }
                out.append((nil, url))
            }
        }
        return out
    }
}

/// Something "#" can link to in the notes: a link, document or page from the meeting's attachments.
public struct MentionReference: Equatable, Identifiable, Sendable {
    public enum Kind: String, Sendable {
        /// A link an assistant attached (or put in its notes).
        case link
        /// A document or page: a cited source, or a link to a file.
        case file
        /// The calendar event's own URL.
        case event
    }

    public var title: String
    public var url: URL
    public var kind: Kind
    /// The attachment it came from ("Links", "Pre-read"…).
    public var from: String?
    public var note: String?

    public init(title: String, url: URL, kind: Kind = .link, from: String? = nil, note: String? = nil) {
        self.title = title; self.url = url; self.kind = kind; self.from = from; self.note = note
    }

    public var id: String { url.absoluteString }
    public var host: String {
        if url.isFileURL { return "File" }
        return (url.host ?? url.absoluteString).replacingOccurrences(of: "www.", with: "")
    }

    public var symbol: String {
        switch kind {
        case .link: return "link"
        case .file: return "doc.text"
        case .event: return "calendar"
        }
    }

    static func fallbackTitle(_ url: URL) -> String {
        if url.isFileURL || looksLikeFile(url), let name = url.lastPathComponent.removingPercentEncoding?.nilIfEmpty, name != "/" { return name }
        return (url.host ?? url.absoluteString).replacingOccurrences(of: "www.", with: "")
    }

    static func looksLikeFile(_ url: URL) -> Bool {
        if url.isFileURL { return true }
        let ext = url.pathExtension.lowercased()
        if ["pdf", "doc", "docx", "xls", "xlsx", "csv", "ppt", "pptx", "key", "pages", "numbers", "md", "txt", "png", "jpg", "jpeg", "zip"].contains(ext) { return true }
        let host = url.host?.lowercased() ?? ""
        return ["docs.google.com", "drive.google.com", "sharepoint.com", "onedrive.live.com", "1drv.ms", "dropbox.com", "box.com",
                "notion.so", "figma.com", "quip.com", "paper.dropbox.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

/// Someone who can be @-mentioned: an attendee, an assistant's brief on them, or both.
public struct MentionPerson: Equatable, Identifiable, Sendable {
    public var name: String
    public var email: String?
    public var attendee: Attendee?
    /// What an assistant's "people" attachment says about them (role, notes, photo).
    public var brief: PersonBrief?

    public init(name: String, email: String? = nil, attendee: Attendee? = nil, brief: PersonBrief? = nil) {
        self.name = name
        self.email = email?.lowercased()
        self.attendee = attendee
        self.brief = brief
    }

    public var id: String { email ?? name.lowercased() }
    public var role: String? { brief?.role }
    public var photo: URL? { brief?.photo }
    public var notes: String? { brief?.notes?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }
}

// MARK: - Export

public enum NoteExport {
    /// The note as a standalone markdown file: title, date and attendees, then the notes.
    public static func markdown(_ note: MeetingNote, meeting: Meeting?, timeZone: TimeZone = .current,
                                locale: Locale = .current) -> String {
        let day = DateFormatter()
        day.locale = locale
        day.timeZone = timeZone
        day.setLocalizedDateFormatFromTemplate("EEEEdMMMMyyyy")
        let time = DateFormatter()
        time.locale = locale
        time.timeZone = timeZone
        time.setLocalizedDateFormatFromTemplate("jjmm")
        var out = "# \(note.title)\n\n"
        out += "**Date:** \(day.string(from: note.start)), \(time.string(from: note.start))–\(time.string(from: note.end))\n"
        let people = (meeting?.attendees ?? []).filter { !$0.isResource }.map(\.label)
        if !people.isEmpty { out += "**Attendees:** " + people.joined(separator: ", ") + "\n" }
        out += "\n---\n\n"
        out += note.markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        out += "\n"
        return out
    }

    /// "2026-11-28 Weekly sync.md", with characters Finder won't take swapped out.
    public static func filename(_ note: MeetingNote, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd"
        let title = note.title.map { "/:\\".contains($0) ? "-" : $0 }.reduce(into: "") { $0.append($1) }
            .trimmingCharacters(in: .whitespaces)
        return "\(f.string(from: note.start)) \(title.isEmpty ? "Meeting notes" : String(title.prefix(100))).md"
    }
}
