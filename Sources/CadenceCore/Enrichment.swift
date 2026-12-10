import Foundation

// MARK: - Model

/// Something an assistant attached to a meeting: notes, links, a checklist, a bingo card…
/// The assistant writes the content; what the user does with it (ticks, marks, log entries) lives in
/// `EnrichmentState`, so rewriting the content keeps their ticks.
public struct Enrichment: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    /// The occurrence it belongs to (for a series enrichment, the occurrence it was added from).
    public var meetingID: String
    /// Set when it applies to every occurrence of a recurring meeting.
    public var seriesID: String?
    public var title: String
    public var content: EnrichmentContent
    /// The assistant that wrote it.
    public var source: String
    public var order: Int
    public var created: Date
    public var updated: Date
    /// When the occurrence ends, for pruning.
    public var meetingEnd: Date?
    /// Where the assistant got the content from (documents, pages, emails…), shown as citations.
    public var sources: [EnrichmentSource]
    /// Something to do before the meeting (flagged by the assistant). Pre-reads always count as prep.
    public var prep: Bool
    /// The meeting it was attached to, as last seen (no notes or attendees), so it can still be listed
    /// and opened after the meeting has left the calendar window Cadence loads.
    public var meeting: Meeting?

    public init(id: String, meetingID: String, seriesID: String? = nil, title: String, content: EnrichmentContent,
                source: String = "", order: Int = 0, created: Date = Date(), updated: Date = Date(), meetingEnd: Date? = nil,
                sources: [EnrichmentSource] = [], prep: Bool = false, meeting: Meeting? = nil) {
        self.id = id
        self.meetingID = meetingID
        self.seriesID = seriesID
        self.title = title
        self.content = content
        self.source = source
        self.order = order
        self.created = created
        self.updated = updated
        self.meetingEnd = meetingEnd
        self.sources = sources
        self.prep = prep
        self.meeting = meeting.map(Self.snapshot)
    }

    /// A meeting trimmed for storing alongside its attachments.
    public static func snapshot(_ m: Meeting) -> Meeting {
        var m = m
        m.notes = nil
        m.attendees = []
        return m
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        meetingID = try c.decode(String.self, forKey: .meetingID)
        seriesID = try c.decodeIfPresent(String.self, forKey: .seriesID)
        title = try c.decode(String.self, forKey: .title)
        content = try c.decode(EnrichmentContent.self, forKey: .content)
        source = try c.decode(String.self, forKey: .source)
        order = try c.decode(Int.self, forKey: .order)
        created = try c.decode(Date.self, forKey: .created)
        updated = try c.decode(Date.self, forKey: .updated)
        meetingEnd = try c.decodeIfPresent(Date.self, forKey: .meetingEnd)
        // Older Macs and saved books don't have it.
        sources = (try? c.decodeIfPresent([EnrichmentSource].self, forKey: .sources)) ?? []
        prep = (try? c.decodeIfPresent(Bool.self, forKey: .prep)) ?? false
        meeting = try? c.decodeIfPresent(Meeting.self, forKey: .meeting)
    }

    public var kind: String { content.kind }

    /// Prep to do before the meeting: flagged as prep, or a pre-read.
    public var isPrep: Bool { prep || content.knownKind == .preRead }

    public func applies(to meeting: Meeting) -> Bool {
        if let seriesID { return seriesID == meeting.seriesID }
        return meetingID == meeting.id
    }
}

public enum EnrichmentKind: String, CaseIterable, Sendable {
    case markdown, links, checklist, bingo, agenda, people, log, stats
    case preRead = "pre_read"

    public var label: String {
        switch self {
        case .markdown: return "Notes"
        case .links: return "Links"
        case .checklist: return "Checklist"
        case .bingo: return "Bingo"
        case .agenda: return "Agenda"
        case .people: return "People"
        case .log: return "Decisions & actions"
        case .stats: return "Numbers"
        case .preRead: return "Pre-read"
        }
    }

    public var symbol: String {
        switch self {
        case .markdown: return "doc.text"
        case .links: return "link"
        case .checklist: return "checklist"
        case .bingo: return "square.grid.3x3.fill"
        case .agenda: return "list.bullet.clipboard"
        case .people: return "person.2"
        case .log: return "checkmark.seal"
        case .stats: return "chart.bar"
        case .preRead: return "book"
        }
    }
}

public struct EnrichmentLink: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var url: URL
    public var note: String?
    public init(id: String, title: String, url: URL, note: String? = nil) {
        self.id = id; self.title = title; self.url = url; self.note = note
    }
    public var host: String {
        switch url.scheme?.lowercased() {
        case "mailto": return "Email"
        case "file": return "File"
        default: return (url.host ?? url.absoluteString).replacingOccurrences(of: "www.", with: "")
        }
    }

    /// The name to show for the link: a fetched page title (e.g. OpenGraph) when there is one,
    /// then the title it was given, and only then the domain.
    public func displayTitle(previewTitle: String? = nil) -> String {
        for candidate in [previewTitle, title] {
            if let t = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        }
        return host
    }
}

/// Where an assistant got (part of) an enrichment from: a document, page, email thread, its own knowledge…
public struct EnrichmentSource: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var url: URL?
    /// What it took from there.
    public var detail: String?
    public init(id: String, name: String, url: URL? = nil, detail: String? = nil) {
        self.id = id; self.name = name; self.url = url; self.detail = detail
    }

    public var json: JSONValue {
        ["name": .string(name), "url": url.map { .string($0.absoluteString) } ?? .null, "description": detail.map(JSONValue.string) ?? .null]
    }
}

