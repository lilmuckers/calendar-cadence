import AppKit
import CadenceCore
import SwiftUI

/// `Cadence.app/Contents/MacOS/Cadence --screenshots <dir>` renders the real views with demo data
/// to PNGs for the README (docs/screenshots). Nothing here runs in normal use.
@MainActor
enum ScreenshotRenderer {
    static func run(state: AppState, to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        VisualEffect.screenshotFill = Color(white: 0.13, opacity: 0.86)
        MenuBarView.screenshotMode = true
        state.persistPrefs = false
        state.demoMode = true
        state.prefs.takeoverLeadSeconds = 30
        // These follow the user's own settings otherwise: "grow as the meeting gets closer" or a
        // smaller saved style draws the wrong layout in each panel shot, and their working hours
        // and breaks change the clashes and the day card.
        let defaults = Preferences()
        state.prefs.workSchedule = defaults.workSchedule
        state.prefs.panelStyle = defaults.panelStyle
        state.prefs.panelGrow = defaults.panelGrow
        state.prefs.panelWithinMinutes = defaults.panelWithinMinutes
        state.prefs.panelShowDuringMeetings = defaults.panelShowDuringMeetings

        let demo = Demo()
        func at(_ h: Int, _ m: Int, _ s: Int = 0) -> Date { demo.day.addingTimeInterval(Double(h * 3600 + m * 60 + s)) }

        // Menu bar dropdown + countdown panel: mid-morning, Design Review is 7 minutes away.
        state.loadDemo(demo.meetings, calendars: demo.calendars, now: at(10, 52, 41))
        render(MenuBarView(), state: state, name: "menu", to: dir, size: CGSize(width: 380, height: 640), wallpaper: true, pad: 28)
        render(CountdownPanelView(), state: state, name: "panel", to: dir, size: CGSize(width: 300, height: 92), wallpaper: true, pad: 28)
        for style in [PanelStyle.compact, .mini] {
            state.prefs.panelStyle = style
            render(CountdownPanelView(), state: state, name: "panel-\(style.rawValue)", to: dir, size: style.size, wallpaper: true, pad: 20)
        }
        state.prefs.panelStyle = .standard
        render(FakeMenuBar(state: state), state: state, name: "menubar", to: dir, size: CGSize(width: 560, height: 30), wallpaper: false, pad: 0)

        // The menu's day card through the working day.
        for (name, time) in [("day-morning", at(8, 20)), ("day-focus", at(15, 10)), ("day-focus-done", at(16, 1)), ("day-wrap", at(17, 50))] {
            state.loadDemo(demo.meetings, calendars: demo.calendars, now: time)
            render(DayMomentRow().padding(.bottom, 10), state: state, name: name, to: dir,
                   size: CGSize(width: 380, height: 84), wallpaper: true, pad: 28)
            render(DayMomentRow().padding(.bottom, 10).background(Color(white: 0.96)), state: state, name: "\(name)-light", to: dir,
                   size: CGSize(width: 380, height: 84), wallpaper: true, pad: 28, scheme: .light)
        }

        // 23 seconds before Design Review.
        state.loadDemo(demo.meetings, calendars: demo.calendars, now: at(10, 59, 37))
        let design = demo.meetings.first { $0.title == "Design Review" }!
        render(TakeoverView(meeting: design, isPrimary: true, actions: .init(snooze: {}, dismiss: {})),
               state: state, name: "takeover", to: dir, size: CGSize(width: 1440, height: 900), wallpaper: true, pad: 0)
        render(BannerView(meeting: design, dismiss: {}), state: state, name: "banner", to: dir,
               size: CGSize(width: 460, height: 64), wallpaper: true, pad: 28)

        // The same alert with a pre-read and a prep checklist attached.
        state.enrichments.persists = false
        state.enrichments.mutate { book in
            book.upsert(Enrichment(id: "demo-preread", meetingID: design.id, title: "Pre-read",
                                   content: .preRead(PreRead(summary: "The **onboarding v3** proposal cuts the sign-up flow from six steps to three.",
                                                             focus: ["Where drop-off moved", "Who owns the pricing step", "Launch date"],
                                                             links: [EnrichmentLink(id: "f", title: "Onboarding v3 (Figma)", url: URL(string: "https://figma.com/file/x")!)],
                                                             minutes: 10)),
                                   source: "Claude", meetingEnd: design.end,
                                   sources: [EnrichmentSource(id: "1", name: "Onboarding v3 brief")]))
            book.upsert(Enrichment(id: "demo-prep", meetingID: design.id, title: "Prep",
                                   content: .checklist(["Read the brief", "Pull drop-off numbers", "Draft questions", "Book follow-up"]
                                       .enumerated().map { ChecklistItem(id: "p\($0.offset)", text: $0.element) }),
                                   source: "Claude", order: 1, meetingEnd: design.end, prep: true))
            book.apply(.toggle(enrichmentID: "demo-prep", itemID: "p0"), meetingID: design.id)
            book.apply(.toggle(enrichmentID: "demo-prep", itemID: "p1"), meetingID: design.id)
        }
        render(TakeoverView(meeting: design, isPrimary: true, actions: .init(snooze: {}, dismiss: {})),
               state: state, name: "takeover-prep", to: dir, size: CGSize(width: 1440, height: 900), wallpaper: true, pad: 0)
        render(BannerView(meeting: design, dismiss: {}), state: state, name: "banner-prep", to: dir,
               size: CGSize(width: 460, height: 64), wallpaper: true, pad: 28)
        render(MenuBarView(), state: state, name: "menu-prep", to: dir, size: CGSize(width: 380, height: 640), wallpaper: true, pad: 28)
        if let roadmap = demo.meetings.first(where: { $0.title == "Roadmap Planning" }) {
            state.enrichments.mutate { book in
                book.upsert(Enrichment(id: "demo-roadmap-read", meetingID: roadmap.id, title: "Pre-read",
                                       content: .preRead(PreRead(summary: "Last quarter's roadmap and what slipped.", minutes: 15)),
                                       source: "Claude", meetingEnd: roadmap.end))
            }
            let items = state.todaysPrep
            render(DailyPrepView(close: {}, open: { _ in }), state: state, name: "daily-prep", to: dir,
                   size: CGSize(width: AlertStack.width, height: DailyPrepController.height(items.count)), wallpaper: true, pad: 28)
            state.enrichments.mutate { $0.clear(meeting: roadmap, series: false) }
        }
        state.enrichments.mutate { $0.clear(meeting: design, series: false) }

        // The afternoon clash.
        state.loadDemo(demo.meetings, calendars: demo.calendars, now: at(10, 52, 41))
        if let clash = state.clashes.first {
            render(ClashPromptView(clash: clash, choose: { _ in }), state: state, name: "clash", to: dir,
                   size: CGSize(width: 340, height: CGFloat(118 + clash.meetings.count * 54)), wallpaper: true, pad: 28)
            if let kept = clash.meetings.first(where: { !$0.isBreak }) {
                let others = ClashResolution.others(in: clash, keeping: kept.id)
                render(ClashResolutionPane(clash: clash, kept: kept, back: {}, done: {})
                        .padding(14)
                        .background(VisualEffect(material: .hudWindow))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)),
                       state: state, name: "clash-resolve", to: dir,
                       size: CGSize(width: 340, height: ClashResolutionPane.height(others: others.count)), wallpaper: true, pad: 28)
            }
        }

        // Invite review card.
        let model = InviteReviewModel()
        model.items = demo.invites
        model.reason = .daily
        state.prefs.colorPromptCalendarIDs = [demo.work.id]
        render(InviteReviewView(model: model, close: {}, changed: {}), state: state, name: "invites", to: dir,
               size: CGSize(width: 360, height: 76 + 134 + 88 + 88), wallpaper: true, pad: 28)
        state.prefs.colorPromptCalendarIDs = []

        // The three moods of the menu bar icon, big.
        render(Moods(), state: state, name: "moods", to: dir, size: CGSize(width: 360, height: 110), wallpaper: false, pad: 0)
        render(Moods(phone: .connected), state: state, name: "moods-phone", to: dir, size: CGSize(width: 420, height: 110), wallpaper: false, pad: 0)
        render(Moods(phone: .displaying), state: state, name: "moods-phone-desk", to: dir, size: CGSize(width: 420, height: 110), wallpaper: false, pad: 0)
        // First launch and after an update.
        for step in SetupView.Step.allCases {
            render(SetupView(step: step, finish: {}), state: state, name: "setup-\(step.rawValue + 1)", to: dir,
                   size: CGSize(width: SetupView.width, height: SetupView.height), wallpaper: false, pad: 0)
        }
        let page = AboutView.repo.appending(path: "releases")
        let notes = [
            GitHubRelease(tag: "v0.3.0", body: "### ✨ New features\n* Cadence can keep itself up to date by @lilmuckers in https://github.com/lilmuckers/calendar-cadence/pull/63\n* A welcome screen on first launch by @lilmuckers in https://github.com/lilmuckers/calendar-cadence/pull/63\n### 🐛 Fixes and improvements\n* Release notes show in the app by @lilmuckers in https://github.com/lilmuckers/calendar-cadence/pull/63",
                          page: page, publishedAt: demo.day),
            GitHubRelease(tag: "v0.2.3", body: "### 🐛 Fixes and improvements\n* Request calendar.calendarlist.readonly instead of calendar.readonly by @lilmuckers in https://github.com/lilmuckers/calendar-cadence/pull/61",
                          page: page, publishedAt: demo.day),
        ]
        render(ChangelogView(purpose: .updated(SemVer(0, 3, 0)), releases: notes, done: {}), state: state, name: "whats-new", to: dir,
               size: CGSize(width: 520, height: 680), wallpaper: false, pad: 0)
        render(ChangelogView(purpose: .available(notes[0], state.updater), releases: notes, done: {}), state: state,
               name: "update-available", to: dir, size: CGSize(width: 520, height: 720), wallpaper: false, pad: 0)
        renderNotes(state: state, demo: demo, to: dir)
        print("Screenshots written to \(dir.path)")
    }

    // MARK: Meeting notes

    /// The notes drawer (editing, @-mentions, with attachments, reviewing afterwards), the row icon and
    /// the Calendars setting. These hold an NSTextView, which ImageRenderer can't draw, so they're
    /// snapshotted from a real hosting view.
    private static func renderNotes(state: AppState, demo: Demo, to dir: URL) {
        state.notes.persists = false
        state.enrichments.persists = false
        func at(_ h: Int, _ m: Int) -> Date { demo.day.addingTimeInterval(Double(h * 3600 + m * 60)) }
        let people = [Attendee(name: "Priya Shah", email: "priya@example.com", response: .accepted),
                      Attendee(name: "Sam Okafor", email: "sam@example.com", response: .tentative),
                      Attendee(name: "Jordan Lee", email: "jordan@example.com", response: .accepted),
                      Attendee(name: "Prakash Rao", email: "prakash@example.com", response: .pending),
                      Attendee(name: "Room 4B", isResource: true)]
        let meetings = demo.meetings.map { m -> Meeting in
            var m = m
            if m.title == "Design Review" { m.attendees = people }
            return m
        }
        let design = meetings.first { $0.title == "Design Review" }!
        let text = """
        # Design review
        ## Decisions
        - Ship the **new onboarding** in the 2.4 release
        - Keep the _old_ settings screen for one more cycle
        ## Actions
        1. [Priya Shah](mailto:priya@example.com) to update the [onboarding spec](https://docs.google.com/document/d/x) and the Figma file
        2. [Sam Okafor](mailto:sam@example.com) to check analytics for drop-off
        > "Fewer steps, not prettier steps" — Jordan

        """
        state.notes.mutate { book in
            book.setEnabled(design, true)
            book.save(design, markdown: text, now: at(11, 31))
        }

        // During the meeting: the editor fills the drawer.
        state.loadDemo(meetings, calendars: demo.calendars, now: at(11, 32))
        let model = DrawerModel()
        model.meetingID = design.id
        model.expanded = true
        let drawerSize = CGSize(width: 560, height: 560)
        snapshot(EnrichmentDrawerView(model: model, toggle: {}, close: {}), state: state, name: "notes-drawer", to: dir, size: drawerSize)

        // Typing "@pr" with attendee briefs attached: pictures, roles and the highlighted person's brief.
        state.enrichments.mutate { book in
            book.upsert(Enrichment(id: "demo-people", meetingID: design.id, title: "People",
                                   content: .people([
                                       PersonBrief(id: "p", name: "Priya Shah", email: "priya@example.com", role: "VP Product",
                                                   notes: "Signed off the **onboarding** goals last quarter.\n- Cares about activation rate"),
                                       PersonBrief(id: "k", name: "Prakash Rao", email: "prakash@example.com", role: "Data analyst",
                                                   notes: "Built the drop-off dashboard."),
                                   ]), source: "Claude"))
        }
        snapshot(EnrichmentDrawerView(model: model, toggle: {}, close: {}), state: state, name: "notes-mention", to: dir,
                 size: CGSize(width: 560, height: 640)) { host in
            guard let tv = Self.find(NotesTextView.self, in: host) else { return }
            tv.string = text + "Follow up with @pr"
            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            tv.model?.refreshMentions()
        }
        state.enrichments.mutate { $0.clear(meeting: design, series: false) }

        // With an assistant's attachments: they scroll above a fixed notes area.
        state.enrichments.mutate { book in
            book.upsert(Enrichment(id: "demo-agenda", meetingID: design.id, title: "Agenda",
                                   content: .agenda([AgendaItem(id: "a", title: "Recap last week", minutes: 5),
                                                     AgendaItem(id: "b", title: "Onboarding flow", minutes: 20, owner: "Priya"),
                                                     AgendaItem(id: "c", title: "Settings screen", minutes: 15, owner: "Sam")]),
                                   source: "Claude"))
            book.upsert(Enrichment(id: "demo-links", meetingID: design.id, title: "Links",
                                   content: .links([EnrichmentLink(id: "f", title: "Onboarding v3 (Figma)", url: URL(string: "https://figma.com/file/x")!),
                                                    EnrichmentLink(id: "d", title: "Drop-off dashboard", url: URL(string: "https://example.com/d")!)]),
                                   source: "Claude"))
        }
        snapshot(EnrichmentDrawerView(model: model, toggle: {}, close: {}), state: state, name: "notes-with-attachments", to: dir,
                 size: CGSize(width: 560, height: 640))
        state.enrichments.mutate { $0.clear(meeting: design, series: false) }

        // The collapsed tab at the bottom of the screen.
        model.expanded = false
        snapshot(EnrichmentDrawerView(model: model, toggle: {}, close: {}).padding(20), state: state, name: "notes-handle", to: dir,
                 size: CGSize(width: 210, height: 74))

        // After the meeting: rendered, with Copy, Export… and Edit.
        state.loadDemo(meetings, calendars: demo.calendars, now: at(12, 5))
        // The @-mention shot's editor saves what it typed as it goes; put the demo notes back.
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        state.notes.mutate { $0.save(design, markdown: text, now: at(11, 44)) }
        model.mode = .review
        model.expanded = true
        snapshot(EnrichmentDrawerView(model: model, toggle: {}, close: {}), state: state, name: "notes-review", to: dir, size: drawerSize)

        // The menu: the note icon on the row.
        render(MenuBarView(), state: state, name: "notes-menu", to: dir, size: CGSize(width: 380, height: 640), wallpaper: true, pad: 28)

        // Settings → Calendars: the note button per calendar, on for Work.
        state.prefs.notesCalendarIDs = [demo.work.id]
        snapshot(CalendarsTab().background(Color(white: 0.12)), state: state, name: "notes-settings", to: dir,
                 size: CGSize(width: 680, height: 1250), wallpaper: false)
    }

    private static func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let v = view as? T { return v }
        for sub in view.subviews { if let v = find(type, in: sub) { return v } }
        return nil
    }

    /// Draws a view through a real (off-screen) window, so AppKit views inside it render too.
    private static func snapshot<V: View>(_ view: V, state: AppState, name: String, to dir: URL, size: CGSize, wallpaper: Bool = true,
                                          prepare: ((NSView) -> Void)? = nil) {
        let content = view
            .frame(width: size.width, height: size.height)
            .background { if wallpaper { Wallpaper() } }
            .environment(state)
            .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: content)
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        func settle() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            host.layoutSubtreeIfNeeded()
        }
        settle()
        if let prepare { prepare(host); settle() }
        defer { window.orderOut(nil) }
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { print("Failed to render \(name)"); return }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { print("Failed to render \(name)"); return }
        try? png.write(to: dir.appendingPathComponent("\(name).png"))
    }

    private static func render<V: View>(_ view: V, state: AppState, name: String, to dir: URL, size: CGSize, wallpaper: Bool, pad: CGFloat,
                                         scheme: ColorScheme = .dark) {
        let content = view
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: pad > 0 ? 14 : 0, style: .continuous))
            .shadow(color: .black.opacity(pad > 0 ? 0.45 : 0), radius: 24, y: 12)
            .padding(pad)
            .background { if wallpaper { Wallpaper() } }
            .environment(state)
            .environment(\.colorScheme, scheme)
            .transaction { $0.disablesAnimations = true; $0.animation = nil }
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("Failed to render \(name)")
            return
        }
        try? png.write(to: dir.appendingPathComponent("\(name).png"))
    }
}

