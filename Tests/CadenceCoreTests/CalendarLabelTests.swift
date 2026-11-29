import Foundation
import Testing
@testable import CadenceCore

private func cal(_ title: String, source: String = "Google · me@example.org", kind: CalendarKind = .google, id: String? = nil) -> CalendarInfo {
    CalendarInfo(id: id ?? title, title: title, sourceTitle: source, color: RGBAColor(red: 0, green: 0, blue: 0), kind: kind)
}

@Suite struct CalendarLabelTests {
    typealias S = CalendarLabelSettings

    @Test func defaultsAreTheFiveStarterLabels() {
        #expect(S().labels.map(\.name) == ["Work", "Personal", "Family", "Health", "Side project"])
    }

    @Test func emailDomainDecidesWorkOrPersonal() {
        #expect(S.suggestedLabelID(for: cal("patrick@acme.co.uk", source: "Google · patrick@acme.co.uk")) == S.work)
        #expect(S.suggestedLabelID(for: cal("me@gmail.com", source: "Google · me@gmail.com")) == S.personal)
        #expect(S.suggestedLabelID(for: cal("Calendar", source: "Microsoft · me@outlook.com", kind: .microsoft)) == S.personal)
        #expect(S.suggestedLabelID(for: cal("Calendar", source: "Microsoft · me@contoso.com", kind: .microsoft)) == S.work)
    }

    @Test func calendarNameBeatsTheAccount() {
        #expect(S.suggestedLabelID(for: cal("Family", source: "Google · me@gmail.com")) == S.family)
        #expect(S.suggestedLabelID(for: cal("Gym classes", source: "Google · me@acme.com")) == S.health)
        #expect(S.suggestedLabelID(for: cal("Freelance", source: "Google · me@gmail.com")) == S.sideProject)
        #expect(S.suggestedLabelID(for: cal("Home", source: "iCloud", kind: .iCloud)) == S.personal)
    }

    @Test func noisyCalendarsGetNothing() {
        #expect(S.suggestedLabelID(for: cal("Holidays in United Kingdom", source: "Google · me@acme.com")) == nil)
        #expect(S.suggestedLabelID(for: cal("Birthdays", source: "Other", kind: .birthdays)) == nil)
        #expect(S.suggestedLabelID(for: cal("Team rota", source: "Subscribed feeds", kind: .ics)) == nil)
    }

    @Test func fallsBackToTheKindOfSource() {
        #expect(S.suggestedLabelID(for: cal("Calendar", source: "iCloud", kind: .iCloud)) == S.personal)
        #expect(S.suggestedLabelID(for: cal("Calendar", source: "Exchange", kind: .exchange)) == S.work)
        #expect(S.suggestedLabelID(for: cal("Calendar", source: "Google · account", kind: .google)) == nil)
    }

    @Test func suggestsOnceSoRemovedLabelsStayRemoved() {
        var s = S()
        let work = cal("me@acme.com", source: "Google · me@acme.com", id: "a")
        let first = s.suggest(for: [work])
        #expect(first)
        #expect(s.label(forCalendar: "a")?.id == S.work)
        s.assign(nil, toCalendar: "a")
        let again = s.suggest(for: [work])
        #expect(!again)
        #expect(s.label(forCalendar: "a") == nil)
    }

    @Test func deletingALabelUnlabelsItsCalendars() {
        var s = S()
        s.assign(S.family, toCalendar: "a")
        s.assign(S.work, toCalendar: "b")
        s.remove(labelID: S.family)
        #expect(s.label(forCalendar: "a") == nil)
        #expect(s.label(forCalendar: "b")?.id == S.work)
        s.assign(S.family, toCalendar: "c")
        #expect(s.label(forCalendar: "c") == nil)
    }

    @Test func decodesOlderSavesWithMissingKeys() throws {
        let s = try JSONDecoder().decode(S.self, from: Data(#"{"assignments":{"a":"work"}}"#.utf8))
        #expect(s.labels.count == 5)
        #expect(s.label(forCalendar: "a")?.name == "Work")
        #expect(s.seenCalendarIDs.isEmpty)
    }
}