public struct ChecklistItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var text: String
    public init(id: String, text: String) { self.id = id; self.text = text }
}

public struct BingoSquare: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var text: String
    public init(id: String, text: String) { self.id = id; self.text = text }
}

/// A size×size card. `squares` fill it row by row, skipping the centre when `freeCentre`.
public struct BingoCard: Codable, Equatable, Sendable {
    public static let freeID = "free"
    public var size: Int
    public var freeCentre: Bool
    public var squares: [BingoSquare]

    public init(size: Int, freeCentre: Bool, squares: [BingoSquare]) {
        self.size = size; self.freeCentre = freeCentre; self.squares = squares
    }

    public var hasCentre: Bool { freeCentre && size % 2 == 1 }
    public var cellCount: Int { size * size - (hasCentre ? 1 : 0) }

    /// Every cell, row by row; nil is the free centre.
    public var cells: [BingoSquare?] {
        var out: [BingoSquare?] = []
        var it = squares.makeIterator()
        for i in 0..<(size * size) {
            if hasCentre && i == (size * size) / 2 { out.append(nil) } else { out.append(it.next()) }
        }
        return out
    }

    /// Completed rows, columns and diagonals, as cell indexes.
    public func lines(marked: Set<String>) -> [[Int]] {
        let cells = cells
        func on(_ i: Int) -> Bool { cells[i].map { marked.contains($0.id) } ?? true }
        var candidates: [[Int]] = []
        for r in 0..<size { candidates.append((0..<size).map { r * size + $0 }) }
        for c in 0..<size { candidates.append((0..<size).map { $0 * size + c }) }
        candidates.append((0..<size).map { $0 * size + $0 })
        candidates.append((0..<size).map { $0 * size + (size - 1 - $0) })
        return candidates.filter { $0.allSatisfy(on) }
    }

    public func hasBingo(marked: Set<String>) -> Bool { !lines(marked: marked).isEmpty }
}

public struct AgendaItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var minutes: Int
    public var owner: String?
    public init(id: String, title: String, minutes: Int, owner: String? = nil) {
        self.id = id; self.title = title; self.minutes = minutes; self.owner = owner
    }
}

public struct PersonBrief: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var email: String?
    public var role: String?
    /// Markdown.
    public var notes: String?
    /// A profile picture (https only), shown in place of the initials when it loads.
    public var photo: URL?
    public init(id: String, name: String, email: String? = nil, role: String? = nil, notes: String? = nil, photo: URL? = nil) {
        self.id = id; self.name = name; self.email = email; self.role = role; self.notes = notes; self.photo = photo
    }
}

public struct LogEntry: Codable, Equatable, Identifiable, Sendable {
    public enum EntryType: String, Codable, CaseIterable, Sendable {
        case decision, action, note
        public var label: String { rawValue.capitalized }
    }
    public enum Author: String, Codable, Sendable { case assistant, user }
    public var id: String
    public var type: EntryType
    public var text: String
    public var owner: String?
    public var due: String?
    public var by: Author
    public var at: Date?

    public init(id: String = UUID().uuidString, type: EntryType, text: String, owner: String? = nil, due: String? = nil,
                by: Author = .user, at: Date? = nil) {
        self.id = id; self.type = type; self.text = text; self.owner = owner; self.due = due; self.by = by; self.at = at
    }
}

public struct StatTile: Codable, Equatable, Identifiable, Sendable {
    public enum Trend: String, Codable, Sendable { case up, down, flat }
    public var id: String
    public var label: String
    public var value: String
    public var delta: String?
    public var trend: Trend?
    /// Whether "up" is good (green) — false for things like costs or bugs.
    public var upIsGood: Bool
    public init(id: String, label: String, value: String, delta: String? = nil, trend: Trend? = nil, upIsGood: Bool = true) {
        self.id = id; self.label = label; self.value = value; self.delta = delta; self.trend = trend; self.upIsGood = upIsGood
    }
}

/// Material to read before a meeting: what to focus on, and where to find it.
/// Has a summary or at least one link (or both).
public struct PreRead: Codable, Equatable, Sendable {
    /// Markdown: what the material says and why it matters for this meeting.
    public var summary: String?
    /// Short points to focus on while reading.
    public var focus: [String]
    public var links: [EnrichmentLink]
    /// Rough reading time.
    public var minutes: Int?

    public init(summary: String? = nil, focus: [String] = [], links: [EnrichmentLink] = [], minutes: Int? = nil) {
        self.summary = summary; self.focus = focus; self.links = links; self.minutes = minutes
    }
}

/// The content of one enrichment. Stored and sent as `{"kind": …, "value": <assistant-shaped JSON>}`,
/// so a kind this build doesn't know survives as `.unsupported` and is passed along untouched.
public enum EnrichmentContent: Equatable, Sendable, Codable {
    case markdown(String)
    case links([EnrichmentLink])
    case checklist([ChecklistItem])
    case bingo(BingoCard)
    case agenda([AgendaItem])
    case people([PersonBrief])
    case log([LogEntry])
    case stats([StatTile])
    case preRead(PreRead)
    case unsupported(kind: String, value: JSONValue)

