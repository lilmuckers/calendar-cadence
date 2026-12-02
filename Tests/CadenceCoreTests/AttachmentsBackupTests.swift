import Foundation
import Testing
@testable import CadenceCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private let oldGoogle = CalendarInfo(id: "gcal:OLD-ACCOUNT:me@example.com", title: "Me", sourceTitle: "me@example.com", color: .gray, kind: .google)
private let newGoogle = CalendarInfo(id: "gcal:NEW-ACCOUNT:me@example.com", title: "Me", sourceTitle: "me@example.com", color: .gray, kind: .google)
private let local = CalendarInfo(id: "LOCALCAL", title: "Home", sourceTitle: "iCloud", color: .gray)

private func meeting(_ id: String, title: String = "Planning", start: Date = t0, calendar: CalendarInfo, recurs: Bool = false) -> Meeting {
    Meeting(id: id, title: title, start: start, end: start.addingTimeInterval(3600), calendar: calendar, recurs: recurs)
}

private func enrichment(_ id: String, on m: Meeting, series: Bool = false, updated: Date = t0, text: String = "Hello") -> Enrichment {
    Enrichment(id: id, meetingID: m.id, seriesID: series ? m.seriesID : nil, title: "Notes", content: .markdown(text),
               created: t0, updated: updated, meetingEnd: m.end, meeting: m)
}

@Suite("Attachments backup")
struct AttachmentsBackupTests {
    // MARK: File

    @Test func roundTrips() throws {
        let m = meeting("gcal:\(oldGoogle.id):ev1", calendar: oldGoogle)
        var notes = NotesBook()
        notes.save(m, markdown: "My notes", now: t0)
        let backup = AttachmentsBackup(enrichments: EnrichmentBook(items: [enrichment("e1", on: m)],
                                                                   states: [EnrichmentState(enrichmentID: "e1", meetingID: m.id, checked: ["a"], updated: t0)]),
                                       notes: notes, exported: t0, appVersion: "1.2.3")
        let read = try AttachmentsBackup.read(backup.data())
        #expect(read == backup)
    }

