import Foundation
import Testing
@testable import CadenceCore

private let cal = Calendar(identifier: .gregorian)
private let day = cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 8))!

private func m(_ title: String, at hour: Double, on calendarID: String) -> Meeting {
    Meeting(id: "\(calendarID):\(title)", title: title, start: day.addingTimeInterval(hour * 3600),
            end: day.addingTimeInterval(hour * 3600 + 1800),
            calendar: CalendarInfo(id: calendarID, title: calendarID, sourceTitle: "s", color: .gray))
}

@Suite("Offline agenda")
struct OfflineAgendaTests {
    private let macDate = day
    private let older = day.addingTimeInterval(-3600)
    private let newer = day.addingTimeInterval(3600)

    @Test func cancelledMeetingDoesNotComeBackFromStaleOwnCopy() {
        let mac = [m("Standup", at: 1, on: "mac-work")]
        let own = [m("Standup", at: 1, on: "phone-work"), m("Cancelled", at: 3, on: "phone-work")]
        let merged = OfflineAgenda.merge(mac: mac, macDate: macDate, own: own, ownDate: older, calendar: cal)
        #expect(merged.map(\.title) == ["Standup"])
    }

    @Test func movedMeetingShowsOnlyAtItsNewTime() {
        let mac = [m("Standup", at: 1, on: "mac"), m("Review", at: 5, on: "mac")]
        let own = [m("Standup", at: 1, on: "phone"), m("Review", at: 3, on: "phone")]
        let merged = OfflineAgenda.merge(mac: mac, macDate: macDate, own: own, ownDate: older, calendar: cal)
        #expect(merged.map(\.title) == ["Standup", "Review"])
        #expect(merged.last?.start == day.addingTimeInterval(5 * 3600))
    }

    @Test func phoneOnlyCalendarsAreKept() {
        let mac = [m("Standup", at: 1, on: "mac")]
        let own = [m("Standup", at: 1, on: "phone-work"), m("Dentist", at: 4, on: "phone-personal")]
        let merged = OfflineAgenda.merge(mac: mac, macDate: macDate, own: own, ownDate: older, calendar: cal)
        #expect(merged.map(\.title) == ["Standup", "Dentist"])
    }

    @Test func newerOwnCopyIsTrusted() {
        let mac = [m("Standup", at: 1, on: "mac")]
        let own = [m("Standup", at: 1, on: "phone"), m("Just added", at: 3, on: "phone")]
        let merged = OfflineAgenda.merge(mac: mac, macDate: macDate, own: own, ownDate: newer, calendar: cal)
        #expect(merged.map(\.title) == ["Standup", "Just added"])
    }

    @Test func meetingsPastTheSnapshotAreKept() {
        let mac = [m("Standup", at: 1, on: "mac")]
        let own = [m("Standup", at: 1, on: "phone"), m("Later", at: 60, on: "phone")]
        let merged = OfflineAgenda.merge(mac: mac, macDate: macDate, own: own, ownDate: older, calendar: cal)
        #expect(merged.map(\.title) == ["Standup", "Later"])
    }

    @Test func staleSnapshotsAreLeftOut() {
        let fresh = OfflineAgenda.freshSnapshots([day, day.addingTimeInterval(-3 * 86_400), day.addingTimeInterval(-3600)])
        #expect(fresh == [0, 2])
        #expect(OfflineAgenda.freshSnapshots([]) == [])
    }
}