    public var kind: String {
        switch self {
        case .markdown: return "markdown"
        case .links: return "links"
        case .checklist: return "checklist"
        case .bingo: return "bingo"
        case .agenda: return "agenda"
        case .people: return "people"
        case .log: return "log"
        case .stats: return "stats"
        case .preRead: return EnrichmentKind.preRead.rawValue
        case .unsupported(let kind, _): return kind
        }
    }

    public var knownKind: EnrichmentKind? { EnrichmentKind(rawValue: kind) }

    /// Ids the user can tick (checklist items, bingo squares, agenda items).
    public var tickableIDs: Set<String> {
        switch self {
        case .checklist(let items): return Set(items.map(\.id))
        case .bingo(let card): return Set(card.squares.map(\.id))
        case .agenda(let items): return Set(items.map(\.id))
        default: return []
        }
    }

    private enum Keys: String, CodingKey { case kind, value }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let kind = try c.decode(String.self, forKey: .kind)
        let value = try c.decode(JSONValue.self, forKey: .value)
        if EnrichmentKind(rawValue: kind) != nil, let parsed = try? EnrichmentParser.parse(kind: kind, value, seed: "") {
            self = parsed
        } else {
            self = .unsupported(kind: kind, value: value)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(json, forKey: .value)
    }

    /// The assistant-facing shape (what add_enrichment takes and get_enrichments returns).
    public var json: JSONValue {
        func opt(_ s: String?) -> JSONValue { s.map(JSONValue.string) ?? .null }
        func items(_ list: [JSONValue]) -> JSONValue { ["items": .array(list)] }
        switch self {
        case .markdown(let text): return ["text": .string(text)]
        case .links(let links):
            return items(links.map(EnrichmentParser.linkJSON))
        case .checklist(let list):
            return items(list.map { ["id": .string($0.id), "text": .string($0.text)] })
        case .bingo(let card):
            return ["size": .number(Double(card.size)), "free_centre": .bool(card.freeCentre),
                    "squares": .array(card.squares.map { ["id": .string($0.id), "text": .string($0.text)] })]
        case .agenda(let list):
            return items(list.map { ["id": .string($0.id), "title": .string($0.title), "minutes": .number(Double($0.minutes)), "owner": opt($0.owner)] })
        case .people(let list):
            return items(list.map { ["id": .string($0.id), "name": .string($0.name), "email": opt($0.email), "role": opt($0.role), "notes": opt($0.notes),
                                     "photo_url": opt($0.photo?.absoluteString)] })
        case .log(let list):
            return items(list.map(EnrichmentParser.logJSON))
        case .stats(let list):
            return items(list.map { ["id": .string($0.id), "label": .string($0.label), "value": .string($0.value), "delta": opt($0.delta),
                                     "trend": opt($0.trend?.rawValue), "up_is_good": .bool($0.upIsGood)] })
        case .preRead(let p):
            return ["summary": opt(p.summary), "focus": .array(p.focus.map(JSONValue.string)),
                    "links": .array(p.links.map(EnrichmentParser.linkJSON)),
                    "reading_minutes": p.minutes.map { .number(Double($0)) } ?? .null]
        case .unsupported(_, let value): return value
        }
    }
}

// MARK: - User state

/// What the user did with an enrichment in one meeting occurrence.
public struct EnrichmentState: Codable, Equatable, Sendable {
    public var enrichmentID: String
    public var meetingID: String
    public var checked: Set<String>
    /// Entries the user added (decisions, actions, notes).
    public var entries: [LogEntry]
    public var updated: Date

    public init(enrichmentID: String, meetingID: String, checked: Set<String> = [], entries: [LogEntry] = [], updated: Date = Date()) {
        self.enrichmentID = enrichmentID; self.meetingID = meetingID; self.checked = checked; self.entries = entries; self.updated = updated
    }
}

/// Something the user does to an enrichment (on the Mac, or sent from the phone).
public enum EnrichmentAction: Codable, Equatable, Sendable {
    case toggle(enrichmentID: String, itemID: String)
    case addEntry(enrichmentID: String, entry: LogEntry)
    case removeEntry(enrichmentID: String, entryID: String)

    public var enrichmentID: String {
        switch self {
        case .toggle(let id, _), .addEntry(let id, _), .removeEntry(let id, _): return id
        }
    }
}

// MARK: - Book

/// Every enrichment and the user's state for them. Pure value type; the Mac persists it.
public struct EnrichmentBook: Codable, Equatable, Sendable {
    public static let maxPerMeeting = 20
    public var items: [Enrichment]
    public var states: [EnrichmentState]

    public init(items: [Enrichment] = [], states: [EnrichmentState] = []) {
        self.items = items
        self.states = states
    }

    public var isEmpty: Bool { items.isEmpty }

    public func enrichments(for meeting: Meeting) -> [Enrichment] {
        items.filter { $0.applies(to: meeting) }.sorted { ($0.order, $0.created) < ($1.order, $1.created) }
    }

    public func enrichment(id: String) -> Enrichment? { items.first { $0.id == id } }

    public func state(_ enrichmentID: String, meetingID: String) -> EnrichmentState {
        states.first { $0.enrichmentID == enrichmentID && $0.meetingID == meetingID }
            ?? EnrichmentState(enrichmentID: enrichmentID, meetingID: meetingID, updated: .distantPast)
    }

