import CadenceCore
import Foundation

/// "Try with sample meetings": a made-up day, generated on the phone, so the countdown, desk mode
/// and the full-screen alert can be seen before connecting anything. A 30-minute meeting every hour of
/// a working day (the same meetings as the App Review feed in docs/demo), lunch at 12 with no link, and a short
/// "Welcome to Cadence" two minutes after it's turned on, so the alert shows up quickly.
/// Join opens a real, empty Jitsi room. Some meetings come with example attachments (see `book`),
/// which can be ticked on the phone.
final class SampleCalendar: CalendarProvider {
    static let calendarID = "sample"

    /// When the sample was turned on: the welcome meeting is placed after it.
    let since: Date
    var onChange: (() -> Void)?

    init(since: Date) { self.since = since }

    var name: String { "Sample meetings" }
    var isAuthorized: Bool { true }
    func requestAccess() async -> Bool { true }

    static let info = CalendarInfo(id: calendarID, title: "Sample", sourceTitle: "Sample meetings",
                                   color: RGBAColor(red: 0.42, green: 0.48, blue: 1.0), kind: .other)

    func calendars() -> [CalendarInfo] { [Self.info] }

    private static let rota: [(title: String, room: String, people: Int)] = [
        ("Team stand-up", "Standup", 6),
        ("Design review", "Design", 4),
        ("1:1 with Alex", "OneOnOne", 2),
        ("Roadmap planning", "Roadmap", 8),
        ("Customer call: Northwind", "Northwind", 5),
        ("Sprint retro", "Retro", 7),
        ("Interview: iOS engineer", "Interview", 3),
        ("Weekly sync", "Sync", 9),
    ]

    func meetings(from start: Date, to end: Date) -> [Meeting] {
        let cal = Calendar.current
        let welcomeStart = since.addingTimeInterval(120)
        let welcome = Meeting(
            id: "sample-welcome-\(Int(since.timeIntervalSince1970))", title: "Welcome to Cadence",
            start: welcomeStart, end: welcomeStart.addingTimeInterval(15 * 60), calendar: Self.info,
            notes: "A sample meeting, two minutes after turning sample meetings on, to show the full-screen alert.",
            attendeeCount: 2, joinLink: Self.link("Welcome"), series: welcomeSeries)
        var out: [Meeting] = []
        if welcome.end > start && welcome.start < end { out.append(welcome) }
        var day = cal.startOfDay(for: start)
        while day < end {
            // A working day around when it was turned on (two hours before, nine after), so whenever
            // it's tried there's a meeting within the hour; later days run from 6:00 to 17:00.
            let anchor = cal.isDate(day, inSameDayAs: since) ? cal.component(.hour, from: since) : 8
            for hour in max(0, anchor - 2)...min(23, anchor + 9) {
                guard let s = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) else { continue }
                let e = s.addingTimeInterval(30 * 60)
                guard e > start, s < end else { continue }
                // Leave room for the welcome meeting rather than double-booking it.
                if s < welcome.end && welcome.start < e { continue }
                out.append(Self.meeting(hour: hour, start: s, end: e))
            }
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return out.sorted { $0.start < $1.start }
    }

    private static func meeting(hour: Int, start: Date, end: Date) -> Meeting {
        let id = "sample-\(Int(start.timeIntervalSince1970))"
        if hour == 12 {
            return Meeting(id: id, title: "Lunch with Sam", start: start, end: end, calendar: info,
                           location: "Ferry Building, San Francisco", attendeeCount: 2, recurs: true, series: "sample-Lunch")
        }
        // Lunch doesn't take a turn, so the customer call (whose turn would be 12) comes at 13.
        let r = rota[(hour < 12 ? hour : hour - 1) % rota.count]
        return Meeting(id: id, title: r.title, start: start, end: end, calendar: info,
                       attendeeCount: r.people, attendees: r.room == "Northwind" ? northwindGuests : [], joinLink: link("\(r.room)-\(String(format: "%02d", hour))"),
                       recurs: true, series: "sample-\(r.room)")
    }

    /// Who's on the customer call, so its people briefs match the invite (by email).
    private static let northwindGuests: [Attendee] = [
        Attendee(name: "You", isSelf: true, response: .accepted),
        Attendee(name: "Dana Whitfield", email: "dana@northwind.example", response: .accepted),
        Attendee(name: "Omar Haddad", email: "omar@northwind.example", response: .tentative),
        Attendee(name: "Priya Shah", email: "priya@example.com", response: .accepted),
        Attendee(name: "Sam Lee", email: "sam@example.com", response: .pending),
    ]

    /// The welcome meeting's own series, so its ticks don't carry over to the next time it's turned on.
    private var welcomeSeries: String { "sample-welcome-\(Int(since.timeIntervalSince1970))" }

