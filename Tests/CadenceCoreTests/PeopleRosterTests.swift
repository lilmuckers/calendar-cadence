import Foundation
import Testing
@testable import CadenceCore

private let cal = CalendarInfo(id: "c", title: "Work", sourceTitle: "Google", color: .gray)
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func meeting(attendees: [Attendee], organizer: String? = nil) -> Meeting {
    Meeting(id: "m1", title: "Review", start: t0, end: t0.addingTimeInterval(1800), calendar: cal,
            organizer: organizer.map { _ in "Ann Lee" }, organizerEmail: organizer, attendeeCount: attendees.count, attendees: attendees)
}

private let invite = [
    Attendee(name: "Me", email: "me@x.com", isSelf: true, response: .accepted),
    Attendee(name: "Jane Doe", email: "jane@x.com", response: .declined),
    Attendee(email: "bob@x.com", response: .pending),
    Attendee(name: "Room 4", email: "room4@x.com", isResource: true, response: .accepted),
]

@Suite("People roster")
struct PeopleRosterTests {
    @Test func addsAnAttendeesTabWhenNoneIsAttached() {
        let m = meeting(attendees: invite)
        let notes = Enrichment(id: "n", meetingID: m.id, title: "Notes", content: .markdown("Hi"))
        let tabs = PeopleRoster.tabs([notes], meeting: m)
        #expect(tabs.map(\.id) == ["n", PeopleRoster.attendeesID])

        let people = PeopleRoster.people(for: tabs[1], in: tabs, meeting: m)
        #expect(people.map(\.name) == ["Me", "Jane Doe", "bob@x.com"])
        #expect(people.map { $0.attendee?.response } == [.accepted, .declined, .pending])
    }

    @Test func noTabForSoloMeetingsOrWhenAPeopleTabExists() {
        let solo = meeting(attendees: [invite[0], invite[3]])
        #expect(PeopleRoster.tabs([], meeting: solo).isEmpty)

        let m = meeting(attendees: invite)
        let briefs = Enrichment(id: "p", meetingID: m.id, title: "People", content: .people([]))
        #expect(PeopleRoster.tabs([briefs], meeting: m).map(\.id) == ["p"])
    }

    @Test func briefsEnrichAttendeesAndAddAdHocPeople() {
        let m = meeting(attendees: invite, organizer: "ann@x.com")
        let a = Enrichment(id: "p1", meetingID: m.id, title: "People", content: .people([
            PersonBrief(id: "j", name: "Jane", email: "JANE@x.com", role: "PM"),
            PersonBrief(id: "s", name: "Sam Okafor", email: "sam@x.com", role: "Joining from the email thread"),
        ]))
        let b = Enrichment(id: "p2", meetingID: m.id, title: "More", content: .people([
            PersonBrief(id: "b", name: "Bob Smith", email: "bob@x.com", role: "Finance"),
        ]))
        let list = [a, b]
        let first = PeopleRoster.people(for: a, in: list, meeting: m)
        // Organiser left off the attendee list is added; rooms are left out.
        #expect(first.map(\.name) == ["Ann Lee", "Me", "Jane Doe", "Bob Smith", "Sam Okafor"])
        #expect(first.first { $0.email == "jane@x.com" }?.role == "PM")
        #expect(first.first { $0.email == "bob@x.com" }?.role == "Finance")
        #expect(first.first { $0.email == "sam@x.com" }?.attendee == nil)
        #expect(PeopleRoster.isOrganizer(first[0], of: m))
        // A later People tab lists only its own briefs.
        #expect(PeopleRoster.people(for: b, in: list, meeting: m).map(\.name) == ["Bob Smith"])
    }

    @Test func getEnrichmentsListsAttendeesWithReplies() throws {
        let m = meeting(attendees: invite, organizer: "ann@x.com")
        var book = EnrichmentBook()
        _ = try EnrichmentTools.call("add_enrichment", [
            "meeting_id": .string(m.id), "kind": "people",
            "content": ["items": [["name": "Jane", "email": "jane@x.com", "role": "PM"], ["name": "Sam", "email": "sam@x.com"]]],
            "id": "ppl",
        ], book: &book, meeting: { _ in m }, client: "Claude", now: t0)
        let got = try EnrichmentTools.call("get_enrichments", ["meeting_id": .string(m.id)], book: &book, meeting: { _ in m },
                                           client: "Claude", now: t0).result
        let people = try #require(got["attendees"]?.arrayValue)
        #expect(people.compactMap { $0["email"]?.stringValue } == ["ann@x.com", "me@x.com", "jane@x.com", "bob@x.com", "sam@x.com"])
        let ann = people[0], me = people[1], jane = people[2], sam = people[4]
        #expect(ann["organizer"]?.boolValue == true)
        #expect(me["is_user"]?.boolValue == true)
        #expect(jane["response"]?.stringValue == "declined")
        #expect(jane["enrichment_id"]?.stringValue == "ppl")
        #expect(jane["brief_id"]?.stringValue != nil)
        #expect(sam["on_invite"]?.boolValue == false)
        #expect(sam["response"] == nil)
        #expect(people[3]["brief_id"] == nil)
    }

    @Test func providersReadReplies() throws {
        let ics = """
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:r1
        SUMMARY:Sync
        DTSTART:20261117T100000Z
        DTEND:20261117T110000Z
        ATTENDEE;CN=Jane;PARTSTAT=ACCEPTED:mailto:jane@x.com
        ATTENDEE;PARTSTAT=TENTATIVE:mailto:bob@x.com
        ATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:sam@x.com
        ATTENDEE:mailto:kim@x.com
        END:VEVENT
        END:VCALENDAR
        """
        #expect(ICSParser.parse(ics).first?.attendees.map(\.response) == [.accepted, .tentative, .pending, nil])

        let google = """
        {"id":"g1","summary":"S","start":{"dateTime":"2026-11-17T10:00:00Z"},"end":{"dateTime":"2026-11-17T11:00:00Z"},
         "attendees":[{"email":"me@x.com","self":true,"responseStatus":"accepted"},{"email":"b@x.com","responseStatus":"declined"},
                      {"email":"c@x.com","responseStatus":"needsAction"},{"email":"d@x.com"}]}
        """
        let g = try #require(GoogleMapper.meeting(try JSONDecoder().decode(GoogleEvent.self, from: Data(google.utf8)), calendar: cal))
        #expect(g.attendees.map(\.response) == [.accepted, .declined, .pending, nil])
        #expect(g.participation == .accepted)

        let graph = """
        {"id":"o1","subject":"S","start":{"dateTime":"2026-11-17T10:00:00.0000000"},"end":{"dateTime":"2026-11-17T11:00:00.0000000"},
         "attendees":[{"emailAddress":{"address":"a@x.com"},"status":{"response":"tentativelyAccepted"}},
                      {"emailAddress":{"address":"b@x.com"},"status":{"response":"none"}}]}
        """
        let o = try #require(GraphMapper.meeting(try JSONDecoder().decode(GraphEvent.self, from: Data(graph.utf8)), calendar: cal,
                                                 timeZone: TimeZone(identifier: "UTC")!))
        #expect(o.attendees.map(\.response) == [.tentative, nil])
    }

    @Test func oldAttendeesDecodeWithoutReplies() throws {
        let old = #"{"name":"Jane","email":"jane@x.com","isSelf":false,"isResource":false}"#
        #expect(try JSONDecoder().decode(Attendee.self, from: Data(old.utf8)).response == nil)
    }
}