    /// Adds or replaces an enrichment. Returns the stored one.
    @discardableResult
    public mutating func upsert(_ e: Enrichment, now: Date = Date()) -> Enrichment {
        var e = e
        if let i = items.firstIndex(where: { $0.id == e.id }) {
            e.created = items[i].created
            e.order = items[i].order
            e.updated = now
            items[i] = e
        } else {
            e.created = now
            e.updated = now
            items.append(e)
        }
        // Ticks on items that no longer exist go.
        let valid = e.content.tickableIDs
        for i in states.indices where states[i].enrichmentID == e.id {
            states[i].checked.formIntersection(valid)
        }
        return e
    }

    @discardableResult
    public mutating func remove(id: String) -> Bool {
        let before = items.count
        items.removeAll { $0.id == id }
        states.removeAll { $0.enrichmentID == id }
        return items.count != before
    }

    /// Removes everything on this occurrence (and, with `series`, its series ones). Returns how many.
    @discardableResult
    public mutating func clear(meeting: Meeting, series: Bool) -> Int {
        let gone = items.filter { $0.seriesID == nil ? $0.meetingID == meeting.id : (series && $0.seriesID == meeting.seriesID) }.map(\.id)
        gone.forEach { remove(id: $0) }
        return gone.count
    }

    /// Applies a user action. Returns the new state, or nil if the enrichment or item doesn't exist.
    @discardableResult
    public mutating func apply(_ action: EnrichmentAction, meetingID: String, now: Date = Date()) -> EnrichmentState? {
        guard let e = enrichment(id: action.enrichmentID) else { return nil }
        var s = state(e.id, meetingID: meetingID)
        switch action {
        case .toggle(_, let item):
            guard e.content.tickableIDs.contains(item) else { return nil }
            if s.checked.contains(item) { s.checked.remove(item) } else { s.checked.insert(item) }
        case .addEntry(_, var entry):
            let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, s.entries.count < 200 else { return nil }
            entry.text = String(text.prefix(1000))
            entry.by = .user
            entry.at = entry.at ?? now
            s.entries.append(entry)
        case .removeEntry(_, let entryID):
            s.entries.removeAll { $0.id == entryID }
        }
        s.updated = now
        if let i = states.firstIndex(where: { $0.enrichmentID == e.id && $0.meetingID == meetingID }) { states[i] = s } else { states.append(s) }
        return s
    }

    /// How long attachments (and what the user did with them) are kept, so past meetings can be looked back on.
    public static let keepFor: TimeInterval = 365 * 86_400
    /// Past this many, the ones for the longest-ago meetings go first.
    public static let maxStored = 2000

    /// Drops one-off enrichments a year after their meeting, series ones untouched for a year,
    /// state with no enrichment or untouched for a year, then the oldest beyond `maxStored`.
    public mutating func prune(now: Date = Date()) {
        var gone = Set(items.filter { e in
            if e.seriesID != nil { return now.timeIntervalSince(e.updated) > Self.keepFor }
            return now.timeIntervalSince(e.meetingEnd ?? e.updated) > Self.keepFor
        }.map(\.id))
        let left = items.filter { !gone.contains($0.id) }
        if left.count > Self.maxStored {
            // Series ones last seen longest ago, or one-offs whose meeting was longest ago.
            let oldest = left.sorted { ($0.meetingEnd ?? $0.updated) < ($1.meetingEnd ?? $1.updated) }.prefix(left.count - Self.maxStored)
            gone.formUnion(oldest.map(\.id))
        }
        items.removeAll { gone.contains($0.id) }
        let ids = Set(items.map(\.id))
        states.removeAll { !ids.contains($0.enrichmentID) || now.timeIntervalSince($0.updated) > Self.keepFor }
    }

    /// Keeps stored meetings current from the meetings Cadence has loaded (titles and times change), and fills
    /// them in for attachments saved before they were kept. Returns whether anything changed.
    @discardableResult
    public mutating func refreshMeetings(from known: [Meeting]) -> Bool {
        let byID = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var changed = false
        for i in items.indices {
            guard let m = byID[items[i].meetingID] else { continue }
            let snap = Enrichment.snapshot(m)
            if items[i].meeting != snap {
                items[i].meeting = snap
                if items[i].seriesID == nil { items[i].meetingEnd = m.end }
                changed = true
            }
        }
        return changed
    }

    /// Every meeting with something attached: the loaded ones, then stored ones no longer loaded
    /// (past meetings, or further ahead than Cadence looks), oldest first.
    public func attachedMeetings(known: [Meeting]) -> [Meeting] {
        var out: [String: Meeting] = [:]
        for m in known where out[m.id] == nil && !m.isCanceled && items.contains(where: { $0.applies(to: m) }) { out[m.id] = m }
        for e in items { if let m = e.meeting, out[m.id] == nil { out[m.id] = m } }
        return out.values.sorted { ($0.start, $0.title, $0.id) < ($1.start, $1.title, $1.id) }
    }

    /// The stored copy of a meeting by id (when it's no longer loaded).
    public func storedMeeting(id: String) -> Meeting? {
        items.lazy.compactMap(\.meeting).first { $0.id == id }
    }

