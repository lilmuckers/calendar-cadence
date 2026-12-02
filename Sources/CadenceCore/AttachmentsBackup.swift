import Foundation

// MARK: - Backup file

/// Settings → General → Attachments & notes: a `.cadbackup` file (JSON) with every enrichment, what the
/// user ticked and logged on them, and their own meeting notes, to restore after a reinstall or bring
/// to another Mac. Importing merges by id (the newer copy of each wins), so it's safe on a Mac that
/// already has some.
public struct AttachmentsBackup: Codable, Equatable, Sendable {
    public static let fileExtension = "cadbackup"
    public static let formatName = "cadence-attachments"
    public static let currentVersion = 1
    /// Bigger than any real backup (2000 enrichments plus notes is a few megabytes).
    public static let maxFileSize = 100_000_000

    public var format: String
    public var version: Int
    public var exported: Date
    public var appVersion: String?
    public var enrichments: EnrichmentBook
    public var notes: NotesBook

    public init(enrichments: EnrichmentBook, notes: NotesBook, exported: Date = Date(), appVersion: String? = nil) {
        format = Self.formatName
        version = Self.currentVersion
        self.exported = exported
        self.appVersion = appVersion
        self.enrichments = enrichments
        self.notes = notes
    }

    public enum ReadError: LocalizedError, Equatable {
        case notABackup
        case newerVersion(Int)

        public var errorDescription: String? {
            switch self {
            case .notABackup: return "This isn't a Cadence attachments backup."
            case .newerVersion: return "This backup was made by a newer version of Cadence. Update Cadence, then import it again."
            }
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes, .prettyPrinted]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    public func data() throws -> Data { try Self.encoder.encode(self) }

    public static func read(_ data: Data) throws -> AttachmentsBackup {
        struct Header: Decodable { var format: String?; var version: Int? }
        guard let header = try? decoder.decode(Header.self, from: data), header.format == formatName else {
            throw ReadError.notABackup
        }
        if let v = header.version, v > currentVersion { throw ReadError.newerVersion(v) }
        return try decoder.decode(AttachmentsBackup.self, from: data)
    }

    public var isEmpty: Bool { enrichments.isEmpty && notes.written.isEmpty }
}

/// What a merge did, for the confirmation and the result message.
public struct MergeCount: Equatable, Sendable {
    public var added = 0
    public var updated = 0
    public init(added: Int = 0, updated: Int = 0) { self.added = added; self.updated = updated }
    public var changed: Int { added + updated }
}

extension EnrichmentBook {
    /// Brings in `other`'s enrichments and states: missing ones are added, and ones in both are replaced
    /// when `other`'s copy is newer. Counts enrichments only (states ride along with them).
    @discardableResult
    public mutating func merge(_ other: EnrichmentBook) -> MergeCount {
        var count = MergeCount()
        for e in other.items {
            if let i = items.firstIndex(where: { $0.id == e.id }) {
                if e.updated > items[i].updated { items[i] = e; count.updated += 1 }
            } else {
                items.append(e)
                count.added += 1
            }
        }
        let ids = Set(items.map(\.id))
        for s in other.states where ids.contains(s.enrichmentID) {
            if let i = states.firstIndex(where: { $0.enrichmentID == s.enrichmentID && $0.meetingID == s.meetingID }) {
                if s.updated > states[i].updated { states[i] = s }
            } else {
                states.append(s)
            }
        }
        return count
    }
}

extension NotesBook {
    /// Brings in `other`'s notes (the newer copy of each wins) and its on/off choices for meetings
    /// that don't have one here. Counts notes with text.
    @discardableResult
    public mutating func merge(_ other: NotesBook) -> MergeCount {
        var count = MergeCount()
        for (id, note) in other.notes {
            if let mine = notes[id] {
                if note.updated > mine.updated && note.markdown != mine.markdown {
                    notes[id] = note
                    if !note.isEmpty { count.updated += 1 }
                }
            } else {
                notes[id] = note
                if !note.isEmpty { count.added += 1 }
            }
        }
        for (id, on) in other.overrides where overrides[id] == nil {
            overrides[id] = on
            if let end = other.overrideEnds[id] { overrideEnds[id] = end }
        }
        return count
    }
}

// MARK: - Re-attaching after a move

/// Rewrites stored meeting ids so attachments and notes find their meetings again on another Mac, or
/// after an account is removed and added back. Google and Microsoft ids include Cadence's own id for
/// the sign-in (`gcal:gcal:<account>:<calendar>:<event>`), which is new each time an account is added,
/// so an old calendar is matched to the connected one with the same provider calendar id. macOS
/// Calendar ids are local to the Mac, so an old event is matched to a loaded one with the same title
/// and start time, and every id from that event (other occurrences, its series) follows.
public struct MeetingIDRemap: Equatable, Sendable {
    /// Old calendar id → connected calendar id (Google and Microsoft).
    public var calendars: [String: String] = [:]
    /// Old macOS Calendar event identifier → current one.
    public var eventBases: [String: String] = [:]

