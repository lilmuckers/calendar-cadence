import Foundation
import Testing
@testable import CadenceCore

private let work = CalendarInfo(id: "work", title: "Work", sourceTitle: "Google", color: .gray)
private let home = CalendarInfo(id: "home", title: "Home", sourceTitle: "iCloud", color: .gray)
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 86_400

private func meeting(_ id: String = "m1", calendar: CalendarInfo = work, start: Date = t0, attendees: [Attendee] = []) -> Meeting {
    Meeting(id: id, title: "Weekly sync", start: start, end: start.addingTimeInterval(3600), calendar: calendar, attendees: attendees)
}

/// Whether `body` throws an `MCPToolError` when run against a copy of `book`.
private func refused<T>(_ book: NotesBook, _ body: (inout NotesBook) throws -> T) -> Bool {
    var copy = book
    do { _ = try body(&copy); return false } catch is MCPToolError { return true } catch { return false }
}

private func r(_ location: Int, _ length: Int = 0) -> NSRange { NSRange(location: location, length: length) }

@Suite("Meeting notes")
struct MeetingNotesTests {
    // MARK: NotesBook

    @Test func overrideBeatsCalendarDefault() {
        var book = NotesBook()
        let m = meeting(), other = meeting("m2", calendar: home)
        #expect(book.isEnabled(m, calendarDefaults: ["work"]))
        #expect(!book.isEnabled(other, calendarDefaults: ["work"]))
        book.setEnabled(m, false)
        book.setEnabled(other, true)
        #expect(!book.isEnabled(m, calendarDefaults: ["work"]))
        #expect(book.isEnabled(other, calendarDefaults: ["work"]))
    }

    @Test func saveReportsChanges() {
        var book = NotesBook()
        let m = meeting()
        let changed1 = book.save(m, markdown: "", now: t0)           // nothing to store yet
        #expect(!changed1)
        let changed2 = book.save(m, markdown: "Hello", now: t0)
        #expect(changed2)
        let changed3 = book.save(m, markdown: "Hello", now: t0 + 5)  // unchanged
        #expect(!changed3)
        #expect(book.note(for: m.id)?.updated == t0)
        let changed4 = book.save(m, markdown: "Hello!", now: t0 + 10)
        #expect(changed4)
        #expect(book.note(for: m.id)?.updated == t0 + 10)
        #expect(book.note(for: m.id)?.created == t0)
        book.save(m, markdown: String(repeating: "x", count: NotesBook.maxLength + 10))
        #expect(book.note(for: m.id)?.markdown.count == NotesBook.maxLength)
    }

    @Test func writtenMeetingsSkipsEmptyNotesAndUsesStandIns() {
        var book = NotesBook()
        let loaded = meeting("m1"), gone = meeting("m2", calendar: home, start: t0 - day), blank = meeting("m3")
        book.save(loaded, markdown: "Agenda", now: t0)
        book.save(gone, markdown: "Old notes", now: t0)
        book.save(blank, markdown: "Draft", now: t0)
        book.save(blank, markdown: "  \n ", now: t0)                 // emptied again: whitespace only
        let list = book.writtenMeetings(known: [loaded], calendars: [home])
        #expect(Set(list.map(\.id)) == ["m1", "m2"])
        #expect(list.first { $0.id == "m1" } == loaded)
        let standIn = list.first { $0.id == "m2" }
        #expect(standIn?.title == "Weekly sync")
        #expect(standIn?.start == t0 - day)
        #expect(standIn?.calendar == home)
    }

    @Test func standInWithoutItsCalendar() {
        var book = NotesBook()
        let m = Meeting(id: "s@1", title: "Standup", start: t0, end: t0 + 900, calendar: work, recurs: true, series: "s")
        book.save(m, markdown: "x", now: t0)
        let standIn = book.note(for: "s@1")!.placeholder(calendar: nil)
        #expect(standIn.calendar.id == "work")
        #expect(standIn.recurs)
        #expect(standIn.seriesID == "s")
    }