    /// What there is to read or do before this meeting, or nil when there's nothing.
    public func prep(for meeting: Meeting) -> MeetingPrep? {
        let list = enrichments(for: meeting).filter(\.isPrep)
        guard !list.isEmpty else { return nil }
        var out = MeetingPrep(enrichmentIDs: list.map(\.id))
        for e in list {
            switch e.content {
            case .preRead(let p):
                out.preReads += 1
                if let m = p.minutes { out.readingMinutes = (out.readingMinutes ?? 0) + m }
                out.focus += p.focus
            case .checklist(let items):
                out.itemsTotal += items.count
                let done = state(e.id, meetingID: meeting.id).checked
                out.itemsLeft += items.filter { !done.contains($0.id) }.count
            default:
                out.otherPrep += 1
            }
        }
        return out
    }

    /// Only what applies to these meetings, with their states (what the phone gets).
    public func slice(for meetings: [Meeting]) -> EnrichmentBook {
        let ids = Set(meetings.map(\.id))
        let series = Set(meetings.filter(\.recurs).map(\.seriesID))
        let kept = items.filter { $0.seriesID.map(series.contains) ?? ids.contains($0.meetingID) }
        let keptIDs = Set(kept.map(\.id))
        return EnrichmentBook(items: kept, states: states.filter { keptIDs.contains($0.enrichmentID) && ids.contains($0.meetingID) })
    }
}

/// Meetings grouped by the day they start on, for the attachments window's sidebar.
public struct MeetingDay: Equatable, Sendable, Identifiable {
    public var day: Date
    public var meetings: [Meeting]
    public var id: Date { day }

    public static func group(_ meetings: [Meeting], calendar: Calendar = .current) -> [MeetingDay] {
        var out: [MeetingDay] = []
        for m in meetings.sorted(by: { ($0.start, $0.title) < ($1.start, $1.title) }) {
            let day = calendar.startOfDay(for: m.start)
            if out.last?.day == day { out[out.count - 1].meetings.append(m) } else { out.append(MeetingDay(day: day, meetings: [m])) }
        }
        return out
    }
}

/// A meeting's prep at a glance, for alerts and the menu bar.
public struct MeetingPrep: Equatable, Sendable {
    public var enrichmentIDs: [String]
    /// How many pre-reads, and their reading time added up (nil when none gave one).
    public var preReads = 0
    public var readingMinutes: Int?
    /// Points to focus on, from every pre-read, in order.
    public var focus: [String] = []
    /// Items on prep checklists, and how many aren't ticked yet.
    public var itemsTotal = 0
    public var itemsLeft = 0
    /// Other attachments flagged as prep (notes, links…).
    public var otherPrep = 0

    public init(enrichmentIDs: [String]) { self.enrichmentIDs = enrichmentIDs }

    /// Anything flagged as prep beyond the pre-reads.
    public var hasPrep: Bool { itemsTotal > 0 || otherPrep > 0 }

    /// "Pre-read · 10 min", "2 pre-reads", nil without one.
    public var preReadLabel: String? {
        guard preReads > 0 else { return nil }
        let name = preReads == 1 ? "Pre-read" : "\(preReads) pre-reads"
        return readingMinutes.map { "\(name) · \($0) min" } ?? name
    }

    /// "Prep · 2 of 4 left", "Prep done", "Prep", nil without any.
    public var prepLabel: String? {
        guard hasPrep else { return nil }
        guard itemsTotal > 0 else { return "Prep" }
        return itemsLeft == 0 ? "Prep done" : "Prep · \(itemsLeft) of \(itemsTotal) left"
    }

    /// For a subtitle: "prep 2 of 4 left", "prep done", "prep", nil without any.
    public var shortPrepLabel: String? {
        guard hasPrep else { return nil }
        guard itemsTotal > 0 else { return "prep" }
        return itemsLeft == 0 ? "prep done" : "prep \(itemsLeft) of \(itemsTotal) left"
    }
}

// MARK: - People roster

/// The People tab is always the meeting's attendees and their replies; an assistant's people attachments
/// add to them (role, notes, photo, matched by email, else name) and can add people who aren't on the invite.
public enum PeopleRoster {
    /// The People tab Cadence adds when a meeting has attendees but no assistant has attached briefs.
    public static let attendeesID = "cadence.attendees"

    /// Whether the meeting has anyone besides you to list (rooms don't count).
    public static func hasOthers(_ meeting: Meeting) -> Bool {
        meeting.attendees.contains { !$0.isSelf && !$0.isResource }
    }

    /// What to show for a meeting: `list`, plus a People tab of its attendees when none of `list` is one.
    public static func tabs(_ list: [Enrichment], meeting: Meeting) -> [Enrichment] {
        guard hasOthers(meeting), !list.contains(where: { $0.content.knownKind == .people }) else { return list }
        return list + [Enrichment(id: attendeesID, meetingID: meeting.id, title: EnrichmentKind.people.label, content: .people([]),
                                  source: "Cadence", order: Int.max, created: .distantPast, updated: .distantPast)]
    }

    /// Who a People tab lists. The first one in `list` carries the invite (attendees, organiser and replies)
    /// with every people attachment's briefs merged in; any later ones list just their own briefs.
    public static func people(for e: Enrichment, in list: [Enrichment], meeting: Meeting) -> [MentionPerson] {
        guard case .people(let own) = e.content else { return [] }
        let tabs = list.filter { $0.content.knownKind == .people }
        guard tabs.first?.id ?? e.id == e.id else { return MentionMatcher.people(attendees: [], briefs: own) }
        let briefs = tabs.flatMap { t -> [PersonBrief] in if case .people(let b) = t.content { return b } else { return [] } }
        return MentionMatcher.people(attendees: invite(meeting), briefs: tabs.isEmpty ? own : briefs)
    }