/// A moody desktop for the glass to sit on.
private struct Wallpaper: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.07, blue: 0.22), Color(red: 0.05, green: 0.10, blue: 0.20)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.54).opacity(0.45)).frame(width: 520).blur(radius: 140).offset(x: -260, y: -160)
            Circle().fill(Color(red: 1.0, green: 0.82, blue: 0.25).opacity(0.30)).frame(width: 420).blur(radius: 140).offset(x: 300, y: 200)
            Circle().fill(Color(red: 0.35, green: 0.45, blue: 1.0).opacity(0.40)).frame(width: 460).blur(radius: 140).offset(x: 240, y: -220)
        }
    }
}

private struct FakeMenuBar: View {
    let state: AppState
    var body: some View {
        HStack(spacing: 18) {
            Spacer()
            MenuBarLabel(state: state).foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.18)))
            Image(systemName: "wifi")
            Image(systemName: "battery.75percent")
            Text(state.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .frame(maxHeight: .infinity)
        .background(Color(red: 0.12, green: 0.10, blue: 0.20))
    }
}

private struct Moods: View {
    var phone: MenuBarIcon.Phone = .none

    var body: some View {
        HStack(spacing: 40) {
            ForEach([("Calm", MenuBarIcon.Mood.calm), ("15 min", .nervous), ("5 min", .panicking)], id: \.0) { label, mood in
                VStack(spacing: 8) {
                    Image(nsImage: MenuBarIcon.image(mood, phone: phone)).renderingMode(.template).resizable()
                        .aspectRatio(contentMode: .fit).frame(height: 54).foregroundStyle(.white)
                    Text(label).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.12, green: 0.10, blue: 0.20))
    }
}

/// A believable Tuesday.
private struct Demo {
    let day = Calendar.current.startOfDay(for: Date())