    @Test func linkKinds() {
        func kind(_ s: String) -> LinkKind { LinkKind(URL(string: s)!) }
        #expect(kind("mailto:priya@example.com") == .person)
        #expect(kind("file:///Users/me/plan.key") == .file)
        #expect(kind("https://example.com/files/Q3%20plan.PDF") == .file)
        #expect(kind("https://docs.google.com/document/d/abc/edit") == .file)
        #expect(kind("https://acme.sharepoint.com/sites/x/y") == .file)
        #expect(kind("https://www.dropbox.com/s/abc") == .file)
        #expect(kind("https://example.com/dashboard") == .web)
        #expect(kind("https://notdropbox.com/x") == .web)
    }

    @Test func mailLinksGoToTheAccountsWebmail() {
        #expect(MailLink.webmail(for: .google) == .gmail)
        #expect(MailLink.webmail(for: .googleViaMac) == .gmail)
        #expect(MailLink.webmail(for: .microsoft) == .outlook)
        #expect(MailLink.webmail(for: .iCloud) == nil)
        let mailto = URL(string: "mailto:priya@example.com?subject=Design%20review&cc=sam@example.com")!
        let gmail = MailLink.composeURL(mailto, webmail: .gmail, account: "me@work.example")!
        let g = URLComponents(url: gmail, resolvingAgainstBaseURL: false)!
        #expect(g.host == "mail.google.com")
        let gq = Dictionary(uniqueKeysWithValues: (g.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(gq == ["authuser": "me@work.example", "view": "cm", "fs": "1", "to": "priya@example.com",
                       "cc": "sam@example.com", "su": "Design review"])
        let outlook = MailLink.composeURL(URL(string: "mailto:sam@example.com")!, webmail: .outlook)!
        #expect(outlook.absoluteString == "https://outlook.office.com/mail/deeplink/compose?to=sam@example.com")
        #expect(MailLink.composeURL(URL(string: "https://example.com")!, webmail: .gmail) == nil)
        #expect(MailLink.accountEmail("Work (me@work.example)") == "me@work.example")
        #expect(MailLink.accountEmail("Google") == nil)
    }

    @Test func appendAddsALineAndSwitchesNotesOn() throws {
        var book = NotesBook()
        let m = meeting()
        try book.append("First", to: m, now: t0)
        #expect(book.note(for: m.id)?.markdown == "First")
        #expect(book.isEnabled(m, calendarDefaults: []))
        try book.append("- Second\n", to: m, now: t0 + 1)
        #expect(book.note(for: m.id)?.markdown == "First\n- Second")
        try book.append("Third", meetingID: m.id, now: t0 + 2)
        #expect(book.note(for: m.id)?.markdown == "First\n- Second\nThird")
        #expect(refused(book) { try $0.append("   ", to: m) })
        #expect(refused(book) { try $0.append("x", meetingID: "nope") })
        #expect(refused(book) { try $0.append(String(repeating: "y", count: NotesBook.maxLength), to: m) })
    }

    @Test func prunesNinetyDaysAfterTheMeeting() {
        var book = NotesBook()
        let old = meeting("old", start: t0), recent = meeting("new", start: t0 + 60 * day)
        book.save(old, markdown: "old notes", now: t0)
        book.save(recent, markdown: "new notes", now: t0)
        book.setEnabled(old, true)
        book.setEnabled(recent, false)
        book.prune(now: t0 + 89 * day)
        #expect(book.notes.count == 2)
        book.prune(now: t0 + 91 * day)
        #expect(book.notes.keys.sorted() == ["new"])
        #expect(book.overrides == ["new": false])
    }

    @Test func sliceKeepsOnlyThoseMeetings() {
        var book = NotesBook()
        let a = meeting("a"), b = meeting("b")
        book.save(a, markdown: "A")
        book.save(b, markdown: "B")
        book.setEnabled(b, true)
        let slice = book.slice(for: [a])
        #expect(slice.notes.keys.sorted() == ["a"])
        #expect(slice.overrides.isEmpty)
    }

    @Test func decodesOldOrPartialJSON() throws {
        let empty = try JSONDecoder().decode(NotesBook.self, from: Data("{}".utf8))
        #expect(empty == NotesBook())
        let partial = try JSONDecoder().decode(NotesBook.self, from: Data(#"{"notes":{"m1":{"meetingID":"m1","markdown":"hi"}}}"#.utf8))
        #expect(partial.notes["m1"]?.markdown == "hi")
        #expect(partial.overrides.isEmpty)
    }

    // MARK: Formatting

    @Test func boldWrapsAndUnwraps() {
        let (t1, s1) = MarkdownFormatting.apply(.bold, to: "make this loud", selection: r(5, 4))
        #expect(t1 == "make **this** loud")
        #expect(s1 == r(7, 4))
        let (t2, s2) = MarkdownFormatting.apply(.bold, to: t1, selection: s1)
        #expect(t2 == "make this loud")
        #expect(s2 == r(5, 4))
        // Selecting the markers too unwraps.
        let (t3, s3) = MarkdownFormatting.apply(.bold, to: "**x**", selection: r(0, 5))
        #expect(t3 == "x" && s3 == r(0, 1))
        // A caret inserts an empty pair with the caret inside.
        let (t4, s4) = MarkdownFormatting.apply(.bold, to: "ab", selection: r(1))
        #expect(t4 == "a****b" && s4 == r(3))
    }

    @Test func italicUsesUnderscores() {
        let (t, s) = MarkdownFormatting.apply(.italic, to: "soft", selection: r(0, 4))
        #expect(t == "_soft_" && s == r(1, 4))
        #expect(MarkdownFormatting.apply(.italic, to: t, selection: s).text == "soft")
    }

    @Test func headingsReplaceEachOther() {
        let (t1, s1) = MarkdownFormatting.apply(.h1, to: "Title", selection: r(2))
        #expect(t1 == "# Title" && s1 == r(4))
        let (t2, _) = MarkdownFormatting.apply(.h2, to: t1, selection: s1)
        #expect(t2 == "## Title")
        let (t3, _) = MarkdownFormatting.apply(.h2, to: t2, selection: r(3))
        #expect(t3 == "Title")
    }

    @Test func lineStylesCoverEveryLineInTheSelection() {
        let text = "one\ntwo\n\nthree"
        let (bullets, sel) = MarkdownFormatting.apply(.bullet, to: text, selection: r(1, 12))
        #expect(bullets == "- one\n- two\n\n- three")
        #expect(sel == r(0, (bullets as NSString).length))
        let (back, _) = MarkdownFormatting.apply(.bullet, to: bullets, selection: sel)
        #expect(back == text)
        let (quoted, _) = MarkdownFormatting.apply(.quote, to: "a\nb", selection: r(0, 3))
        #expect(quoted == "> a\n> b")
        // Only the lines the selection touches.
        let (partial, _) = MarkdownFormatting.apply(.quote, to: "a\nb\nc", selection: r(2, 1))
        #expect(partial == "a\n> b\nc")
    }

    @Test func numberedListsNumberAndRenumber() {
        let (t1, _) = MarkdownFormatting.apply(.numbered, to: "a\nb\nc", selection: r(0, 5))
        #expect(t1 == "1. a\n2. b\n3. c")
        // Carries on from a numbered line above.
        let (t2, _) = MarkdownFormatting.apply(.numbered, to: "1. a\nb", selection: r(5))
        #expect(t2 == "1. a\n2. b")
        // Turning one off renumbers the rest.
        let (t3, _) = MarkdownFormatting.apply(.numbered, to: "1. a\n2. b\n3. c\n4. d", selection: r(5))
        #expect(t3 == "1. a\nb\n1. c\n2. d")
        // Bullets become numbers.
        let (t4, _) = MarkdownFormatting.apply(.numbered, to: "- a\n- b", selection: r(0, 7))
        #expect(t4 == "1. a\n2. b")
    }

    @Test func lineStyleOnAnEmptyLastLine() {
        let (t, s) = MarkdownFormatting.apply(.bullet, to: "a\n", selection: r(2))
        #expect(t == "a\n- " && s == r(4))
    }

    @Test func rendersWhatTheToolbarWrites() {
        let blocks = MarkdownBlocks.parse("# Title\n## Sub\n1. one\n2. two\n> quoted\n- [Jane Doe](mailto:jane@x.com)")
        #expect(blocks.count == 5)
        #expect(blocks[0] == .heading(level: 1, text: "Title"))
        #expect(blocks[1] == .heading(level: 2, text: "Sub"))
        #expect(blocks[2] == .list([MarkdownListItem(text: "one", ordinal: 1), MarkdownListItem(text: "two", ordinal: 2)]))
        #expect(blocks[3] == .quote("quoted"))
    }

    // MARK: Mentions

    @Test func findsTheQueryAtTheCaret() {
        #expect(MentionMatcher.activeQuery("@ja", caret: 3)?.query == "ja")
        #expect(MentionMatcher.activeQuery("@ja", caret: 3)?.range == r(0, 3))
        #expect(MentionMatcher.activeQuery("hi @", caret: 4)?.query == "")
        #expect(MentionMatcher.activeQuery("note\n@sam.k", caret: 11)?.query == "sam.k")
        #expect(MentionMatcher.activeQuery("mail jane@x.com", caret: 15) == nil)
        #expect(MentionMatcher.activeQuery("@jane doe", caret: 9) == nil)
        #expect(MentionMatcher.activeQuery("plain", caret: 5) == nil)
    }

    @Test func ranksNamesThenEmails() {
        let people = [
            Attendee(name: "Amy Jones", email: "amy@x.com"),
            Attendee(name: "Jane Doe", email: "jane@x.com"),
            Attendee(name: "Bob", email: "jabba@x.com"),
            Attendee(name: "Room 4", email: "room4@x.com", isResource: true),
            Attendee(name: "Marjorie", email: "marj@x.com"),
        ]
        #expect(MentionMatcher.suggestions("ja", attendees: people).map(\.label) == ["Jane Doe", "Bob"])
        #expect(MentionMatcher.suggestions("jo", attendees: people).map(\.label) == ["Amy Jones", "Marjorie"])
        #expect(MentionMatcher.suggestions("", attendees: people).count == 4)
        #expect(MentionMatcher.suggestions("room", attendees: people).isEmpty)
    }

    @Test func briefsAddProfilesAndPeople() {
        let attendees = [
            Attendee(name: "Jane Doe", email: "jane@x.com"),
            Attendee(email: "sam.okafor@x.com"),
            Attendee(name: "Bob"),
            Attendee(name: "Room 4", isResource: true),
        ]
        let briefs = [
            PersonBrief(id: "1", name: "Jane Doe", email: "JANE@x.com", role: "PM", notes: "Owns the roadmap"),
            PersonBrief(id: "2", name: "Sam Okafor", email: "sam.okafor@x.com", role: "Design lead"),
            PersonBrief(id: "3", name: "Bob", role: "Finance"),
            PersonBrief(id: "4", name: "Priya Shah", email: "priya@x.com", role: "Exec sponsor",
                        photo: URL(string: "https://example.com/p.jpg")),
        ]
        let people = MentionMatcher.people(attendees: attendees, briefs: briefs)
        #expect(people.map(\.name) == ["Jane Doe", "Sam Okafor", "Bob", "Priya Shah"])
        #expect(people.map(\.role) == ["PM", "Design lead", "Finance", "Exec sponsor"])
        #expect(people[0].notes == "Owns the roadmap")
        #expect(people[1].attendee != nil)         // the address-only attendee got the brief's name
        #expect(people[3].attendee == nil && people[3].photo != nil)
        // Briefed people can be found and mentioned too.
        let found = MentionMatcher.suggestions("pri", people: people)
        #expect(found.map(\.name) == ["Priya Shah"])
        #expect(MentionMatcher.insertion(for: found[0]) == "[Priya Shah](mailto:priya@x.com)")
        #expect(MentionMatcher.suggestions("sam", people: people).first?.name == "Sam Okafor")
    }

    @Test func insertsAMailtoLink() {
        #expect(MentionMatcher.insertion(for: Attendee(name: "Jane Doe", email: "Jane@X.com")) == "[Jane Doe](mailto:jane@x.com)")
        #expect(MentionMatcher.insertion(for: Attendee(name: "Bob")) == "Bob")
    }

    // MARK: References

    @Test func hashOpensTheReferenceList() {
        let found = MentionMatcher.activeMention("see #road", caret: 9)
        #expect(found?.trigger == .reference)
        #expect(found?.query == "road")
        #expect(found?.range == r(4, 5))
        #expect(MentionMatcher.activeMention("@ja", caret: 3)?.trigger == .person)
        #expect(MentionMatcher.activeMention("# Heading", caret: 9) == nil)     // a heading ends at the space
        #expect(MentionMatcher.activeMention("x.com/a#b", caret: 9) == nil)     // a fragment, not a trigger
        #expect(MentionMatcher.activeQuery("#road", caret: 5) == nil)           // "@" only
    }

    @Test func referencesComeFromTheAttachments() {
        let u = { (s: String) in URL(string: s)! }
        let enrichments = [
            Enrichment(id: "e1", meetingID: "m1", title: "Links", content: .links([
                EnrichmentLink(id: "l1", title: "Roadmap", url: u("https://docs.google.com/document/d/1")),
                EnrichmentLink(id: "l2", title: "Status page", url: u("https://status.example.com")),
                EnrichmentLink(id: "l3", title: "Dup", url: u("https://status.example.com")),
                EnrichmentLink(id: "l4", title: "Mail", url: u("mailto:a@x.com")),
            ])),
            Enrichment(id: "e2", meetingID: "m1", title: "Pre-read",
                       content: .markdown("Read [the RFC](https://github.com/o/r/pull/9) and https://example.com/q3.pdf first."),
                       sources: [EnrichmentSource(id: "s1", name: "Budget sheet", url: u("https://example.com/budget.xlsx")),
                                 EnrichmentSource(id: "s2", name: "Own knowledge")]),
        ]
        let refs = MentionMatcher.references(enrichments: enrichments)
        #expect(refs.map(\.title) == ["Roadmap", "Status page", "the RFC", "q3.pdf", "Budget sheet"])
        #expect(refs.map(\.kind) == [.file, .link, .link, .file, .file])
        #expect(refs[2].from == "Pre-read")
        #expect(MentionMatcher.suggestions("rfc", references: refs).map(\.title) == ["the RFC"])
        #expect(MentionMatcher.suggestions("sheet", references: refs).map(\.title) == ["Budget sheet"])
        #expect(MentionMatcher.suggestions("github", references: refs).map(\.title) == ["the RFC"])
        #expect(MentionMatcher.suggestions("", references: refs).count == 5)
        #expect(MentionMatcher.insertion(for: refs[0]) == "[Roadmap](https://docs.google.com/document/d/1)")
        #expect(MentionMatcher.insertion(for: MentionReference(title: "a [b]", url: u("https://x.com/a)")))
                == "[a (b)](https://x.com/a%29)")
    }

    // MARK: Tools

    private func ctx(_ meetings: [Meeting], current: Meeting? = nil, defaults: Set<String> = []) -> NoteTools.Context {
        NoteTools.Context(meeting: { id in meetings.first { $0.id == id } }, current: current, calendarDefaults: defaults,
                          hiddenCalendar: { $0 == "home" })
    }

    @Test func getDefaultsToTheCurrentMeetingThenTheLatestNote() throws {
        var book = NotesBook()
        let a = meeting("a", start: t0), b = meeting("b", start: t0 + 7200)
        book.save(a, markdown: "A notes", now: t0)
        book.save(b, markdown: "B notes", now: t0)
        let live = try NoteTools.call("get_meeting_notes", [:], book: &book, context: ctx([a, b], current: a), now: t0 + 60)
        #expect(live.result["markdown"]?.stringValue == "A notes")
        #expect(live.result["enabled"]?.boolValue == false)
        #expect(live.saved == nil)
        let latest = try NoteTools.call("get_meeting_notes", [:], book: &book, context: ctx([a, b]), now: t0 + 9000)
        #expect(latest.result["meeting_id"]?.stringValue == "b")
        let byID = try NoteTools.call("get_meeting_notes", ["meeting_id": "a"], book: &book, context: ctx([]), now: t0)
        #expect(byID.result["title"]?.stringValue == "Weekly sync")
        #expect(refused(book) { try NoteTools.call("get_meeting_notes", ["meeting_id": "zzz"], book: &$0, context: ctx([a])) })
        #expect(refused(NotesBook()) { try NoteTools.call("get_meeting_notes", [:], book: &$0, context: ctx([])) })
    }

    @Test func listLeavesOutTheTextAndHiddenCalendars() throws {
        var book = NotesBook()
        book.save(meeting("a", start: t0), markdown: "A")
        book.save(meeting("b", start: t0 + 2 * day), markdown: "B")
        book.save(meeting("c", calendar: home, start: t0), markdown: "secret")
        let all = try NoteTools.call("list_meeting_notes", [:], book: &book, context: ctx([]))
        let list = all.result["notes"]?.arrayValue ?? []
        #expect(list.compactMap { $0["meeting_id"]?.stringValue } == ["b", "a"])
        #expect(list.first?["markdown"] == nil)
        let from = MeetingDTO.format(t0 + day)
        let later = try NoteTools.call("list_meeting_notes", ["from": .string(from)], book: &book, context: ctx([]))
        #expect(later.result["notes"]?.arrayValue?.count == 1)
    }

    @Test func appendGoesToTheCurrentMeeting() throws {
        var book = NotesBook()
        let m = meeting()
        let out = try NoteTools.call("append_meeting_note", ["text": "- [ ] Send deck"], book: &book, context: ctx([m], current: m), now: t0)
        #expect(out.saved?.markdown == "- [ ] Send deck")
        #expect(out.result["notes"]?["enabled"]?.boolValue == true)
        #expect(refused(book) { try NoteTools.call("append_meeting_note", ["text": "x"], book: &$0, context: ctx([m])) })
        #expect(refused(book) { try NoteTools.call("append_meeting_note", ["meeting_id": "m1"], book: &$0, context: ctx([m])) })
        let event = NoteTools.savedEvent(out.saved!)
        #expect(event.type == "notes.saved")
        #expect(event.data["meeting_id"]?.stringValue == "m1")
    }

    @Test func toolsAreListedWithTheRightHints() {
        let get = MCPCatalog.tool("get_meeting_notes")?.definition
        let append = MCPCatalog.tool("append_meeting_note")?.definition
        #expect(MCPCatalog.tool("list_meeting_notes") != nil)
        #expect(get?["annotations"]?["readOnlyHint"]?.boolValue == true)
        #expect(append?["annotations"]?["readOnlyHint"]?.boolValue == false)
        #expect(append?["annotations"]?["openWorldHint"]?.boolValue == false)
        #expect(MCPCatalog.tool("append_meeting_note")?.isAction == false)
    }

    // MARK: Export & sync

    @Test func exportsWithAHeader() {
        let m = meeting(attendees: [Attendee(name: "Jane Doe", email: "jane@x.com"), Attendee(name: "Room", isResource: true)])
        var note = MeetingNote(meeting: m, markdown: "\n- Ship it\n\n", now: t0)
        note.title = "Weekly sync"
        let out = NoteExport.markdown(note, meeting: m, timeZone: TimeZone(identifier: "UTC")!, locale: Locale(identifier: "en_GB"))
        #expect(out.hasPrefix("# Weekly sync\n\n**Date:** "))
        #expect(out.contains("2027"))
        #expect(out.contains("**Attendees:** Jane Doe\n"))
        #expect(!out.contains("Room"))
        #expect(out.hasSuffix("---\n\n- Ship it\n"))
        note.title = "Q1: plan/review"
        #expect(NoteExport.filename(note, timeZone: TimeZone(identifier: "UTC")!) == "2027-01-15 Q1- plan-review.md")
    }

    @Test func snapshotRoundTripsWithAndWithoutNotes() throws {
        var book = NotesBook()
        book.save(meeting(), markdown: "hi", now: t0)
        let with = CompanionSnapshot(macName: "Mac", generatedAt: t0, meetings: [meeting()], notes: book)
        let decoded = try JSONDecoder().decode(CompanionSnapshot.self, from: JSONEncoder().encode(with))
        #expect(decoded.notes == book)
        let without = CompanionSnapshot(macName: "Mac", generatedAt: t0, meetings: [])
        let old = try JSONDecoder().decode(CompanionSnapshot.self, from: JSONEncoder().encode(without))
        #expect(old.notes == nil)
    }
}