    /// The attendees, with the organiser added when the source leaves them out.
    public static func invite(_ meeting: Meeting) -> [Attendee] {
        var out = meeting.attendees
        if let email = meeting.organizerEmail?.lowercased(), !out.isEmpty, !out.contains(where: { $0.email == email }) {
            out.insert(Attendee(name: meeting.organizer, email: email, response: .accepted), at: 0)
        }
        return out
    }

    public static func isOrganizer(_ p: MentionPerson, of meeting: Meeting) -> Bool {
        guard let email = p.email, let org = meeting.organizerEmail?.lowercased() else { return false }
        return email == org
    }

    /// The attendee list for assistants (get_enrichments): who's invited, their replies, and which have a brief.
    public static func json(_ meeting: Meeting, enrichments list: [Enrichment]) -> JSONValue {
        let tabs = list.filter { $0.content.knownKind == .people }
        let people = tabs.first.map { Self.people(for: $0, in: list, meeting: meeting) }
            ?? MentionMatcher.people(attendees: invite(meeting))
        return .array(people.map { p in
            var o: [String: JSONValue] = ["name": .string(p.name), "on_invite": .bool(p.attendee != nil)]
            if let email = p.email { o["email"] = .string(email) }
            if let a = p.attendee {
                o["response"] = .string((a.response ?? .unknown).rawValue)
                if a.isSelf { o["is_user"] = true }
            }
            if isOrganizer(p, of: meeting) { o["organizer"] = true }
            if let b = p.brief, let tab = tabs.first(where: { t in
                if case .people(let list) = t.content { return list.contains(b) } else { return false }
            }) {
                o["brief_id"] = .string(b.id)
                o["enrichment_id"] = .string(tab.id)
            }
            return .object(o)
        })
    }
}

// MARK: - Agenda timing

/// Where a timed agenda is, given when the meeting started.
public enum AgendaTimeline {
    public enum Status: Equatable, Sendable { case done, current, upcoming }

    public struct Slot: Equatable, Sendable {
        public var item: AgendaItem
        public var start: Date
        public var end: Date
        public var status: Status
        /// 0...1 through the slot's planned time (only for the current one).
        public var progress: Double
        /// Seconds past the slot's planned end (current only).
        public var overrun: TimeInterval
    }

    /// The current item is the first one not ticked; times are planned back-to-back from the start.
    public static func slots(_ items: [AgendaItem], start: Date, done: Set<String>, now: Date) -> [Slot] {
        var t = start
        var foundCurrent = false
        return items.map { item in
            let end = t.addingTimeInterval(Double(max(0, item.minutes)) * 60)
            defer { t = end }
            let status: Status
            if done.contains(item.id) { status = .done } else if !foundCurrent { status = .current; foundCurrent = true } else { status = .upcoming }
            var progress = 0.0, overrun = 0.0
            if status == .current {
                let length = end.timeIntervalSince(t)
                progress = length > 0 ? min(1, max(0, now.timeIntervalSince(t) / length)) : 1
                overrun = max(0, now.timeIntervalSince(end))
            }
            return Slot(item: item, start: t, end: end, status: status, progress: progress, overrun: overrun)
        }
    }

    public static func totalMinutes(_ items: [AgendaItem]) -> Int { items.reduce(0) { $0 + max(0, $1.minutes) } }
}

// MARK: - Parsing assistant input

/// Turns what an assistant sends into content, leniently (strings for simple items, `items` or a bare
/// array), and checks limits. Throws `MCPToolError` with a message the model can act on.
public enum EnrichmentParser {
    public static let maxItems = 100
    public static let maxMarkdown = 20_000
    /// Schemes a link may not use: they run script or carry their content inline rather than pointing
    /// at something. Everything else (web, email, local files, app links like `obsidian://`) is allowed;
    /// links only open when the user clicks them.
    public static let blockedSchemes: Set<String> = ["javascript", "vbscript", "data", "blob", "about"]