    let work = CalendarInfo(id: "work", title: "Work", sourceTitle: "Google", color: RGBAColor(red: 0.36, green: 0.52, blue: 1.0))
    let sales = CalendarInfo(id: "sales", title: "Sales", sourceTitle: "Exchange", color: RGBAColor(red: 1.0, green: 0.58, blue: 0.22))
    let personal = CalendarInfo(id: "me", title: "Personal", sourceTitle: "iCloud", color: RGBAColor(red: 0.30, green: 0.80, blue: 0.48))
    let team = CalendarInfo(id: "team", title: "Team", sourceTitle: "Subscribed feeds", color: RGBAColor(red: 0.75, green: 0.45, blue: 1.0))

    var calendars: [CalendarInfo] { [work, sales, personal, team] }

    var invites: [Meeting] {
        func inv(_ title: String, days: Int, _ h: Int, _ cal: CalendarInfo, from: String, recurs: Bool = false) -> Meeting {
            let start = day.addingTimeInterval(Double(days * 86_400 + h * 3600))
            return Meeting(id: "invite-\(title)", title: title, start: start, end: start.addingTimeInterval(1800), calendar: cal,
                           organizer: from, attendeeCount: 6, participation: .pending, recurs: recurs)
        }
        return [
            inv("Q1 Kick-off", days: 0, 15, work, from: "Priya Shah"),
            inv("Pricing Workshop", days: 1, 10, sales, from: "Jordan Lee"),
            inv("Weekly Design Crit", days: 1, 14, team, from: "Sam Okafor", recurs: true),
        ]
    }