    @Test func refusesOtherFilesAndNewerVersions() throws {
        #expect(throws: AttachmentsBackup.ReadError.notABackup) { try AttachmentsBackup.read(Data("{\"items\":[]}".utf8)) }
        #expect(throws: AttachmentsBackup.ReadError.notABackup) { try AttachmentsBackup.read(Data("not json".utf8)) }
        let future = Data(#"{"format":"cadence-attachments","version":99}"#.utf8)
        #expect(throws: AttachmentsBackup.ReadError.newerVersion(99)) { try AttachmentsBackup.read(future) }
    }

    // MARK: Merge

    @Test func mergeKeepsTheNewerCopy() {
        let m = meeting("gcal:\(newGoogle.id):ev1", calendar: newGoogle)
        var mine = EnrichmentBook(items: [enrichment("e1", on: m, updated: t0, text: "mine"),
                                          enrichment("e2", on: m, updated: t0.addingTimeInterval(100), text: "mine")],
                                  states: [EnrichmentState(enrichmentID: "e1", meetingID: m.id, checked: ["a"], updated: t0)])
        let theirs = EnrichmentBook(items: [enrichment("e1", on: m, updated: t0.addingTimeInterval(50), text: "theirs"),
                                            enrichment("e2", on: m, updated: t0, text: "theirs"),
                                            enrichment("e3", on: m, text: "theirs")],
                                    states: [EnrichmentState(enrichmentID: "e1", meetingID: m.id, checked: ["b"], updated: t0.addingTimeInterval(50)),
                                             EnrichmentState(enrichmentID: "gone", meetingID: m.id, checked: ["c"], updated: t0)])
        let count = mine.merge(theirs)
        #expect(count == MergeCount(added: 1, updated: 1))
        #expect(mine.enrichment(id: "e1")?.content == .markdown("theirs"))
        #expect(mine.enrichment(id: "e2")?.content == .markdown("mine"))
        #expect(mine.enrichment(id: "e3") != nil)
        #expect(mine.state("e1", meetingID: m.id).checked == ["b"])
        #expect(!mine.states.contains { $0.enrichmentID == "gone" })
        // Merging again changes nothing.
        let again = mine.merge(theirs)
        #expect(again == MergeCount())
    }

    @Test func notesMergeKeepsTheNewerAndExistingChoices() {
        let a = meeting("A@1", calendar: local), b = meeting("B@1", calendar: local)
        var mine = NotesBook()
        mine.save(a, markdown: "mine", now: t0.addingTimeInterval(10))
        mine.setEnabled(a, false)
        var theirs = NotesBook()
        theirs.save(a, markdown: "older", now: t0)
        theirs.save(b, markdown: "new", now: t0)
        theirs.setEnabled(a, true)
        theirs.setEnabled(b, true)
        let count = mine.merge(theirs)
        #expect(count == MergeCount(added: 1, updated: 0))
        #expect(mine.note(for: a.id)?.markdown == "mine")
        #expect(mine.note(for: b.id)?.markdown == "new")
        #expect(mine.overrides[a.id] == false)
        #expect(mine.overrides[b.id] == true)
    }

    // MARK: Re-attaching

    @Test func remapsGoogleIDsToTheNewSignIn() {
        let old = meeting("gcal:\(oldGoogle.id):ev1_20270101T100000Z", calendar: oldGoogle, recurs: true)
        let new = meeting("gcal:\(newGoogle.id):ev1_20270101T100000Z", calendar: newGoogle, recurs: true)
        var book = EnrichmentBook(items: [enrichment("e1", on: old, series: true)],
                                  states: [EnrichmentState(enrichmentID: "e1", meetingID: old.id, checked: ["x"], updated: t0)])
        var notes = NotesBook()
        notes.save(old, markdown: "hi", now: t0)
        notes.setEnabled(old, true)

        let remap = MeetingIDRemap.build(enrichments: book, notes: notes, calendars: [newGoogle], known: [new])
        #expect(remap.calendars == [oldGoogle.id: newGoogle.id])
        let bookChanged = book.remapIDs(remap), notesChanged = notes.remapIDs(remap)
        #expect(bookChanged && notesChanged)

        #expect(book.enrichments(for: new).map(\.id) == ["e1"])
        #expect(book.state("e1", meetingID: new.id).checked == ["x"])
        #expect(book.items[0].meeting?.calendar.id == newGoogle.id)
        #expect(notes.note(for: new.id)?.markdown == "hi")
        #expect(notes.note(for: new.id)?.calendarID == newGoogle.id)
        #expect(notes.overrides[new.id] == true)

        // Once moved, there's nothing left to do.
        #expect(MeetingIDRemap.build(enrichments: book, notes: notes, calendars: [newGoogle], known: [new]).isEmpty)
    }

    @Test func leavesConnectedCalendarsAlone() {
        let m = meeting("gcal:\(oldGoogle.id):ev1", calendar: oldGoogle)
        let book = EnrichmentBook(items: [enrichment("e1", on: m)])
        let remap = MeetingIDRemap.build(enrichments: book, notes: NotesBook(), calendars: [oldGoogle, newGoogle], known: [])
        #expect(remap.isEmpty)
    }

    @Test func picksTheSameAccountWhenACalendarIsInTwo() {
        let shared = "team@group.calendar.google.com"
        let oldCal = CalendarInfo(id: "gcal:OLD:\(shared)", title: "Team", sourceTitle: "me@example.com", color: .gray, kind: .google)
        let mineNow = CalendarInfo(id: "gcal:NEW1:\(shared)", title: "Team", sourceTitle: "me@example.com", color: .gray, kind: .google)
        let otherNow = CalendarInfo(id: "gcal:NEW2:\(shared)", title: "Team", sourceTitle: "other@example.com", color: .gray, kind: .google)
        let book = EnrichmentBook(items: [enrichment("e1", on: meeting("gcal:\(oldCal.id):ev", calendar: oldCal))])
        let remap = MeetingIDRemap.build(enrichments: book, notes: NotesBook(), calendars: [otherNow, mineNow], known: [])
        #expect(remap.calendars == [oldCal.id: mineNow.id])
    }

    @Test func remapsMacCalendarEventsByTitleAndStart() {
        let oldOccurrence = meeting("OLDCAL:OLDEV@1800000000", calendar: local, recurs: true)
        let laterOld = "OLDCAL:OLDEV@1800604800"
        let loaded = meeting("NEWCAL:NEWEV@1800000000", calendar: local, recurs: true)
        let unrelated = meeting("NEWCAL:OTHER@1800000000", title: "Something else", calendar: local)
        var book = EnrichmentBook(items: [enrichment("e1", on: oldOccurrence, series: true)],
                                  states: [EnrichmentState(enrichmentID: "e1", meetingID: laterOld, checked: ["x"], updated: t0)])
        let remap = MeetingIDRemap.build(enrichments: book, notes: NotesBook(), calendars: [local], known: [loaded, unrelated])
        #expect(remap.eventBases == ["OLDCAL:OLDEV": "NEWCAL:NEWEV"])
        book.remapIDs(remap)
        #expect(book.enrichments(for: loaded).map(\.id) == ["e1"])
        #expect(book.states[0].meetingID == "NEWCAL:NEWEV@1800604800")
    }

    @Test func skipsAmbiguousMacCalendarMatches() {
        let old = meeting("OLD@1800000000", calendar: local)
        let book = EnrichmentBook(items: [enrichment("e1", on: old)])
        let twins = [meeting("A@1800000000", calendar: local), meeting("B@1800000000", calendar: local)]
        #expect(MeetingIDRemap.build(enrichments: book, notes: NotesBook(), calendars: [local], known: twins).isEmpty)
    }

    @Test func mapsOnlyWhatItKnows() {
        let r = MeetingIDRemap(calendars: ["gcal:A:cal": "gcal:B:cal"], eventBases: ["X": "Y"])
        #expect(r.map("gcal:gcal:A:cal:ev") == "gcal:gcal:B:cal:ev")
        #expect(r.map("gcal:gcal:C:cal:ev") == "gcal:gcal:C:cal:ev")
        #expect(r.map("X@123") == "Y@123")
        #expect(r.map("X") == "Y")
        #expect(r.map("ics:X@123") == "ics:X@123")
        #expect(r.map("Z@123") == "Z@123")
    }
}