    public init(calendars: [String: String] = [:], eventBases: [String: String] = [:]) {
        self.calendars = calendars
        self.eventBases = eventBases
    }

    public var isEmpty: Bool { calendars.isEmpty && eventBases.isEmpty }

    /// A meeting or series id with old parts swapped for current ones; unchanged when nothing maps.
    public func map(_ id: String) -> String {
        if let p = Self.accountScoped(id) {
            guard let new = calendars[p.calendar] else { return id }
            return "\(p.kind):\(new):\(p.rest)"
        }
        guard Self.isLocalEvent(id) else { return id }
        if let at = Self.startSuffix(id) {
            let base = String(id[..<at])
            guard let new = eventBases[base] else { return id }
            return new + id[at...]
        }
        return eventBases[id] ?? id
    }

    public func mapCalendar(_ id: String) -> String { calendars[id] ?? id }

    /// Works out the remap for what's stored, against the calendars that are connected and the meetings
    /// loaded. Only touches ids that no longer resolve, and only maps when there's one clear match.
    public static func build(enrichments: EnrichmentBook, notes: NotesBook, calendars: [CalendarInfo], known: [Meeting]) -> MeetingIDRemap {
        var out = MeetingIDRemap()

        // Calendars (Google, Microsoft).
        let current = Set(calendars.map(\.id))
        var storedCalendars: Set<String> = []
        var accountNames: [String: String] = [:] // old calendar id → its account's name, when stored
        func note(_ meetingID: String?, sourceTitle: String? = nil) {
            guard let meetingID, let p = accountScoped(meetingID), !current.contains(p.calendar) else { return }
            storedCalendars.insert(p.calendar)
            if let sourceTitle, !sourceTitle.isEmpty, accountNames[p.calendar] == nil { accountNames[p.calendar] = sourceTitle }
        }
        for e in enrichments.items {
            note(e.meetingID, sourceTitle: e.meeting?.calendar.sourceTitle)
            note(e.seriesID)
        }
        for s in enrichments.states { note(s.meetingID) }
        for n in notes.notes.values { note(n.meetingID); note(n.seriesID) }
        for id in notes.overrides.keys { note(id) }
        for old in storedCalendars {
            guard let o = calendarParts(old) else { continue }
            var candidates = calendars.filter { c in
                guard let p = calendarParts(c.id) else { return false }
                return p.kind == o.kind && p.calendar == o.calendar
            }
            if candidates.count > 1, let sourceTitle = accountNames[old] {
                candidates = candidates.filter { $0.sourceTitle == sourceTitle }
            }
            if candidates.count == 1 { out.calendars[old] = candidates[0].id }
        }

        // macOS Calendar events.
        let loadedBases = Set(known.compactMap { m in
            isLocalEvent(m.id) ? startSuffix(m.id).map { String(m.id[..<$0]) } : nil
        })
        let knownIDs = Set(known.map(\.id))
        var occurrences: [(id: String, title: String, start: Date)] = []
        for e in enrichments.items { if let m = e.meeting { occurrences.append((m.id, m.title, m.start)) } }
        for n in notes.notes.values { occurrences.append((n.meetingID, n.title, n.start)) }
        var conflicting = Set<String>()
        for o in occurrences where isLocalEvent(o.id) && !knownIDs.contains(o.id) {
            guard let at = startSuffix(o.id) else { continue }
            let base = String(o.id[..<at])
            guard !loadedBases.contains(base), !conflicting.contains(base) else { continue }
            let matches = known.filter { isLocalEvent($0.id) && $0.title == o.title && $0.start == o.start }
            guard matches.count == 1, let mAt = startSuffix(matches[0].id) else { continue }
            let new = String(matches[0].id[..<mAt])
            if let existing = out.eventBases[base], existing != new {
                out.eventBases[base] = nil
                conflicting.insert(base)
            } else {
                out.eventBases[base] = new
            }
        }
        return out
    }

