import BackgroundTasks
import CadenceCore
import Foundation
import Observation
import UIKit
import WidgetKit

/// Root model on the iPhone. Standalone it reads its own calendars (iPhone Calendar, Google,
/// Microsoft, ICS) and runs its own alerts; connected to the Mac it mirrors the Mac's meetings and
/// shows the Mac's alerts instead, so nothing fires twice.
@MainActor
@Observable
final class PhoneState {
    static let shared = PhoneState()

    var prefs: PhonePrefs {
        didSet {
            guard prefs != oldValue else { return }
            prefs.save()
            if prefs.icsFeeds != oldValue.icsFeeds { syncFeeds(fetch: true) }
            if prefs.filters != oldValue.filters { recompute() }
            if prefs.sampleCalendarSince != oldValue.sampleCalendarSince { syncSample() }
            if prefs.useBluetooth != oldValue.useBluetooth { link.bluetoothEnabled = prefs.useBluetooth }
            if prefs.lookAhead != oldValue.lookAhead { syncLookAhead() }
            scheduleBackgroundWork()
        }
    }

    private(set) var now = PhoneState.clock()

    /// The time the app goes by. `-previewClock 10:05` (Debug only) pretends it's that time today, so
    /// screenshots can show a working day whatever the time really is.
    static func clock() -> Date { Date().addingTimeInterval(clockOffset) }