    // MARK: - Example attachments

    /// What an assistant might have attached through the Mac, by series, so every occurrence of (say)
    /// the design review has the same agenda. Ticks are kept per occurrence, as for real attachments.
    var book: EnrichmentBook {
        var order = 0
        func e(_ series: String, _ id: String, _ title: String, _ content: EnrichmentContent, prep: Bool = false) -> Enrichment {
            order += 1
            return Enrichment(id: "sample-\(id)", meetingID: series, seriesID: series, title: title, content: content,
                              source: "Sample", order: order, created: since, updated: since, prep: prep)
        }
        func url(_ s: String) -> URL { URL(string: s)! }
        let items: [Enrichment] = [
            e(welcomeSeries, "welcome-try", "Try Cadence", .checklist([
                ChecklistItem(id: "alert", text: "Watch the full-screen alert when this meeting starts"),
                ChecklistItem(id: "desk", text: "Open desk mode from the tile on the home screen"),
                ChecklistItem(id: "join", text: "Tap Join to open the meeting room"),
                ChecklistItem(id: "tick", text: "Tick this list off, right here"),
            ])),
            e(welcomeSeries, "welcome-about", "About these", .markdown(
                "Assistants such as Claude can attach things to your meetings through Cadence on your Mac: "
                + "agendas, links, checklists, people, numbers, even a bingo card. They show up here, on the "
                + "desk display and in the widgets. These ones are made up.")),

            e("sample-Design", "design-agenda", "Agenda", .agenda([
                AgendaItem(id: "1", title: "New welcome screens", minutes: 10, owner: "Priya"),
                AgendaItem(id: "2", title: "Desk mode in landscape", minutes: 10, owner: "Alex"),
                AgendaItem(id: "3", title: "Open questions and next steps", minutes: 10),
            ])),
            e("sample-Design", "design-links", "Links", .links([
                EnrichmentLink(id: "designs", title: "Onboarding designs", url: url("https://example.com/designs"), note: "Version 3"),
                EnrichmentLink(id: "research", title: "Research summary", url: url("https://example.com/research"), note: "8 interviews"),
            ])),
            e("sample-Design", "design-prep", "Before the review", .checklist([
                ChecklistItem(id: "read", text: "Read the research summary"),
                ChecklistItem(id: "try", text: "Try the prototype on your phone"),
                ChecklistItem(id: "question", text: "Bring one question"),
            ]), prep: true),

            e("sample-Northwind", "northwind-people", "Who's on the call", .people([
                PersonBrief(id: "dana", name: "Dana Whitfield", email: "dana@northwind.example", role: "Head of Operations, Northwind",
                            notes: "Signed last year. Wants the rollout finished before spring."),
                PersonBrief(id: "omar", name: "Omar Haddad", email: "omar@northwind.example", role: "IT lead, Northwind",
                            notes: "Asked about single sign-on last time."),
            ])),
            e("sample-Northwind", "northwind-stats", "Account", .stats([
                StatTile(id: "seats", label: "Seats", value: "240", delta: "+40", trend: .up),
                StatTile(id: "active", label: "Weekly active", value: "87%", delta: "+5 pts", trend: .up),
                StatTile(id: "tickets", label: "Open tickets", value: "3", delta: "−2", trend: .down, upIsGood: false),
            ])),

            e("sample-Retro", "retro-log", "Decisions & actions", .log([
                LogEntry(id: "d1", type: .decision, text: "Ship the welcome screens in the next release", by: .assistant),
                LogEntry(id: "a1", type: .action, text: "Write up the release notes", owner: "Sam", due: "Friday", by: .assistant),
            ])),
            e("sample-Retro", "retro-bingo", "Retro bingo", .bingo(BingoCard(size: 3, freeCentre: true, squares: [
                BingoSquare(id: "1", text: "\"Works on my machine\""), BingoSquare(id: "2", text: "Scope creep"),
                BingoSquare(id: "3", text: "\"Let's take that offline\""), BingoSquare(id: "4", text: "Someone's on mute"),
                BingoSquare(id: "5", text: "Last sprint's action item"), BingoSquare(id: "6", text: "\"Quick question\""),
                BingoSquare(id: "7", text: "Runs over"), BingoSquare(id: "8", text: "Cake mentioned"),
            ]))),

            e("sample-Sync", "sync-notes", "Notes", .markdown(
                "**This week**\n- Welcome screens in TestFlight\n- Northwind rollout on track\n\n**Blockers**\n- None")),
        ]
        return EnrichmentBook(items: items)
    }

    private static func link(_ room: String) -> MeetingLink {
        MeetingLink(service: .jitsi, url: URL(string: "https://meet.jit.si/CadenceDemo-\(room)")!)
    }
}