    /// A link url an assistant may attach: has a scheme that isn't blocked, and something after it.
    public static func linkURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), !blockedSchemes.contains(scheme),
              url.absoluteString.count > scheme.count + 1 else { return nil }
        if scheme == "file" && url.path.isEmpty { return nil }
        return url
    }

    public static func parse(kind: String, _ value: JSONValue, seed: String) throws -> EnrichmentContent {
        guard let k = EnrichmentKind(rawValue: kind) else {
            throw MCPToolError("Unknown kind \"\(kind)\". Use one of: " + EnrichmentKind.allCases.map(\.rawValue).joined(separator: ", ") + ".")
        }
        switch k {
        case .markdown:
            guard let text = (value.stringValue ?? value["text"]?.stringValue ?? value["markdown"]?.stringValue)?
                .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                throw MCPToolError("markdown content needs {\"text\": \"…\"}.")
            }
            guard text.count <= maxMarkdown else { throw MCPToolError("markdown is limited to \(maxMarkdown) characters.") }
            return .markdown(text)
        case .links:
            var ids = IDs()
            return .links(try list(value, "links").map { try link($0, ids: &ids) })
        case .checklist:
            var ids = IDs()
            return .checklist(try list(value, "checklist").map { v in
                guard let t = text(v) ?? text(v["text"]) ?? text(v["title"]) else { throw MCPToolError("Each checklist item needs text.") }
                return ChecklistItem(id: ids.next(v["id"], t), text: t)
            })
        case .bingo:
            return .bingo(try bingo(value, seed: seed))
        case .agenda:
            var ids = IDs()
            return .agenda(try list(value, "agenda").map { v in
                guard let t = text(v["title"]) ?? text(v) ?? text(v["text"]) else { throw MCPToolError("Each agenda item needs a title.") }
                let minutes = min(600, max(0, v["minutes"]?.intValue ?? 5))
                return AgendaItem(id: ids.next(v["id"], t), title: t, minutes: minutes, owner: text(v["owner"]))
            })
        case .people:
            var ids = IDs()
            return .people(try list(value, "people").map { v in
                guard let name = text(v["name"]) ?? text(v) else { throw MCPToolError("Each person needs a name.") }
                return PersonBrief(id: ids.next(v["id"], name), name: name, email: text(v["email"])?.lowercased(),
                                   role: text(v["role"]), notes: text(v["notes"]).map { String($0.prefix(4000)) },
                                   photo: photo(v))
            })
        case .log:
            var ids = IDs()
            return .log(try list(value, "log").map { v in
                guard let t = text(v["text"]) ?? text(v) else { throw MCPToolError("Each log entry needs text.") }
                let type = v["type"]?.stringValue.flatMap { LogEntry.EntryType(rawValue: $0.lowercased()) } ?? .note
                return LogEntry(id: ids.next(v["id"], t), type: type, text: t, owner: text(v["owner"]), due: text(v["due"]), by: .assistant)
            })
        case .stats:
            var ids = IDs()
            return .stats(try list(value, "stats").map { v in
                guard let label = text(v["label"]) else { throw MCPToolError("Each stat needs a label and value.") }
                let value: String
                if let s = text(v["value"]) { value = s } else if let n = v["value"]?.doubleValue { value = n.rounded() == n ? String(Int(n)) : String(n) } else {
                    throw MCPToolError("Each stat needs a label and value.")
                }
                return StatTile(id: ids.next(v["id"], label), label: label, value: value, delta: text(v["delta"]),
                                trend: v["trend"]?.stringValue.flatMap { StatTile.Trend(rawValue: $0.lowercased()) },
                                upIsGood: v["up_is_good"]?.boolValue ?? true)
            })
        case .preRead:
            return .preRead(try preRead(value))
        }
    }

    public static let maxFocus = 20

    private static func preRead(_ value: JSONValue) throws -> PreRead {
        let summary = (value.stringValue ?? value["summary"]?.stringValue ?? value["text"]?.stringValue ?? value["markdown"]?.stringValue)?
            .trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        if let summary, summary.count > maxMarkdown { throw MCPToolError("pre_read summary is limited to \(maxMarkdown) characters.") }
        let rawFocus = value["focus"]?.arrayValue ?? value["focus_on"]?.arrayValue ?? value["key_points"]?.arrayValue ?? []
        guard rawFocus.count <= maxFocus else { throw MCPToolError("pre_read focus is limited to \(maxFocus) points.") }
        let focus = rawFocus.compactMap { text($0) ?? text($0["text"]) }.map { String($0.prefix(300)) }
        let rawLinks = value["links"]?.arrayValue ?? value["items"]?.arrayValue ?? []
        guard rawLinks.count <= maxItems else { throw MCPToolError("pre_read is limited to \(maxItems) links.") }
        var ids = IDs()
        let links = try rawLinks.map { try link($0, ids: &ids) }
        guard summary != nil || !links.isEmpty else {
            throw MCPToolError("pre_read needs a summary or at least one link: {\"summary\"?, \"focus\"?: [\"…\"], \"links\"?: [{\"title\", \"url\"}], \"reading_minutes\"?}.")
        }
        let minutes = (value["reading_minutes"]?.intValue ?? value["minutes"]?.intValue).map { min(600, max(1, $0)) }
        return PreRead(summary: summary, focus: focus, links: links, minutes: minutes)
    }

    private static func link(_ v: JSONValue, ids: inout IDs) throws -> EnrichmentLink {
        guard let raw = (v["url"]?.stringValue ?? v.stringValue)?.trimmingCharacters(in: .whitespaces),
              let url = linkURL(raw) else {
            throw MCPToolError("Each link needs a url with a scheme, e.g. https://, mailto:, file:// or an app link "
                + "(javascript:, data:, vbscript:, blob: and about: aren't allowed).")
        }
        // Assistants name links as they name sources ("name"), or call it a label; accept those too
        // rather than dropping the name and showing just the domain.
        let title = text(v["title"]) ?? text(v["name"]) ?? text(v["label"]) ?? text(v["text"])
            ?? (url.isFileURL ? url.lastPathComponent.nilIfEmpty : nil) ?? url.host ?? raw
        return EnrichmentLink(id: ids.next(v["id"], url.absoluteString), title: title, url: url, note: text(v["note"]))
    }

    static func linkJSON(_ l: EnrichmentLink) -> JSONValue {
        ["id": .string(l.id), "title": .string(l.title), "url": .string(l.url.absoluteString), "note": l.note.map(JSONValue.string) ?? .null]
    }

    public static let maxSources = 20

    /// Sources, leniently: a bare string is a name (or a url), and a bad url is dropped rather than failing.
    public static func sources(_ value: JSONValue?) throws -> [EnrichmentSource] {
        guard let value, value != .null else { return [] }
        guard let list = value.arrayValue ?? value["items"]?.arrayValue else {
            throw MCPToolError("sources needs an array: [{\"name\", \"url\"?, \"description\"?}].")
        }
        guard list.count <= maxSources else { throw MCPToolError("sources is limited to \(maxSources).") }
        return list.compactMap { v -> EnrichmentSource? in
            let rawURL = text(v["url"]) ?? text(v["link"]) ?? text(v).flatMap { $0.contains("://") || $0.hasPrefix("mailto:") ? $0 : nil }
            let url = rawURL.flatMap(linkURL)
            let name = text(v["name"]) ?? text(v["title"]) ?? (rawURL == nil ? text(v) : nil)
                ?? url.map { u in
                    if u.scheme?.lowercased() == "mailto" { return u.absoluteString.replacingOccurrences(of: "mailto:", with: "") }
                    if u.isFileURL, let file = u.lastPathComponent.nilIfEmpty { return file }
                    return u.host ?? u.absoluteString
                }
            guard let name else { return nil }
            let detail = text(v["description"]) ?? text(v["detail"]) ?? text(v["note"]) ?? text(v["used_for"])
            return EnrichmentSource(id: "", name: String(name.prefix(120)), url: url, detail: detail.map { String($0.prefix(500)) })
        }
        .enumerated().map { i, s in var s = s; s.id = String(i + 1); return s }
    }

    static func logJSON(_ e: LogEntry) -> JSONValue {
        var o: [String: JSONValue] = ["id": .string(e.id), "type": .string(e.type.rawValue), "text": .string(e.text), "by": .string(e.by.rawValue)]
        if let owner = e.owner { o["owner"] = .string(owner) }
        if let due = e.due { o["due"] = .string(due) }
        if let at = e.at { o["at"] = .string(MeetingDTO.format(at)) }
        return .object(o)
    }

    // MARK: Helpers

    /// A person's picture: https only. Anything else is dropped rather than failing the whole brief.
    private static func photo(_ v: JSONValue) -> URL? {
        let raw = ["photo_url", "photo", "image_url", "image", "avatar_url", "avatar", "picture"].lazy
            .compactMap { text(v[$0]) }.first
        guard let raw, let url = URL(string: raw), url.scheme?.lowercased() == "https", url.host?.isEmpty == false else { return nil }
        return url
    }

    private static func text(_ v: JSONValue?) -> String? {
        guard let s = v?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return String(s.prefix(2000))
    }

    private static func list(_ value: JSONValue, _ kind: String) throws -> [JSONValue] {
        guard let items = value.arrayValue ?? value["items"]?.arrayValue ?? value[kind]?.arrayValue else {
            throw MCPToolError("\(kind) content needs {\"items\": [...]}.")
        }
        guard !items.isEmpty else { throw MCPToolError("\(kind) needs at least one item.") }
        guard items.count <= maxItems else { throw MCPToolError("\(kind) is limited to \(maxItems) items.") }
        return items
    }

    /// Ids for items: the given one, else a stable hash of the text (so a rewrite keeps ticks).
    struct IDs {
        var used: Set<String> = []
        mutating func next(_ given: JSONValue?, _ text: String) -> String {
            var id = given?.stringValue?.trimmingCharacters(in: .whitespaces).nilIfEmpty
                ?? given?.intValue.map(String.init) ?? StableHash.hex(text.lowercased())
            id = String(id.prefix(64))
            if id == BingoCard.freeID { id += "-1" }
            var candidate = id, n = 2
            while used.contains(candidate) { candidate = "\(id)-\(n)"; n += 1 }
            used.insert(candidate)
            return candidate
        }
    }

    private static func bingo(_ value: JSONValue, seed: String) throws -> BingoCard {
        let raw = value.arrayValue ?? value["squares"]?.arrayValue ?? value["items"]?.arrayValue ?? []
        guard raw.count <= maxItems else { throw MCPToolError("bingo is limited to \(maxItems) squares.") }
        var ids = IDs()
        var squares: [BingoSquare] = raw.compactMap { v in
            guard let t = text(v) ?? text(v["text"]) else { return nil }
            return BingoSquare(id: ids.next(v["id"], String(t.prefix(80))), text: String(t.prefix(80)))
        }
        let free = value["free_centre"]?.boolValue ?? value["free_center"]?.boolValue ?? true
        func needed(_ n: Int) -> Int { n * n - (free && n % 2 == 1 ? 1 : 0) }
        var size = min(5, max(3, value["size"]?.intValue ?? 5))
        while size > 3 && squares.count < needed(size) { size -= 1 }
        guard squares.count >= needed(size) else {
            throw MCPToolError("A bingo card needs at least \(needed(3)) squares (3×3\(free ? " with a free centre" : "")); got \(squares.count).")
        }
        if squares.count > needed(size) {
            // More than fit: pick a stable random subset for this meeting.
            var rng = SeededGenerator(seed: StableHash.value(seed + squares.map(\.text).joined()))
            squares.shuffle(using: &rng)
            squares = Array(squares.prefix(needed(size)))
        }
        return BingoCard(size: size, freeCentre: free, squares: squares)
    }
}

/// FNV-1a: stable across launches and devices (Swift's `hashValue` isn't).
public enum StableHash {
    public static func value(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100_0000_01b3 }
        return h
    }
    public static func hex(_ s: String) -> String { String(String(value(s), radix: 16).prefix(10)) }
}

/// SplitMix64.
public struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