    private static let clockOffset: TimeInterval = {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-previewClock"), args.indices.contains(i + 1) else { return 0 }
        let parts = args[i + 1].split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, let target = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date())
        else { return 0 }
        return target.timeIntervalSinceNow
        #else
        return 0
        #endif
    }()
    private(set) var calendars: [CalendarInfo] = []
    /// This phone's own merged, filtered meetings.
    private(set) var ownMeetings: [Meeting] = []
    /// Each paired Mac's last snapshot, by Mac id (kept after disconnecting, shown when there's nothing else).
    private(set) var snapshots: [String: CompanionSnapshot] = PhoneState.loadSnapshots()
    /// Meeting notes from every Mac, kept 90 days (see PhoneState+Notes).
    var savedNotes: NotesBook = PhoneState.loadNotes()
    /// The Macs' agendas in priority order: the connected Macs while any is, else every paired Mac's
    /// saved copy. Finds each Mac's own copy of a meeting for Join, Snooze, prompts and enrichments.
    private(set) var agenda = MultiMacAgenda(agendas: [])
    /// `agenda` as one snapshot: meetings merged, mutes carried across, settings from the first Mac.
    private(set) var snapshot: CompanionSnapshot?
    private(set) var calendarAccess: Bool = false
    private(set) var lastRefresh: Date?

    /// The full-screen alert being shown, if any.
    var alerting: Meeting?
    /// A reminder from the Mac, shown as an in-app banner.
    var banner: CompanionReminder?
    /// Pop-ups from the Mac waiting for a decision, oldest first. Only while connected: the Mac
    /// shows whatever's left itself once the link drops.
    private(set) var invitePrompts: [CompanionInvite] = []
    private(set) var clashPrompts: [CompanionClash] = []

    let link = CompanionClient()
    let desk = DeskMode()
    let nowPlaying = NowPlaying()
    let spotify = SpotifyRemote()
    /// The system media volume, for the Mac's volume keys.
    let volume = PhoneVolume()
    /// What a Mac is playing (Music or Spotify there), while connected: the first Mac in the list
    /// that's playing, else the first that has something paused.
    private(set) var macMedia: CompanionMedia?
    private(set) var macArtwork: UIImage?
    /// The Mac `macMedia` is from, which the desk's media controls drive.
    private(set) var macMediaSource: String?
    @ObservationIgnored private var macMediaByMac: [String: CompanionMedia] = [:]
    @ObservationIgnored private var macArtworkByMac: [String: UIImage] = [:]
    /// Which Macs each pop-up came from, with the id (meeting or clash key) that Mac knows it by, so
    /// the same invite or clash from two Macs shows once and the answer reaches both.
    @ObservationIgnored private var inviteSources: [String: [(macID: String, meetingID: String)]] = [:]
    @ObservationIgnored private var clashSources: [String: [(macID: String, clash: CompanionClash)]] = [:]
    /// Declines asked for from a clash pop-up: shown clash key → shown meeting id → how it's going.
    private(set) var clashDeclines: [String: [String: ClashResolution.Outcome]] = [:]
    /// Declines waiting on a Mac's answer: "macID|their clash key" → their meeting id → shown (clash key, meeting id).
    @ObservationIgnored private var declineRoutes: [String: [String: (key: String, id: String)]] = [:]
    @ObservationIgnored private var sentMedia: CompanionMedia?
    @ObservationIgnored private var sentVolume: (level: Double, muted: Bool)?
    @ObservationIgnored private var sentMediaIdle: (app: MediaApp, canResume: Bool)?
    @ObservationIgnored let audioHandoff = MeetingAudioHandoff()
    @ObservationIgnored let notifier = PhoneNotifier()
    @ObservationIgnored let liveActivity = LiveActivityController()

    let googleAuth = GoogleAuth()
    let microsoftAuth = MicrosoftAuth()
    @ObservationIgnored private let eventKit = EventKitProvider()
    private(set) var googleProviders: [GoogleCalendarProvider] = []
    private(set) var microsoftProviders: [MicrosoftCalendarProvider] = []
    private(set) var icsProviders: [ICSProvider] = []
    /// "Try with sample meetings", while it's on.
    private(set) var sample: SampleCalendar?
    /// The sample meetings' example attachments, ticked on the phone (there's no Mac to send them to).
    var sampleBook = EnrichmentBook()
    @ObservationIgnored private var providers: [CalendarProvider] {
        [eventKit] + googleProviders + microsoftProviders + icsProviders + (sample.map { [$0] } ?? [])
    }

    @ObservationIgnored private var planner = AlertPlanner()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastGlanceUpdate = Date.distantPast
    @ObservationIgnored private var lastRemoteRefresh: Date?
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var started = false

    private init() {
        prefs = PhonePrefs.load()
        link.bluetoothEnabled = prefs.useBluetooth
        Self.migrateSnapshot(to: link.macs.first?.id)
        snapshots = Self.loadSnapshots()
        rebuildAgenda()
        LoadWindow.lookAhead = lookAhead
    }

    /// Rebuilds `agenda` and `snapshot` from the saved snapshots and which Macs are connected.
    private func rebuildAgenda() {
        let pool = link.isConnected ? link.connected : link.links
        var sources = pool.compactMap { l in snapshots[l.mac.id].map { MacAgenda(macID: l.mac.id, snapshot: $0) } }
        // Offline, a Mac that's been asleep for days doesn't bring back its old agenda (#111).
        if !link.isConnected {
            let fresh = Set(OfflineAgenda.freshSnapshots(sources.map(\.snapshot.generatedAt)))
            sources = sources.indices.filter(fresh.contains).map { sources[$0] }
        }
        let merged = MultiMacAgenda(agendas: sources)
        agenda = merged
        snapshot = sources.first.map { first in
            var s = first.snapshot
            if sources.count > 1 {
                s.meetings = merged.meetings
                s.suppressedIDs = merged.suppressedIDs
                s.agendaOnlyIDs = merged.agendaOnlyIDs
                s.generatedAt = sources.map(\.snapshot.generatedAt).min() ?? s.generatedAt
            }
            // A meeting a Mac ended early (its call stopped) is over here too: countdowns, the
            // Live Activity and "now" all go by its end.
            s.meetings = MeetingEnd.applying(merged.earlyEnds, to: s.meetings)
            return s
        }
        syncLookAhead()
    }

    /// Loads this phone's own calendars as far ahead as `lookAhead` says, refetching when it changed.
    private func syncLookAhead() {
        guard LoadWindow.lookAhead != lookAhead else { return }
        LoadWindow.lookAhead = lookAhead
        guard started else { return }
        refresh()
        Task { await refreshRemote() }
    }

    @ObservationIgnored private var wasConnected = false

    /// The Macs changed (connected, dropped, paired, unpaired or reordered).
    private func linksChanged() {
        // Lost the last Mac: this phone's own calendars take over, so bring them up to date. While
        // connected nothing refetches them.
        if wasConnected && !link.isConnected && isActive { Task { await refreshRemote() } }
        wasConnected = link.isConnected
        let paired = Set(link.macs.map(\.id))
        if snapshots.keys.contains(where: { !paired.contains($0) }) {
            snapshots = snapshots.filter { paired.contains($0.key) }
            Self.saveSnapshots(snapshots)
        }
        rebuildAgenda()
        sourcesChanged()
        // A Mac that just connected hears what's playing here and the volume.
        sentMedia = nil
        sentVolume = nil
        sentMediaIdle = nil
        updateMacMedia()
        planner.prune(keeping: meetings + ownMeetings)
        updateLiveActivity()
        updateWidgets()
    }

    private func updateMacMedia() {
        let order = link.connected.map(\.mac.id)
        let source = order.first { macMediaByMac[$0]?.isPlaying == true } ?? order.first { macMediaByMac[$0] != nil }
        macMediaSource = source
        macMedia = source.flatMap { macMediaByMac[$0] }
        macArtwork = source.flatMap { macArtworkByMac[$0] }
    }

    // MARK: - Source of truth

    /// Connected: the Mac's meetings. Otherwise the Mac's last copy merged with any calendars on this
    /// phone, so the agenda, alerts and notifications carry on without the Mac.
    var meetings: [Meeting] {
        #if DEBUG
        if let previewMeetings { return previewMeetings }
        #endif
        if link.isConnected, let snapshot { return snapshot.meetings }
        return offlineMeetings
    }

    /// The Mac's last snapshot plus this phone's own meetings, duplicates merged. Where the phone's own
    /// copy is older than the Mac's, the Mac's wins for calendars both have (`OfflineAgenda`).
    private var offlineMeetings: [Meeting] {
        guard let cached = macCopy, let snapshot else { return ownMeetings }
        return OfflineAgenda.merge(mac: cached, macDate: snapshot.generatedAt, own: ownMeetings, ownDate: ownFetchedAt)
    }

    /// How fresh `ownMeetings` is: when Google, Microsoft and ICS were last fetched (if there are any),
    /// and when they and the phone's own calendars were last read.
    private var ownFetchedAt: Date? {
        guard let lastRefresh else { return nil }
        let hasRemote = !googleProviders.isEmpty || !microsoftProviders.isEmpty || !icsProviders.isEmpty
        return hasRemote ? min(lastRefresh, lastRemoteRefresh ?? .distantPast) : lastRefresh
    }

    #if DEBUG
    /// `-previewDesk done|long|hero`: a canned agenda for checking the desk layout (hero: App Store art).
    private var previewMeetings: [Meeting]?
    #endif

    /// The cached Mac meetings, while paired (unpairing drops them).
    private var macCopy: [Meeting]? { link.mac == nil ? nil : snapshot?.meetings }

    var usingMac: Bool { link.isConnected && snapshot != nil }
    /// Showing the Mac's saved agenda while it's out of reach.
    var usingMacCopy: Bool { !link.isConnected && !(macCopy ?? []).isEmpty }
    /// When the saved agenda was last brought up to date.
    var macCopyDate: Date? { snapshot?.generatedAt }
    var hasOwnSources: Bool { calendarAccess || !googleProviders.isEmpty || !microsoftProviders.isEmpty || !icsProviders.isEmpty }
    /// Somewhere real for meetings to come from: a calendar on this phone or a paired Mac.
    var hasRealSource: Bool { hasOwnSources || !link.links.isEmpty }
    /// Showing the made-up sample meetings.
    var usingSample: Bool { sample != nil }
    /// Meetings that never alert or count down: muted by a clash choice or an agenda-only calendar on
    /// the Mac (still honoured from the saved copy), this phone's own agenda-only calendars, and
    /// anything declined or cancelled (`MeetingPolicy`, the same rule the Mac uses).
    private var suppressed: Set<String> {
        let muted = (link.mac == nil ? [] : snapshot?.suppressedIDs ?? []).union(ownAgendaOnlyIDs)
        return MeetingPolicy.quietIDs(in: meetings, muted: muted)
    }
    /// Ids in `ownMeetings` that come only from this phone's agenda-only calendars.
    private var ownAgendaOnlyIDs: Set<String> = []

    var todayMeetings: [Meeting] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start
        return meetings.filter { !$0.isAllDay && $0.end > start && $0.start < end }
    }

    var current: [Meeting] { MeetingPolicy.current(in: meetings, now: now, muted: suppressed) }
    var next: Meeting? { MeetingPolicy.next(in: meetings, now: now, muted: suppressed) }

    /// On an agenda-only calendar (here or on the Mac): shown, but never alerts.
    func isAgendaOnly(_ m: Meeting) -> Bool {
        ownAgendaOnlyIDs.contains(m.id) || (link.mac != nil && snapshot?.agendaOnlyIDs?.contains(m.id) == true)
    }

    /// What the desk display focuses on: the next meeting, or the live one when nothing's close.
    var focus: PanelFocus? {
        PanelPlanner.focus(meetings: meetings, now: now, isHidden: { [suppressed] in suppressed.contains($0.id) },
                           withinMinutes: 0, showDuringMeetings: true)
    }

    /// The rest of today after the focused meeting.
    var laterToday: [Meeting] {
        todayMeetings.filter { $0.end > now && $0.participation != .declined && $0.id != focus?.meeting.id && !($0.isInProgress(at: now) && focus?.live == false) }
    }

    // MARK: - Working day

    /// Working hours and breaks: the Mac's while paired (it owns them), else this phone's own.
    var schedule: WorkSchedule {
        #if DEBUG
        if let previewSchedule { return previewSchedule }
        #endif
        return scheduleFromMac ?? prefs.workSchedule
    }

    /// The paired Mac's schedule, when it sent one.
    var scheduleFromMac: WorkSchedule? { link.mac == nil ? nil : snapshot?.workSchedule }

    /// How far ahead meetings load: the Mac's setting while paired (it sends that much), else this phone's own.
    var lookAhead: LookAhead { lookAheadFromMac ?? prefs.lookAhead }

    /// The paired Mac's look-ahead, when it sent one (newer Macs do).
    var lookAheadFromMac: LookAhead? { link.mac == nil ? nil : snapshot?.lookAhead }

    /// The paired Mac's alert and notification settings, when it sent them (newer Macs do).
    var alertsFromMac: CompanionAlertSettings? { link.mac == nil ? nil : snapshot?.alertSettings }

    /// The alert and notification settings in effect. Paired with a Mac that sends them, the Mac's
    /// (the same full-screen alert, heads-up and wrap-up timing on both, also while it's out of reach),
    /// else this phone's own. Sound and whether to notify at all stay this phone's choice.
    var alertPrefs: PhonePrefs {
        var p = prefs
        guard let mac = alertsFromMac, let snapshot else { return p }
        p.takeoverEnabled = snapshot.takeoverEnabled
        p.takeoverLeadSeconds = snapshot.takeoverLeadSeconds
        if let minutes = snapshot.takeoverAutoDismissMinutes { p.takeoverAutoDismissMinutes = minutes }
        p.takeoverOnlyWithLink = mac.takeoverOnlyWithLink
        p.headsUpEnabled = mac.headsUpEnabled
        p.headsUpMinutes = mac.headsUpMinutes
        p.wrapUpEnabled = mac.wrapUpEnabled
        p.wrapUpMinutes = mac.wrapUpMinutes
        p.wrapUpOnlyBackToBack = mac.wrapUpOnlyBackToBack
        return p
    }

    #if DEBUG
    /// `-previewDesk morning|focus|break|wrap`: a schedule placed around now.
    private var previewSchedule: WorkSchedule?
    #endif

    /// Today's meetings that count: not muted by a clash choice or agenda-only.
    private var countedMeetings: [Meeting] {
        let hidden = suppressed
        return meetings.filter { !hidden.contains($0.id) && !isAgendaOnly($0) }
    }

    /// Where we are in the working day (nil when working hours are off).
    var moment: DayMoment? {
        DayPlanner.moment(meetings: countedMeetings, schedule: schedule, now: now, skipping: suppressed)
    }

    /// Minutes of focus time had so far today.
    var focusSoFar: Int { DayPlanner.focusSoFar(meetings: countedMeetings, schedule: schedule, now: now) }

    /// Today's and tomorrow's working-day stretches, flattened for the widgets and Live Activity.
    private func daySegments(from day: Date) -> [WidgetSegment] {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        let counted = countedMeetings, hidden = suppressed
        return [day, tomorrow].flatMap { DayPlanner.segments(meetings: counted, schedule: schedule, day: $0, skipping: hidden) }
            .map { WidgetSegment(kind: $0.kind.rawValue, start: $0.start, end: $0.end, title: $0.title, detail: $0.detail) }
    }

    /// Whether this phone counts as "displaying" for the Mac: on screen, in desk mode.
    var displaying: Bool { isActive && desk.isOn }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-previewPrompts") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.loadPreviewPrompts() }
        }
        if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-previewDesk") {
            let args = ProcessInfo.processInfo.arguments
            loadPreviewDesk(args.indices.contains(i + 1) ? args[i + 1] : "long")
        }
        // -previewMedia spotify: pretend the Mac is playing, to see the desk's media card.
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-previewMedia") {
            let app = args.indices.contains(i + 1) ? MediaApp(rawValue: args[i + 1]) ?? .appleMusic : .appleMusic
            // "-previewMedia launcher": nothing playing, so the corner shows the open-app button.
            if args.indices.contains(i + 1), let preferred = MediaApp(rawValue: args[i + 1]), args.contains("-launcher") {
                prefs.mediaApp = preferred
            } else {
                macMedia = CompanionMedia(app: app, title: "Midnight Drive", artist: "The Night Shift", isPlaying: true, canSkip: true)
            }
            desk.set(true)
        }
        #endif
        eventKit.onChange = { [weak self] in self?.refresh() }
        link.onMessage = { [weak self] id, message in self?.handle(message, from: id) }
        link.onDisconnected = { [weak self] id in self?.macDisconnected(id) }
        link.onLinksChanged = { [weak self] in self?.linksChanged() }
        desk.onChange = { [weak self] in self?.displayChanged() }
        notifier.onJoin = { [weak self] id in self?.join(id: id) }
        notifier.isForegroundSuppressed = { [weak self] in
            // On screen we show our own overlay, and the Mac's reminders arrive over the link.
            guard let self else { return false }
            return self.isActive
        }
        notifier.setUp()
        Keychain.keepOnThisDevice()
        DispatchQueue.global(qos: .utility).async { HTTP.removeLegacyCache() }
        syncGoogle(fetch: false)
        syncMicrosoft(fetch: false)
        syncFeeds(fetch: false)
        calendarAccess = eventKit.isAuthorized
        syncSample()
        hadRealSource = hasRealSource
        // Already set up before the welcome existed: no need to show it.
        if !prefs.welcomeSeen && hasRealSource { prefs.welcomeSeen = true }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-previewWelcome") { prefs.welcomeSeen = false }
        // -previewSample: past the welcome, with the sample meetings on.
        if ProcessInfo.processInfo.arguments.contains("-previewSample") { prefs.welcomeSeen = true; setSample(true) }
        // -previewHome: past the welcome with nothing connected (the empty home screen).
        if ProcessInfo.processInfo.arguments.contains("-previewHome") { prefs.welcomeSeen = true; setSample(false) }
        #endif
        Task { await refreshRemote() }

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func requestCalendarAccess() async {
        calendarAccess = await eventKit.requestAccess()
        refresh()
    }

    var calendarAccessDenied: Bool { eventKit.isDenied }

    /// Scene became active / inactive.
    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        if active {
            spotify.resume()
            link.start()
            refresh()
            if let last = lastRemoteRefresh, Date().timeIntervalSince(last) > 300 { Task { await refreshRemote() } }
        } else {
            spotify.suspend()
            link.stop()
            scheduleBackgroundWork()
            scheduleCalendarRefresh()
            // Last chance to start a Live Activity until the app is opened again.
            updateLiveActivity(leaving: true)
        }
        displayChanged()
    }

    private func displayChanged() {
        link.displaying = displaying
        UIApplication.shared.isIdleTimerDisabled = displaying
    }

    // MARK: - Data

    func refresh() {
        let window = LoadWindow.range()
        let from = window.lowerBound, to = window.upperBound
        calendars = providers.flatMap { $0.calendars() }
        let all = providers.flatMap { $0.meetings(from: from, to: to) }
            .sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }
        rawMeetings = all
        lastRefresh = Date()
        recompute()
    }

    @ObservationIgnored private var rawMeetings: [Meeting] = []

    private func recompute() {
        let shown = rawMeetings.filter { prefs.filters.allows($0) }
        let merged = MeetingDeduplicator.dedupe(shown)
        ownAgendaOnlyIDs = prefs.filters.agendaOnlyIDs(in: merged, sources: shown)
        ownMeetings = merged
        planner.prune(keeping: meetings + ownMeetings)
        planner.noteArrivals(merged, now: Self.clock(), leadTime: alertPrefs.takeoverLeadSeconds, settled: remoteSettled)
        updateLiveActivity()
        updateWidgets()
        sourcesChanged()
    }

    // MARK: - Sample meetings & first sources

    func setSample(_ on: Bool) { prefs.sampleCalendarSince = on ? Self.clock() : nil }

    private func syncSample() {
        if let since = prefs.sampleCalendarSince {
            if sample?.since != since {
                let s = SampleCalendar(since: since)
                sample = s
                sampleBook = s.book
            }
        } else {
            sample = nil
            sampleBook = EnrichmentBook()
        }
        refresh()
    }

    @ObservationIgnored private var hadRealSource: Bool?

    /// The first real calendar or Mac just arrived: the sample meetings make way, and (once past the
    /// welcome, which asks on its own page) it's the moment to ask about notifications.
    private func sourcesChanged() {
        // Not tracked until start() has loaded every account, so launching isn't mistaken for one arriving.
        guard let had = hadRealSource else { return }
        let has = hasRealSource
        hadRealSource = has
        guard !had, has else { return }
        if prefs.sampleCalendarSince != nil { prefs.sampleCalendarSince = nil }
        if prefs.welcomeSeen { Task { await askForNotifications() } }
    }

    /// Asks once for notifications (iOS shows its prompt only the first time), then schedules them.
    func askForNotifications() async {
        _ = await notifier.requestAuthorization()
        scheduleBackgroundWork()
    }

    /// Fetch Google, Microsoft and ICS, then rebuild. With `includingFeeds` false, only the Google and
    /// Microsoft accounts: checked every couple of minutes while open on its own, so a meeting added at
    /// the last minute still alerts; feeds wait for the 10-minute round.
    func refreshRemote(includingFeeds: Bool = true) async {
        let started = Date()
        lastAccountRefresh = started
        if includingFeeds { lastRemoteRefresh = started }
        let targets: [CalendarProvider] = includingFeeds ? providers : googleProviders + microsoftProviders
        await withTaskGroup(of: Void.self) { group in
            for provider in targets { group.addTask { await provider.refreshRemote() } }
        }
        if includingFeeds { remoteSettled = true }
        refresh()
        scheduleBackgroundWork()
    }
    @ObservationIgnored private var lastAccountRefresh: Date?
    static let accountRefreshInterval: TimeInterval = 120
    /// The first full fetch is done: meetings turning up after this are new, not just loaded at launch.
    @ObservationIgnored private var remoteSettled = false

    func isCalendarEnabled(_ id: String) -> Bool { !prefs.filters.disabledCalendarIDs.contains(id) }

    func isCalendarAgendaOnly(_ id: String) -> Bool { prefs.filters.agendaOnlyCalendarIDs.contains(id) }

    func setCalendar(_ id: String, agendaOnly: Bool) {
        if agendaOnly { prefs.filters.agendaOnlyCalendarIDs.insert(id) } else { prefs.filters.agendaOnlyCalendarIDs.remove(id) }
    }

    /// Whether this phone's own calendar keeps its declined meetings on the agenda (greyed out).
    /// Calendars from the Mac follow the Mac's setting.
    func isCalendarShowingDeclined(_ id: String) -> Bool {
        !prefs.filters.hideDeclined || prefs.filters.showDeclinedCalendarIDs.contains(id)
    }

    func setCalendar(_ id: String, showsDeclined: Bool) {
        if showsDeclined { prefs.filters.showDeclinedCalendarIDs.insert(id) } else { prefs.filters.showDeclinedCalendarIDs.remove(id) }
    }

    /// Whether `meeting` can be answered from here: through a connected Mac that has it, or this
    /// phone's own Google / Microsoft account.
    func canRespond(_ meeting: Meeting) -> Bool {
        (link.isConnected && !agenda.copies(of: meeting).isEmpty) || providers.contains { $0.canRespond(meeting) }
    }

    /// Reply to a meeting on the agenda (accept a declined one after all). A connected Mac that has it
    /// sends the reply; otherwise this phone's own account does.
    func respond(_ meeting: Meeting, _ reply: RSVP) async throws {
        if link.isConnected, let copy = link.macs.lazy.compactMap({ mac in self.agenda.copies(of: meeting).first { $0.macID == mac.id } }).first {
            link.send(.rsvp(meetingID: copy.meeting.id, reply: reply), to: copy.macID)
            return
        }
        guard let provider = providers.first(where: { $0.canRespond(meeting) }) else { throw ProviderError.unsupported }
        try await provider.respond(meeting, reply, series: false)
        rawMeetings = rawMeetings.map { m in
            guard m.id == meeting.id || MeetingDeduplicator.isSameMeeting(m, meeting) else { return m }
            var m = m
            m.participation = reply.participation
            return m
        }
        recompute()
    }

    func setCalendar(_ id: String, enabled: Bool) {
        if enabled { prefs.filters.disabledCalendarIDs.remove(id) } else { prefs.filters.disabledCalendarIDs.insert(id) }
    }

    // MARK: - Mac link

    private func handle(_ message: CompanionMessage, from macID: String) {
        switch message {
        case .welcome:
            break // the Mac decides alerts while connected; the planner keeps what's fired for later
        case .snapshot(let snap):
            snapshots[macID] = snap
            Self.saveSnapshots(snapshots)
            keepNotes(snap.notes)
            rebuildAgenda()
            resumeAfterEarlyEnd(agenda.earlyEnds)
            planner.prune(keeping: meetings + ownMeetings)
            updateLiveActivity()
            updateWidgets()
        case .alert(let meeting):
            // Remembered, so it doesn't fire a second time if the link drops before the meeting starts.
            planner.markFired(meeting)
            // Several Macs alerting for the same meeting: one alert is enough.
            if let alerting, alerting.id == meeting.id || MeetingDeduplicator.isSameMeeting(alerting, meeting) { break }
            present(meeting)
        case .dismissAlert(let id):
            guard let alerting else { break }
            let theirs = snapshots[macID]?.meetings.first { $0.id == id }
            if alerting.id == id || theirs.map({ MeetingDeduplicator.isSameMeeting($0, alerting) }) == true { self.alerting = nil }
        case .invitePrompt(let invites):
            var fresh = false
            for invite in invites {
                if let shown = invitePrompts.first(where: { $0.meeting.id == invite.meeting.id
                    || MeetingDeduplicator.isSameMeeting($0.meeting, invite.meeting) }) {
                    var sources = inviteSources[shown.meeting.id] ?? []
                    if !sources.contains(where: { $0.macID == macID }) { sources.append((macID, invite.meeting.id)) }
                    inviteSources[shown.meeting.id] = sources
                } else {
                    invitePrompts.append(invite)
                    inviteSources[invite.meeting.id] = [(macID, invite.meeting.id)]
                    fresh = true
                }
            }
            if fresh { haptic(.success) }
        case .inviteHandled(let id):
            // Answered on that Mac (or another of its phones): close it, whichever Mac it came from.
            let handled = invitePrompts.filter { prompt in
                (inviteSources[prompt.meeting.id] ?? []).contains { $0.macID == macID && $0.meetingID == id }
            }
            for prompt in handled { inviteSources[prompt.meeting.id] = nil }
            invitePrompts.removeAll { p in handled.contains { $0.meeting.id == p.meeting.id } }
        case .clashPrompt(let clash):
            if let shown = clashPrompts.first(where: { Self.sameClash($0, clash) }) {
                var sources = clashSources[shown.key] ?? []
                if !sources.contains(where: { $0.macID == macID }) { sources.append((macID, clash)) }
                clashSources[shown.key] = sources
                break
            }
            clashPrompts.append(clash)
            clashSources[clash.key] = [(macID, clash)]
            haptic(.warning)
        case .clashDeclined(let key, let results):
            let route = "\(macID)|\(key)"
            for result in results {
                guard let shown = declineRoutes[route]?.removeValue(forKey: result.meetingID) else { continue }
                clashDeclines[shown.key, default: [:]][shown.id] = result.error.map { .failed($0) } ?? .sent
            }
            if declineRoutes[route]?.isEmpty == true { declineRoutes[route] = nil }
        case .clashHandled(let key):
            let handled = clashPrompts.filter { prompt in
                (clashSources[prompt.key] ?? []).contains { $0.macID == macID && $0.clash.key == key }
            }
            for prompt in handled { clashSources[prompt.key] = nil }
            clashPrompts.removeAll { p in handled.contains { $0.key == p.key } }
        case .media(let media):
            if let art = media?.artwork { macArtworkByMac[macID] = UIImage(data: art) }
            else if media?.trackID != macMediaByMac[macID]?.trackID { macArtworkByMac[macID] = nil }
            macMediaByMac[macID] = media
            updateMacMedia()
        case .mediaCommand(let command):
            applyMediaCommand(command)
        case .reminder(let reminder):
            // The same heads-up from two Macs: show it once.
            if let banner, banner.title == reminder.title, banner.body == reminder.body { break }
            banner = reminder
            haptic(.warning)
            let key = reminder.key
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
                if self?.banner?.key == key { self?.banner = nil }
            }
        default:
            break
        }
    }

    /// A Mac's link dropped: it takes back its pop-ups and stops being a media source.
    private func macDisconnected(_ macID: String) {
        macMediaByMac[macID] = nil
        macArtworkByMac[macID] = nil
        for (key, sources) in inviteSources { inviteSources[key] = sources.filter { $0.macID != macID } }
        for (key, sources) in clashSources { clashSources[key] = sources.filter { $0.macID != macID } }
        invitePrompts.removeAll { inviteSources[$0.meeting.id]?.isEmpty ?? true }
        clashPrompts.removeAll { clashSources[$0.key]?.isEmpty ?? true }
        // Declines that Mac never answered: say so, so they can be retried through another.
        for (route, waiting) in declineRoutes where route.hasPrefix(macID + "|") {
            for shown in waiting.values { clashDeclines[shown.key, default: [:]][shown.id] = .failed("Lost the Mac before it answered") }
            declineRoutes[route] = nil
        }
        inviteSources = inviteSources.filter { !$0.value.isEmpty }
        clashSources = clashSources.filter { !$0.value.isEmpty }
        updateMacMedia()
    }

    /// Two Macs' prompts for the same double-booking: the same meetings, in any order.
    private static func sameClash(_ a: CompanionClash, _ b: CompanionClash) -> Bool {
        a.key == b.key || (a.meetings.count == b.meetings.count
            && a.meetings.allSatisfy { m in b.meetings.contains { MeetingDeduplicator.isSameMeeting($0, m) } })
    }

    private static let snapshotsKey = "Cadence.companion.snapshots"
    /// Before several Macs: the one Mac's snapshot.
    private static let legacySnapshotKey = "Cadence.companion.snapshot"

    /// Optimistic change to one Mac's mirrored enrichments (its next snapshot replaces it).
    func updateSnapshotEnrichments(macID: String, _ body: (inout EnrichmentBook) -> Void) {
        guard var snap = snapshots[macID] else { return }
        var book = snap.enrichments ?? EnrichmentBook()
        body(&book)
        snap.enrichments = book
        snapshots[macID] = snap
        rebuildAgenda()
    }

    private static func migrateSnapshot(to macID: String?) {
        let defaults = UserDefaults.standard
        guard let data = defaults.data(forKey: legacySnapshotKey) else { return }
        defaults.removeObject(forKey: legacySnapshotKey)
        guard let macID, defaults.data(forKey: snapshotsKey) == nil,
              let snap = try? JSONDecoder().decode(CompanionSnapshot.self, from: data) else { return }
        saveSnapshots([macID: snap])
    }

    private static func loadSnapshots() -> [String: CompanionSnapshot] {
        guard let data = UserDefaults.standard.data(forKey: snapshotsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: CompanionSnapshot].self, from: data)) ?? [:]
    }

    private static func saveSnapshots(_ snaps: [String: CompanionSnapshot]) {
        if let data = try? JSONEncoder().encode(snaps) { UserDefaults.standard.set(data, forKey: snapshotsKey) }
    }

    // MARK: - Tick & alerts

    private func tick() {
        now = Self.clock()
        if let last = lastRefresh, now.timeIntervalSince(last) > 300 { refresh() }
        if isActive, let last = lastRemoteRefresh, now.timeIntervalSince(last) > 600 {
            Task { await refreshRemote() }
        } else if isActive, !link.isConnected, let last = lastAccountRefresh,
                  now.timeIntervalSince(last) > Self.accountRefreshInterval,
                  !googleProviders.isEmpty || !microsoftProviders.isEmpty {
            Task { await refreshRemote(includingFeeds: false) }
        }
        // Connected: the Mac sends alerts. Standalone: plan our own.
        if !link.isConnected { checkAlert() }
        // Previews stay up until dismissed, so a short auto-close can't cut the meltdown preview off.
        if let alerting, !alerting.id.hasPrefix("preview"), let closeAt = autoDismissDate(for: alerting), now > closeAt {
            self.alerting = nil
        }
        // Every 30 s. Checked by elapsed time: a drifting 1 s timer can step over an exact :00 / :30.
        if now.timeIntervalSince(lastGlanceUpdate) >= 30 || now < lastGlanceUpdate {
            lastGlanceUpdate = now
            updateLiveActivity()
            updateWidgets()
        }
        if isActive && (displaying || link.isConnected) {
            nowPlaying.poll()
            // Something's playing that isn't Music: if it's Spotify, pick up its track quietly.
            if nowPlaying.otherPlaying && spotifyLikely {
                spotify.connectIfPossible()
                // Connected but no track yet (state can lag a reconnect): ask again.
                if spotify.connected && (spotify.trackURI == nil || !spotify.isPlaying) { spotify.refreshState() }
            }
        }
        syncMediaToMac()
        syncMediaIdleToMac()
        if link.isConnected {
            if displaying { volume.poll() }
            syncVolumeToMac()
        }
    }

    /// Tells the Mac which media app is chosen here and whether the desk could resume anything,
    /// so its mini-player wears the same look and hides its controls when the desk shows none.
    private func syncMediaIdleToMac() {
        guard link.isConnected else { sentMediaIdle = nil; return }
        let app = prefs.mediaApp
        // Same rule as the desk's media corner: only the Default with nothing to pick up shows nothing.
        let canResume = app != .system || canResumeDefault
        if let sent = sentMediaIdle, sent.app == app, sent.canResume == canResume { return }
        sentMediaIdle = (app, canResume)
        link.broadcast(.mediaIdle(app: app, canResume: canResume))
    }

    /// The Mac's mini-player shows the phone's volume.
    private func syncVolumeToMac() {
        guard link.isConnected else { sentVolume = nil; return }
        let current = (level: volume.level, muted: volume.muted)
        if let sent = sentVolume, abs(sent.level - current.level) < 0.001, sent.muted == current.muted { return }
        sentVolume = current
        link.broadcast(.volume(level: current.level, muted: current.muted))
    }

    /// Tells the Mac when what's playing here changes, so its media keys and Now Playing follow.
    private func syncMediaToMac() {
        guard link.isConnected else { sentMedia = nil; return }
        let current = phoneMedia(includeArtwork: false)
        guard current != sentMedia else { return }
        let newTrack = current?.trackID != sentMedia?.trackID
        sentMedia = current
        link.broadcast(.media(newTrack ? phoneMedia(includeArtwork: true) : current))
    }

    private func phoneMedia(includeArtwork: Bool) -> CompanionMedia? {
        if !nowPlaying.musicPlaying, let s = spotify.companionMedia(includeArtwork: includeArtwork) { return s }
        return nowPlaying.companionMedia(preferred: prefs.mediaApp, includeArtwork: includeArtwork)
    }

    /// Mac media keys / Control Center (via the Mac), aimed at what's playing on this phone.
    private func applyMediaCommand(_ command: MediaCommand) {
        if command.isVolume {
            // Only from the desk display: the volume view only works while it's on screen.
            guard displaying else { return }
            volume.apply(command)
            syncVolumeToMac()
            return
        }
        let np = nowPlaying
        // Same rule as the desk's own controls (`spotifyActive`), so a key does what the buttons do.
        if spotifyActive || (spotify.connected && !np.musicPlaying && !np.hasTrack) {
            switch command {
            case .play: spotify.play()
            case .pause: spotify.pause()
            case .togglePlayPause: spotify.togglePlay()
            case .next: spotify.next()
            case .previous: spotify.previous()
            case .volumeUp, .volumeDown, .toggleMute: break
            }
            return
        }
        // Nothing known to resume: Music can still pick up its last queue if it's the chosen app.
        let canResume = np.hasTrack || (prefs.mediaApp == .appleMusic && np.authorized)
        // Same rule as the desk's Music card (`MediaCorner.phoneModel`): Music is the one playing.
        let musicHasTrack = np.musicPlaying || (np.hasTrack && !np.otherPlaying)
        switch command {
        // From the Mac's keys a resume never opens the app: that would cover the desk display.
        case .play: if canResume { np.resumeMusic() } else if np.othersInterrupted { resumeOthers(openIfStill: false) }
        case .pause: pauseMedia()
        case .togglePlayPause:
            if np.isPlaying { pauseMedia() }
            else if canResume { np.resumeMusic() }
            else if np.othersInterrupted { resumeOthers(openIfStill: false) }
        // Skips only work on the Music app's own track. With another app playing (YouTube Music, a
        // podcast…) there's no way to skip it, and skipping Music's queue underneath would be wrong.
        case .next: if musicHasTrack { np.next() }
        case .previous: if musicHasTrack { np.previous() }
        case .volumeUp, .volumeDown, .toggleMute: break
        }
    }

    /// Desk controls aimed at the Mac's player.
    func controlMac(_ command: MediaCommand) {
        guard let source = macMediaSource else { return }
        link.send(.mediaCommand(command), to: source)
        if var m = macMedia, command == .togglePlayPause || command == .play || command == .pause {
            m.isPlaying = command == .togglePlayPause ? !m.isPlaying : command == .play
            macMedia = m
            macMediaByMac[source] = m
        }
    }

    /// When an ignored alert closes itself: the auto-dismiss minutes after the start (the Mac's while
    /// connected), but never past the meeting's end. Nil = stays until acted on.
    private func autoDismissDate(for meeting: Meeting) -> Date? {
        let minutes = link.isConnected ? snapshot?.takeoverAutoDismissMinutes ?? alertPrefs.takeoverAutoDismissMinutes
                                       : alertPrefs.takeoverAutoDismissMinutes
        guard minutes > 0 else { return nil }
        return min(meeting.start.addingTimeInterval(TimeInterval(minutes) * 60), max(meeting.end, meeting.start))
    }

    private func checkAlert() {
        let settings = alertPrefs
        guard settings.takeoverEnabled else { return }
        let muted = suppressed
        let candidates = offlineMeetings.filter {
            !MeetingPolicy.isQuiet($0, muted: muted) && (!settings.takeoverOnlyWithLink || $0.joinLink != nil)
        }
        guard let due = planner.due(in: candidates, now: now, leadTime: settings.takeoverLeadSeconds) else { return }
        planner.markFired(due)
        if isActive { present(due) }
    }

    private func present(_ meeting: Meeting) {
        alerting = meeting
        haptic(.warning)
        // Music through this phone: fade it, say what's on, and free the headphones for the Mac.
        // The voice stands in for the chime then. Audio can only be taken while Cadence is on screen.
        if isActive && prefs.pauseMediaForAlerts && audioHandoff.otherAudioPlaying {
            audioHandoff.run(for: meeting, now: now, nowPlaying: nowPlaying, spotify: spotify, announce: prefs.announceAlerts) { [weak self] music, spotify, others in
                self?.pausedForMeeting = (meeting.id, music, spotify, others, Date())
            }
        } else if prefs.alertSound {
            AlertSound.play()
        }
    }

    /// What a meeting alert stopped on this phone, so it can carry on if the meeting ends early.
    @ObservationIgnored private var pausedForMeeting: (meetingID: String, music: Bool, spotify: Bool, others: Bool, at: Date)?

    /// A Mac said a meeting ended early (its call stopped). If this phone's alert paused the music
    /// for it, and nothing's playing since, carry on. Each device decides for its own music.
    private func resumeAfterEarlyEnd(_ ended: [String: Date]) {
        guard let paused = pausedForMeeting, ended[paused.meetingID] != nil else { return }
        pausedForMeeting = nil
        guard Date().timeIntervalSince(paused.at) < 4 * 3600, !audioHandoff.otherAudioPlaying,
              !nowPlaying.musicPlaying, !spotify.isPlaying else { return }
        if paused.music { nowPlaying.resumeMusic() }
        else if paused.spotify, spotify.connected { spotify.play() }
        else if paused.others, nowPlaying.othersInterrupted { resumeOthers(openIfStill: false) }
    }

    /// Settings → Media → Test: the hand-off on a demo meeting, even with nothing playing.
    func testAudioHandoff() {
        let m = Meeting(
            id: "preview-audio", title: "Design Review",
            start: Date().addingTimeInterval(60), end: Date().addingTimeInterval(1860),
            calendar: CalendarInfo(id: "preview", title: "Work", sourceTitle: "Preview", color: RGBAColor(red: 0.35, green: 0.45, blue: 1)))
        audioHandoff.run(for: m, now: Date(), nowPlaying: nowPlaying, spotify: spotify, announce: true, force: true)
    }

    /// Desk media button: open the preferred player.
    func openMediaApp() {
        // Tapping through to Music is when to ask to see what it's playing (not on opening the desk):
        // ask first, then open Music once it's answered.
        if prefs.mediaApp == .appleMusic && nowPlaying.canPrompt {
            nowPlaying.start(prompt: true) { [weak self] in self?.openMediaApp() }
            return
        }
        guard let url = prefs.mediaApp.url else { return }
        UIApplication.shared.open(url)
    }

    /// Default media app: the idle button only shows when there's something it can pick back up.
    var canResumeDefault: Bool {
        nowPlaying.othersInterrupted || nowPlaying.hasTrack || spotify.connected
    }

    /// The desk's idle media button. For Spotify it also hooks Cadence up: one tap opens Spotify,
    /// approves (first time), starts your last track and comes back with the controls showing.
    func launchMedia() {
        if nowPlaying.othersInterrupted { resumeOthers(openIfStill: true); return }
        if prefs.mediaApp == .system {
            // No app to open: carry on with whatever was playing last.
            if nowPlaying.hasTrack { nowPlaying.resumeMusic() } else if spotify.connected { spotify.play() }
        } else if prefs.mediaApp == .spotify && spotify.isAvailable {
            // Reuses the saved session; only approves in Spotify when there isn't one or it fails.
            spotify.reconnect(thenPlay: true)
        } else {
            openMediaApp()
        }
    }

    /// Pause from the desk controls: Music or Spotify directly, anything else by taking the audio.
    func pauseMedia() {
        if nowPlaying.musicPlaying { nowPlaying.pauseMusic() }
        else if spotify.connected && spotify.isPlaying { spotify.pause() }
        else if nowPlaying.otherPlaying {
            audioHandoff.interruptOthers()
            nowPlaying.noteInterruptedOthers()
        }
    }

    /// Asks the app Cadence stopped (YouTube Music, a podcast…) to carry on. Not every player
    /// does; `openIfStill` opens the preferred app if nothing's playing a moment later.
    func resumeOthers(openIfStill: Bool) {
        nowPlaying.clearInterruptedOthers()
        audioHandoff.resumeOthers()
        guard openIfStill else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, !self.audioHandoff.otherAudioPlaying else { return }
            self.openMediaApp()
        }
    }

    /// Spotify connected and the one playing (or just paused): it gets the controls.
    var spotifyActive: Bool {
        guard spotify.connected, !nowPlaying.musicPlaying else { return false }
        return spotify.showsControls(now: now) || (nowPlaying.otherPlaying && spotifyLikely)
    }

    /// Other audio is probably Spotify: it's the chosen app, or (on the default) it's been hooked up.
    private var spotifyLikely: Bool {
        prefs.mediaApp == .spotify || (prefs.mediaApp == .system && spotify.isAvailable && !spotify.needsAuthorization)
    }

    private func haptic(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }

    // MARK: - Actions

    /// The connected Mac Join opens `meeting` on (see `MacJoinRouting`), or nil for this phone.
    func joinMac(for meeting: Meeting) -> MacLink? {
        let connected = link.connected
        guard !connected.isEmpty else { return nil }
        let target = MacJoinRouting.target(
            sources: agenda.copies(of: meeting).map(\.macID), connected: connected.map(\.mac.id),
            canTakeLinks: Set(connected.filter { $0.supports(.joinMeeting) }.map(\.mac.id)),
            link: meeting.joinLink, preferPriorityMac: prefs.joinOnPriorityMac)
        return target.flatMap { link.link($0) }
    }

    /// "Join on Work laptop", or nil when Join opens on this phone.
    func joinMacName(for meeting: Meeting) -> String? { joinMac(for: meeting)?.mac.displayName }

    /// Join: on a connected Mac (the first in the list that has the meeting, or the first Mac for a
    /// web link when the user prefers that), otherwise on this phone. Other Macs that have it close
    /// their alert.
    func join(_ meeting: Meeting) {
        markJoined(meeting)
        let copies = link.isConnected ? agenda.copies(of: meeting) : []
        if let target = joinMac(for: meeting) {
            let targetID = target.mac.id
            if let own = copies.first(where: { $0.macID == targetID }) {
                target.send(.join(meetingID: own.meeting.id))
            } else {
                target.send(.joinMeeting(meeting))
            }
            for copy in copies where copy.macID != targetID { link.send(.dismiss(meetingID: copy.meeting.id), to: copy.macID) }
        } else {
            if let url = meeting.joinLink.flatMap(MeetingLinkDetector.trusted)?.url { UIApplication.shared.open(url) }
            for copy in copies { link.send(.dismiss(meetingID: copy.meeting.id), to: copy.macID) }
        }
        if alerting?.id == meeting.id { alerting = nil }
        updateLiveActivity()
    }

    // MARK: - Joined meetings

    /// Meetings joined from this phone, by id, with when they end (so old ones can be dropped).
    @ObservationIgnored private var joinedHere: [String: Date] = PhoneState.loadJoined()
    private static let joinedKey = "Cadence.phone.joinedMeetings.v1"

    private static func loadJoined() -> [String: Date] {
        guard let data = UserDefaults.standard.data(forKey: joinedKey),
              let all = try? JSONDecoder().decode([String: Date].self, from: data) else { return [:] }
        return all.filter { $0.value > Date() }
    }

    private func markJoined(_ meeting: Meeting) {
        let now = Date()
        guard ActivityPlanner.countsAsJoin(meeting, at: now) else { return }
        joinedHere = joinedHere.filter { $0.value > now }
        for id in Set([meeting.id] + agenda.copies(of: meeting).map(\.meeting.id)) { joinedHere[id] = meeting.end }
        if let data = try? JSONEncoder().encode(joinedHere) { UserDefaults.standard.set(data, forKey: Self.joinedKey) }
    }

    /// Joined here, or on any Mac that has it (from the Mac's last snapshot).
    func hasJoined(_ meeting: Meeting) -> Bool {
        if joinedHere[meeting.id] != nil { return true }
        return agenda.copies(of: meeting).contains { copy in
            joinedHere[copy.meeting.id] != nil || snapshots[copy.macID]?.joinedIDs?.contains(copy.meeting.id) == true
        }
    }

    /// Join by id (from a notification or the Live Activity). Waits briefly for the Mac link to come
    /// back after the app wakes up, then falls back to joining on the phone.
    func join(id: String) {
        Task {
            for _ in 0..<20 where !link.isConnected && !link.links.isEmpty && link.status != .unpaired {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard let meeting = meeting(id: id) else { return }
            join(meeting)
        }
    }

    /// The Live Activity itself was tapped: join while the meeting is on, else just show it.
    func tapActivity(id: String) {
        Task {
            for _ in 0..<20 where !link.isConnected && !link.links.isEmpty && link.status != .unpaired {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard let meeting = meeting(id: id) else { return }
            if ActivityPlanner.tapJoins(meeting, at: Date()) { join(meeting) } else { openedMeetingID = id }
        }
    }

    func meeting(id: String) -> Meeting? {
        meetings.first { $0.id == id } ?? ownMeetings.first { $0.id == id } ?? agenda.meeting(id: id)
            ?? link.macs.lazy.compactMap { [snapshots] in snapshots[$0.id]?.meetings.first { $0.id == id } }.first
    }

    func snooze(_ meeting: Meeting, seconds: TimeInterval = 60) {
        if link.isConnected {
            for copy in agenda.copies(of: meeting) { link.send(.snooze(meetingID: copy.meeting.id, seconds: seconds), to: copy.macID) }
        } else {
            planner.snooze(meeting, until: Date().addingTimeInterval(seconds))
        }
        alerting = nil
    }

    /// Answer an invite pop-up. nil reply = open it in Calendar on the Mac.
    /// The answer goes to one Mac (the first in the list that sent it, so it's sent once); any
    /// other Mac that sent the same invite just closes its pop-up.
    func answer(_ invite: CompanionInvite, _ reply: RSVP?) {
        let sources = orderedInviteSources(invite)
        if let first = sources.first { link.send(.rsvp(meetingID: first.meetingID, reply: reply), to: first.macID) }
        for other in sources.dropFirst() { link.send(.inviteLater(meetingID: other.meetingID), to: other.macID) }
        closeInvite(invite)
    }

    /// Close an invite pop-up without answering.
    func later(_ invite: CompanionInvite) {
        for source in orderedInviteSources(invite) { link.send(.inviteLater(meetingID: source.meetingID), to: source.macID) }
        closeInvite(invite)
    }

    private func orderedInviteSources(_ invite: CompanionInvite) -> [(macID: String, meetingID: String)] {
        let sources = inviteSources[invite.meeting.id] ?? []
        return link.macs.compactMap { mac in sources.first { $0.macID == mac.id } }
    }

    private func closeInvite(_ invite: CompanionInvite) {
        inviteSources[invite.meeting.id] = nil
        invitePrompts.removeAll { $0.meeting.id == invite.meeting.id }
    }

    /// Settle a clash pop-up: a meeting id, "all", or nil for "decide later". Each Mac that raised it
    /// hears the choice in its own meeting ids.
    func resolve(_ clash: CompanionClash, choice: String?) {
        let chosen = choice.flatMap { id in clash.meetings.first { $0.id == id } }
        for source in clashSources[clash.key] ?? [] {
            var theirs = choice
            if let chosen {
                theirs = source.clash.meetings.first { $0.id == chosen.id || MeetingDeduplicator.isSameMeeting($0, chosen) }?.id ?? choice
            }
            link.send(.resolveClash(key: source.clash.key, choice: theirs), to: source.macID)
        }
        clashSources[clash.key] = nil
        clashDeclines[clash.key] = nil
        clashPrompts.removeAll { $0.key == clash.key }
    }

    /// The Mac (and its own id for `meeting`) that can decline it, preferring Macs in pairing order.
    private func declineSource(_ clash: CompanionClash, _ meeting: Meeting) -> (macID: String, key: String, id: String)? {
        let sources = clashSources[clash.key] ?? []
        for mac in link.macs {
            guard let source = sources.first(where: { $0.macID == mac.id }),
                  let theirs = source.clash.meetings.first(where: { $0.id == meeting.id || MeetingDeduplicator.isSameMeeting($0, meeting) }),
                  source.clash.declinable?.contains(theirs.id) == true else { continue }
            return (mac.id, source.clash.key, theirs.id)
        }
        return nil
    }

    /// Whether a connected Mac can decline `meeting` (from this clash) with a note.
    func canDecline(_ clash: CompanionClash, _ meeting: Meeting) -> Bool {
        #if DEBUG
        if previewDeclines { return clash.declinable?.contains(meeting.id) == true }
        #endif
        return declineSource(clash, meeting) != nil
    }

    #if DEBUG
    /// `-previewClash`: declines from the sample clash "go through" without a Mac.
    @ObservationIgnored private var previewDeclines = false
    #endif

    /// Ask the Macs to decline these meetings of a clash with `note`. Each Mac answers with how each went,
    /// shown in `clashDeclines`; the clash stays up until `resolve`.
    func decline(_ clash: CompanionClash, meetingIDs: [String], note: String) {
        guard let note = ClashResolution.cleanNote(note) else { return }
        #if DEBUG
        if previewDeclines {
            for id in meetingIDs { clashDeclines[clash.key, default: [:]][id] = .sending }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                for id in meetingIDs { self?.clashDeclines[clash.key, default: [:]][id] = .sent }
            }
            return
        }
        #endif
        var batches: [String: (macID: String, key: String, ids: [String])] = [:]
        for id in meetingIDs {
            guard let meeting = clash.meetings.first(where: { $0.id == id }) else { continue }
            guard let source = declineSource(clash, meeting) else {
                clashDeclines[clash.key, default: [:]][id] = .failed("No Mac connected can decline this")
                continue
            }
            let route = "\(source.macID)|\(source.key)"
            batches[route, default: (source.macID, source.key, [])].ids.append(source.id)
            declineRoutes[route, default: [:]][source.id] = (clash.key, id)
            clashDeclines[clash.key, default: [:]][id] = .sending
        }
        for batch in batches.values {
            link.send(.declineClash(key: batch.key, meetingIDs: batch.ids, note: note), to: batch.macID)
        }
    }

    #if DEBUG
    /// `-previewPrompts`: sample pop-ups (clash, invite, reminder) in desk mode, for checking the layout.
    func loadPreviewPrompts() {
        func m(_ id: String, _ title: String, _ inMin: Double, _ len: Double, _ c: RGBAColor) -> Meeting {
            let cal = CalendarInfo(id: "preview-\(id)", title: "Work", sourceTitle: "Preview", color: c)
            return Meeting(id: id, title: title, start: Self.clock().addingTimeInterval(inMin * 60),
                           end: Self.clock().addingTimeInterval((inMin + len) * 60), calendar: cal,
                           organizer: "Alex Organiser", attendeeCount: 4, participation: .pending)
        }
        let purple = RGBAColor(red: 0.5, green: 0.47, blue: 0.87)
        let invite = m("p-invite", "Budget review", 85, 30, purple)
        invitePrompts = [CompanionInvite(meeting: invite, canRespond: true)]
        if ProcessInfo.processInfo.arguments.contains("-previewClash") {
            clashPrompts = [CompanionClash(key: "p", meetings: [
                m("p-a", "1:1 with Sam", 40, 30, RGBAColor(red: 0.22, green: 0.54, blue: 0.87)),
                m("p-b", "Vendor call", 55, 30, RGBAColor(red: 0.85, green: 0.35, blue: 0.19)),
            ], declinable: ["p-a", "p-b"])]
            previewDeclines = true
        }
        desk.set(true)
    }
    #endif

    #if DEBUG
    /// `-previewDesk done`: today's meetings are all over. `-previewDesk long`: a meeting with a very
    /// long title coming up, with a join link, and a couple more after it.
    func loadPreviewDesk(_ kind: String) {
        func m(_ id: String, _ title: String, _ inMin: Double, _ len: Double, link: Bool = false,
               service: MeetingService = .zoom) -> Meeting {
            let cal = CalendarInfo(id: "preview-desk", title: "Work", sourceTitle: "Preview", color: RGBAColor(red: 0.35, green: 0.45, blue: 1))
            return Meeting(id: "desk-\(id)", title: title, start: Self.clock().addingTimeInterval(inMin * 60),
                           end: Self.clock().addingTimeInterval((inMin + len) * 60), calendar: cal,
                           joinLink: link ? MeetingLink(service: service, url: URL(string: "https://example.com/cadence-preview")!) : nil)
        }
        func schedule(start: Double, end: Double, breakFrom: Double? = nil, breakTo: Double? = nil) -> WorkSchedule {
            // Minutes from now, as today's minutes after midnight (kept within the day).
            let c = Calendar.current.dateComponents([.hour, .minute], from: Self.clock())
            let nowMin = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
            func clamp(_ v: Double) -> Int { Int(min(24 * 60 - 1, max(0, nowMin + v))) }
            let days = (1...7).map { _ in WorkDay(enabled: true, start: clamp(start), end: clamp(end)) }
            let breaks = breakFrom.map { [WorkBreak(id: "preview-lunch", name: "Lunch", start: clamp($0), end: clamp(breakTo ?? $0 + 60))] } ?? []
            return WorkSchedule(days: days, breaks: breaks)
        }
        switch kind {
        case "done":
            previewMeetings = [m("a", "Standup", -120, 15), m("b", "Design Review", -60, 30)]
        case "hero":
            // App Store art: a short title, no other company's name (FaceTime is Apple's own).
            previewMeetings = [m("a", "Design Review", 4.5, 30, link: true, service: .faceTime),
                               m("b", "1:1 with Sam", 60, 30), m("c", "Team Lunch", 150, 60)]
        case "morning":
            previewSchedule = schedule(start: 40, end: 520)
            previewMeetings = [m("a", "Standup", 55, 15, link: true), m("b", "Design Review", 180, 30)]
        case "focus":
            previewSchedule = schedule(start: -120, end: 300, breakFrom: 200)
            previewMeetings = [m("a", "Standup", -100, 15), m("b", "Design Review", 95, 30, link: true)]
        case "break":
            previewSchedule = schedule(start: -200, end: 240, breakFrom: -15, breakTo: 35)
            previewMeetings = [m("a", "Standup", -180, 15), m("b", "Design Review", 70, 30, link: true)]
        case "wrap":
            previewSchedule = schedule(start: -540, end: -20, breakFrom: -300)
            previewMeetings = [m("a", "Standup", -510, 15), m("b", "Design Review", -400, 45), m("c", "1:1 with Sam", -120, 30)]
        default:
            previewMeetings = [
                m("long", "Quarterly cross-functional planning and roadmap alignment session with the platform, design and partnerships teams", 12, 45, link: true),
                m("c", "1:1 with Sam", 75, 30), m("d", "Vendor call", 130, 30),
            ]
        }
        desk.set(true)
    }
    #endif

    func dismissAlert() {
        if let alerting, link.isConnected {
            for copy in agenda.copies(of: alerting) { link.send(.dismiss(meetingID: copy.meeting.id), to: copy.macID) }
        }
        alerting = nil
    }

    /// Settings → Alerts → Preview.
    func previewAlert() {
        alerting = next ?? Meeting(
            id: "preview", title: "Design Review",
            start: Self.clock().addingTimeInterval(alertPrefs.takeoverLeadSeconds),
            end: Self.clock().addingTimeInterval(alertPrefs.takeoverLeadSeconds + 1800),
            calendar: CalendarInfo(id: "preview", title: "Work", sourceTitle: "Preview", color: RGBAColor(red: 0.35, green: 0.45, blue: 1)),
            attendeeCount: 6,
            joinLink: MeetingLink(service: .zoom, url: URL(string: "https://zoom.us/j/123456789")!))
    }

    /// Settings → Alerts → Preview meltdown: a demo meeting that's nearly three minutes late.
    func previewLateAlert(lateBy: TimeInterval = 172) {
        let start = Self.clock().addingTimeInterval(-lateBy)
        alerting = Meeting(
            id: "preview-late", title: "Design Review",
            start: start, end: start.addingTimeInterval(1800),
            calendar: CalendarInfo(id: "preview", title: "Work", sourceTitle: "Preview", color: RGBAColor(red: 0.35, green: 0.45, blue: 1)),
            attendeeCount: 6,
            joinLink: MeetingLink(service: .zoom, url: URL(string: "https://example.com/cadence-preview")!))
    }

    // MARK: - Background

    /// Notifications and the Live Activity keep working while the app is suspended.
    private func scheduleBackgroundWork() {
        // Not for the sample meetings: one an hour would be a lot of notifications.
        let muted = suppressed
        notifier.reschedule(meetings: offlineMeetings.filter { !MeetingPolicy.isQuiet($0, muted: muted) && $0.calendar.id != SampleCalendar.calendarID },
                            prefs: alertPrefs, schedule: schedule, skipping: muted)
        updateLiveActivity()
        updateWidgets()
    }

    /// Hands today's and tomorrow's meetings to the Home and Lock Screen widgets (through the App
    /// Group) and asks them to redraw, only when something they show changed. Uses `meetings`, so
    /// the widgets follow the Mac while connected and carry on from the saved copy when not.
    private func updateWidgets() {
        let cal = Calendar.current
        let from = cal.startOfDay(for: Date())
        let to = cal.date(byAdding: .day, value: 2, to: from) ?? from.addingTimeInterval(172_800)
        let hidden = suppressed
        let upcoming = meetings
            .filter { !$0.isAllDay && $0.end > from && $0.start < to && !hidden.contains($0.id) && !isAgendaOnly($0) }
            .map { m -> WidgetMeeting in
                let c = m.displayColor
                return WidgetMeeting(id: m.id, title: m.title, start: m.start, end: m.end,
                                     red: c.red, green: c.green, blue: c.blue, hasLink: m.joinLink != nil,
                                     attachments: widgetAttachments(m))
            }
        let tomorrowFromHour = prefs.widgetShowsTomorrow ? prefs.widgetTomorrowHour : nil
        let segments = schedule.enabled ? daySegments(from: from) : nil
        // A week of working hours, for widgets set to show only on working days or during work.
        let workHours = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: from).flatMap { schedule.hours(on: $0, calendar: cal) } }
        var payload = WidgetSchedule(meetings: upcoming, generatedAt: .distantPast, tomorrowFromHour: tomorrowFromHour,
                                     segments: segments, workHours: workHours)
        guard payload != lastWidgetPayload else { return }
        lastWidgetPayload = payload
        payload.generatedAt = Date()
        payload.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// What the widgets list under a meeting: its enrichments, then "Your notes" when there are some.
    private func widgetAttachments(_ m: Meeting) -> [WidgetAttachment] {
        var out = enrichments(for: m).map {
            WidgetAttachment(title: $0.title, symbol: EnrichmentKind(rawValue: $0.kind)?.symbol ?? "paperclip")
        }
        if hasNotes(m) { out.append(WidgetAttachment(title: "Your notes", symbol: "note.text")) }
        return out
    }

    /// What the widgets were last given (with `generatedAt` left out), to skip reloads that change nothing.
    @ObservationIgnored private var lastWidgetPayload: WidgetSchedule?

    /// Live Activity (Lock Screen, StandBy, Dynamic Island): a countdown once the next meeting is within
    /// `liveActivityLeadMinutes`, then to its end while it's on. iOS only lets an app start one while it's open, so when leaving
    /// (`leaving`) one for a later meeting today starts early, showing the start time, and turns into
    /// the countdown by itself at the lead time.
    private func updateLiveActivity(leaving: Bool = false) {
        guard prefs.liveActivityEnabled else { liveActivity.end(keepMissed: false); return }
        let now = Date()
        let lead = Double(prefs.liveActivityLeadMinutes) * 60
        // Focus time or a break with no meeting close: count that down instead.
        // Only in its last few minutes (`liveActivityMomentMinutes`), unless set to show all along.
        let momentLead = prefs.liveActivityMomentMinutes
        let segment = schedule.enabled && momentLead != 0
            ? daySegments(from: Calendar.current.startOfDay(for: now)).first {
                $0.contains(now) && $0.countsDown && (momentLead < 0 || $0.end.timeIntervalSince(now) <= Double(momentLead) * 60)
            } : nil
        // A missed meeting drops out once it's lingered long enough; a joined one counts down to its
        // end (or drops out, with "In progress" off). The next meeting wins once it's within the lead.
        let hidden = suppressed
        let plan = ActivityPlanner.focus(meetings: meetings, now: now, isHidden: { hidden.contains($0.id) },
                                         hasJoined: hasJoined, linger: prefs.liveActivityMissedLinger,
                                         nextWithin: lead, showInProgress: prefs.liveActivityInProgress,
                                         keepJoined: prefs.liveActivityInProgress)
        let meetingDue = plan.map { $0.live || $0.meeting.start.timeIntervalSince(now) <= lead } ?? false
        if let segment, !meetingDue {
            liveActivity.show(segment: segment, next: plan?.meeting ?? next,
                              ringFrom: momentLead < 0 ? nil : segment.end.addingTimeInterval(-Double(momentLead) * 60))
            return
        }
        guard let f = plan else { liveActivity.end(); return }
        let countdownFrom = f.meeting.start.addingTimeInterval(-lead)
        let early = leaving && Calendar.current.isDate(f.meeting.start, inSameDayAs: now)
            && f.meeting.start.timeIntervalSince(now) < Self.earlyStartLimit
        let started = f.meeting.start <= now
        if started || now >= countdownFrom || early {
            let after = todayMeetings.first { $0.start >= f.meeting.start && $0.end > now && $0.id != f.meeting.id
                && !hidden.contains($0.id) && !isAgendaOnly($0) }
            // Same as the Mac's menu bar: the mood (and the icon's colour) follow the next meeting to start.
            let moodMeeting = started ? after.flatMap { $0.start > now ? $0 : nil } : f.meeting
            liveActivity.show(f.meeting, live: f.live, next: after, onMac: joinMacName(for: f.meeting),
                              countdownFrom: started ? now : countdownFrom, moodMeeting: moodMeeting,
                              missedUntil: f.missedUntil, showsMissed: prefs.liveActivityShowsMissed)
            scheduleMissedCheck(f.missedUntil)
        } else if isActive {
            // Back in the app with nothing close: drop an early one; it'll come back when it's due.
            liveActivity.end()
        }
    }

    static let missedCheckTask = "cadence.liveactivity.missed-check"

    /// The app can't touch the activity while it's suspended, so ask iOS to wake it once a missed
    /// meeting's time is up, to take it down (or switch it to "Missed"). iOS decides when, so it's
    /// best effort: the activity's stale date redraws it meanwhile.
    private func scheduleMissedCheck(_ at: Date?) {
        guard let at, at > Date(), at != scheduledMissedCheck else { return }
        scheduledMissedCheck = at
        let request = BGAppRefreshTaskRequest(identifier: Self.missedCheckTask)
        request.earliestBeginDate = at
        try? BGTaskScheduler.shared.submit(request)
    }

    @ObservationIgnored private var scheduledMissedCheck: Date?

    /// Woken in the background (see `scheduleMissedCheck`).
    func backgroundRefresh() {
        refresh()
        updateLiveActivity()
    }

    static let calendarRefreshTask = "cadence.calendar.refresh"
    private static let calendarRefreshInterval: TimeInterval = 30 * 60

    /// Asks iOS to wake the app now and then to refetch this phone's calendars, so the widgets, the
    /// Live Activity and scheduled notifications pick up meetings added or moved since it was last
    /// open (#102). iOS decides when, and how often from how much Cadence is used: best effort. A
    /// Mac's meetings can't be fetched this way (the link only runs while the app is open).
    private func scheduleCalendarRefresh() {
        guard hasOwnSources else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.calendarRefreshTask)
        request.earliestBeginDate = Date().addingTimeInterval(Self.calendarRefreshInterval)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Woken in the background (see `scheduleCalendarRefresh`): refetch, then reschedule notifications
    /// and redraw the widgets (`refreshRemote` does both), and ask for the next wake.
    func backgroundCalendarRefresh() async {
        scheduleCalendarRefresh()
        await refreshRemote()
    }

    /// iOS ends Live Activities after 8 hours; don't start one so early it would expire first.
    private static let earlyStartLimit: TimeInterval = 7 * 3600

    // MARK: - Accounts (same shape as the Mac's AppState)

    private func syncFeeds(fetch: Bool) {
        var next: [ICSProvider] = []
        var fresh: [ICSProvider] = []
        for feed in prefs.icsFeeds where feed.enabled {
            if let existing = icsProviders.first(where: { $0.feed == feed }) {
                next.append(existing)
            } else {
                let p = ICSProvider(feed: feed)
                p.onChange = { [weak self] in self?.refresh() }
                next.append(p)
                fresh.append(p)
            }
        }
        icsProviders = next
        refresh()
        if fetch { for p in fresh { Task { await p.refreshRemote() } } }
    }

    private func syncGoogle(fetch: Bool) {
        var next: [GoogleCalendarProvider] = []
        var fresh: [GoogleCalendarProvider] = []
        for account in googleAuth.accounts {
            if let existing = googleProviders.first(where: { $0.accountID == account.id }) {
                next.append(existing)
            } else {
                let p = GoogleCalendarProvider(accountID: account.id, auth: googleAuth)
                p.onChange = { [weak self] in self?.refresh() }
                next.append(p)
                fresh.append(p)
            }
        }
        googleProviders = next
        refresh()
        if fetch { for p in fresh { Task { await p.refreshRemote() } } }
    }

    private func syncMicrosoft(fetch: Bool) {
        var next: [MicrosoftCalendarProvider] = []
        var fresh: [MicrosoftCalendarProvider] = []
        for account in microsoftAuth.accounts {
            if let existing = microsoftProviders.first(where: { $0.accountID == account.id }) {
                next.append(existing)
            } else {
                let p = MicrosoftCalendarProvider(accountID: account.id, auth: microsoftAuth)
                p.onChange = { [weak self] in self?.refresh() }
                next.append(p)
                fresh.append(p)
            }
        }
        microsoftProviders = next
        refresh()
        if fetch { for p in fresh { Task { await p.refreshRemote() } } }
    }

    func googleSignIn() async throws {
        let account = try await googleAuth.signIn()
        syncGoogle(fetch: false)
        await googleProviders.first { $0.accountID == account.id }?.refreshRemote()
        refresh()
    }

    func googleSignOut(_ account: GoogleAccount) {
        googleAuth.signOut(account)
        prefs.filters.disabledCalendarIDs = prefs.filters.disabledCalendarIDs.filter { !$0.hasPrefix("gcal:\(account.id):") }
        syncGoogle(fetch: false)
    }

    func microsoftSignIn() async throws {
        let account = try await microsoftAuth.signIn()
        syncMicrosoft(fetch: false)
        await microsoftProviders.first { $0.accountID == account.id }?.refreshRemote()
        refresh()
    }

    func microsoftSignOut(_ account: MicrosoftAccount) {
        microsoftAuth.signOut(account)
        prefs.filters.disabledCalendarIDs = prefs.filters.disabledCalendarIDs.filter { !$0.hasPrefix("msft:\(account.id):") }
        syncMicrosoft(fetch: false)
    }

    // MARK: - Macs

    /// Pair a Mac (added to the end of the list), or refresh one already paired.
    func pair(_ invite: PairingInvite) { link.pair(invite) }

    /// A pairing link opened from outside the app, waiting for the user to confirm it.
    var pendingInvite: PairingInvite?
    /// A meeting a widget asked to open, shown with what's attached to it (see RootView).
    var openedMeetingID: String?

    func confirmPendingPairing() {
        guard let invite = pendingInvite else { return }
        pendingInvite = nil
        pair(invite)
    }

    /// Unpair one Mac: its saved agenda goes with it.
    func unpair(_ macID: String) { link.unpair(macID) }

    // MARK: - URLs

    /// cadence-pair://… (scanned QR or pasted link), cadence-companion://join?id=… (Live Activity) and
    /// cadence-companion://meeting?id=… (a widget: the meeting with what's attached to it).
    @discardableResult
    func open(_ url: URL) -> Bool {
        if spotify.handle(url) { return true }
        if let invite = PairingInvite(url: url) {
            // Any web page, message or app can open a cadence-pair:// link, so one from outside the
            // app's own scanner waits for the user to say yes (see RootView).
            pendingInvite = invite
            return true
        }
        if url.scheme == "cadence-companion", url.host == "join",
           let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
           let id = items.first(where: { $0.name == "id" })?.value {
            if items.contains(where: { $0.name == "tap" }) { tapActivity(id: id) } else { join(id: id) }
            return true
        }
        if url.scheme == "cadence-companion", url.host == "meeting",
           let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value {
            // Shown once the meeting's known: the app may still be loading the agenda after a cold start.
            openedMeetingID = id
            return true
        }
        return false
    }
}