    /// `gcal:gcal:<account>:<calendar>:<rest>` (and `msft:`) → its parts; calendar is `gcal:<account>:<calendar>`.
    static func accountScoped(_ id: String) -> (kind: String, calendar: String, rest: Substring)? {
        let parts = id.split(separator: ":", maxSplits: 4, omittingEmptySubsequences: false)
        guard parts.count == 5, parts[0] == parts[1], accountKinds.contains(String(parts[0])) else { return nil }
        return (String(parts[0]), parts[1...3].joined(separator: ":"), parts[4])
    }

    /// `gcal:<account>:<calendar>` → kind and the provider's calendar id.
    static func calendarParts(_ id: String) -> (kind: String, calendar: Substring)? {
        let parts = id.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, accountKinds.contains(String(parts[0])) else { return nil }
        return (String(parts[0]), parts[2])
    }

    private static let accountKinds: Set<String> = ["gcal", "msft"]

    /// A macOS Calendar (EventKit) id: not from Google, Microsoft or a subscribed feed.
    static func isLocalEvent(_ id: String) -> Bool {
        !id.hasPrefix("gcal:") && !id.hasPrefix("msft:") && !id.hasPrefix("ics:")
    }

    /// Where `@<start>` begins in an occurrence id, if it has one.
    static func startSuffix(_ id: String) -> String.Index? {
        guard let at = id.lastIndex(of: "@") else { return nil }
        let digits = id[id.index(after: at)...]
        return !digits.isEmpty && digits.allSatisfy(\.isNumber) ? at : nil
    }
}

extension EnrichmentBook {
    /// Applies `remap` to every stored id. Returns whether anything changed.
    @discardableResult
    public mutating func remapIDs(_ remap: MeetingIDRemap) -> Bool {
        guard !remap.isEmpty else { return false }
        let before = self
        for i in items.indices {
            items[i].meetingID = remap.map(items[i].meetingID)
            items[i].seriesID = items[i].seriesID.map(remap.map)
            if var m = items[i].meeting {
                m.id = remap.map(m.id)
                m.series = m.series.map(remap.map)
                m.calendar.id = remap.mapCalendar(m.calendar.id)
                items[i].meeting = m
            }
        }
        var merged: [EnrichmentState] = []
        for var s in states {
            s.meetingID = remap.map(s.meetingID)
            if let i = merged.firstIndex(where: { $0.enrichmentID == s.enrichmentID && $0.meetingID == s.meetingID }) {
                if s.updated > merged[i].updated { merged[i] = s }
            } else {
                merged.append(s)
            }
        }
        states = merged
        return self != before
    }
}

extension NotesBook {
    /// Applies `remap` to every stored id. Returns whether anything changed.
    @discardableResult
    public mutating func remapIDs(_ remap: MeetingIDRemap) -> Bool {
        guard !remap.isEmpty else { return false }
        let before = self
        var newNotes: [String: MeetingNote] = [:]
        for (id, var note) in notes {
            let key = remap.map(id)
            note.meetingID = key
            note.seriesID = note.seriesID.map(remap.map)
            note.calendarID = remap.mapCalendar(note.calendarID)
            if let other = newNotes[key], other.updated >= note.updated { continue }
            newNotes[key] = note
        }
        notes = newNotes
        var newOverrides: [String: Bool] = [:], newEnds: [String: Date] = [:]
        for (id, on) in overrides {
            let key = remap.map(id)
            // The one that was already under the current id wins.
            if newOverrides[key] != nil, key != id { continue }
            newOverrides[key] = on
            newEnds[key] = overrideEnds[id]
        }
        overrides = newOverrides
        overrideEnds = newEnds
        return self != before
    }
}