    var meetings: [Meeting] {
        func m(_ title: String, _ h: Int, _ min: Int, _ len: Int, _ cal: CalendarInfo, link: String? = nil,
               location: String? = nil, people: Int = 0) -> Meeting {
            let start = day.addingTimeInterval(Double(h * 3600 + min * 60))
            return Meeting(id: "demo-\(title)", title: title, start: start, end: start.addingTimeInterval(Double(len * 60)),
                           calendar: cal, location: location, attendeeCount: people, participation: .accepted,
                           joinLink: link.flatMap { MeetingLinkDetector.firstMeetingLink(in: $0) })
        }
        return [
            m("Daily Standup", 9, 30, 15, team, link: "https://us02web.zoom.us/j/81234567890", people: 8),
            m("Sprint Planning", 10, 15, 45, work, link: "https://teams.microsoft.com/l/meetup-join/abc", people: 6),
            m("Design Review", 11, 0, 45, work, link: "https://meet.google.com/abc-defg-hij", people: 5),
            m("Lunch with Priya", 12, 30, 60, personal, location: "Dishoom, 22 Kingly St, London"),
            m("Roadmap Planning", 14, 0, 60, work, link: "https://teams.microsoft.com/l/meetup-join/def", people: 9),
            m("Customer Call — Acme", 14, 30, 30, sales, link: "https://acme.zoom.us/j/99887766", people: 4),
            m("1:1 with Sam", 16, 0, 30, work, link: "https://meet.google.com/xyz-abcd-efg", people: 2),
            m("Climbing", 18, 30, 90, personal, location: "The Castle Climbing Centre, London"),
        ]
    }
}
