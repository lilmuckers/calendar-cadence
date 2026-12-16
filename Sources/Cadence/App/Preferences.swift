import CadenceCore
import Foundation

enum InviteAlertStyle: String, Codable, CaseIterable, Identifiable {
    case off, notification, card
    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: "Don't alert"
        case .notification: "Notification"
        case .card: "Pop-up card"
        }
    }
}

/// Where clash and new-invite prompts show while an iPhone is connected in desk mode.
enum PromptPlace: String, Codable, CaseIterable, Identifiable {
    case both, mac, phone
    var id: String { rawValue }
    var label: String {
        switch self {
        case .both: "Mac and iPhone"
        case .mac: "This Mac only"
        case .phone: "iPhone only"
        }
    }
}

/// How much the menu bar item shows. macOS hides items that don't fit (behind the notch or
/// off the left edge) and offers apps no way to claim priority, so a narrower item survives longer.
enum MenuBarStyle: String, Codable, CaseIterable, Identifiable {
    case full, countdown, icon
    var id: String { rawValue }
    var label: String {
        switch self {
        case .full: "Icon, countdown and title"
        case .countdown: "Icon and countdown"
        case .icon: "Icon only"
        }
    }
}

enum TravelMode: String, Codable, CaseIterable, Identifiable {
    case driving, walking, transit
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .driving: "car.fill"
        case .walking: "figure.walk"
        case .transit: "tram.fill"
        }
    }
}

/// Writes an explicit `null` for nil: synthesized Codable leaves nil optionals out, and a missing
/// key reads back as the default.
@propertyWrapper
struct EncodesNil<Value: Codable & Equatable>: Codable, Equatable {
    var wrappedValue: Value?

    init(wrappedValue: Value?) { self.wrappedValue = wrappedValue }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        wrappedValue = c.decodeNil() ? nil : try c.decode(Value.self)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if let wrappedValue { try c.encode(wrappedValue) } else { try c.encodeNil() }
    }
}

/// App-wide settings persisted to UserDefaults as one JSON blob.
struct Preferences: Codable, Equatable {
    var filters = FilterSettings()
    var takeoverEnabled = true
    var takeoverLeadSeconds: Double = 30
    var takeoverAllScreens = true
    var takeoverOnlyWithLink = false
    var takeoverSound = true
    /// Minutes after the start time an ignored full-screen alert closes itself; 0 = stays until you act.
    var takeoverAutoDismissMinutes = 5
    /// "Running late" messages: the built-in wording, your own extras, and whether it's on.
    var lateMessages = LateMessageSettings()
    var whilePresenting: BusyAlertStyle = .banner
    var whileOnCall: BusyAlertStyle = .banner
    var showPanel = true
    var panelHidesWhenIdle = false
    var menuBarStyle: MenuBarStyle = .full
    /// Longest meeting title shown in the menu bar (characters) when the style is `.full`.
    var menuBarTitleLength = 22
    var preferNativeApps = true
    var travelMode: TravelMode = .driving
    var icsFeeds: [ICSFeed] = []
    /// nil = no shortcut. Saved as an explicit null so turning it off sticks.
    @EncodesNil var joinHotKey: HotKeySpec? = .defaultJoin
    var headsUpEnabled = false
    var headsUpMinutes = 5
    var leaveEnabled = true
    /// Minutes before you need to leave; 0 = "time to leave".
    var leaveOffsets: [Int] = [10, 0]
    var clashPromptEnabled = true
    /// Seconds two meetings may overlap before they count as a clash (see ClashDetector).
    var clashOverlapTolerance: TimeInterval = ClashDetector.defaultOverlapTolerance
    var panelStyle: PanelStyle = .standard
    /// Let AI assistants on this Mac connect through cadence-mcp.
    var mcpEnabled = true
    /// Assistant actions (tool names) that run without asking.
    var mcpAutoApprove: Set<String> = []
    /// Let assistants attach notes, links, checklists, bingo cards… to meetings (no confirmation).
    var mcpEnrichments = true
    /// The little "Notes" button at the bottom of the screen during meetings with enrichments.
    var showEnrichmentDrawer = true
    /// Slide the drawer open by itself when such a meeting starts.
    var enrichmentDrawerAutoOpen = false
    /// Working hours per weekday and daily breaks: find_free_time, break defences and day moments.
    var workSchedule = WorkSchedule()
    /// The menu shows where you are in the working day (focus time, a break, the end of the day).
    var dayMoments = true
    /// A notification as working hours end, summing up the day.
    var dayWrapNotification = true
    /// How far ahead meetings load (and reach a paired iPhone). Today and tomorrow by default.
    var lookAhead = LookAhead()
    var inviteHorizon: InviteHorizon = .twoDays
    /// Ask about unanswered invites once a day, at the morning summary time.
    var inviteReviewDaily = true
    /// Once a day, at the start of working hours, list today's meetings with a pre-read or prep.
    var prepReviewDaily = true
    var newInviteAlert: InviteAlertStyle = .card
    /// Replying to an invite for a repeating meeting answers the whole series (else just that one).
    var rsvpWholeSeries = false
    /// Where clash and invite prompts show while the iPhone is on its desk display.
    var promptPlace: PromptPlace = .both
    /// Calendars whose invites also ask for an event colour.
    var colorPromptCalendarIDs: Set<String> = []
    /// Calendars whose meetings get a notes area in the drawer without switching it on each time.
    var notesCalendarIDs: Set<String> = []
    /// Local labels (Work, Personal…) and which calendar wears which; shown on meetings in the menu.
    var calendarLabels = CalendarLabelSettings()
    /// Height of the notes area in the drawer when there are attachments above it (dragged by the user).
    var drawerNotesHeight: Double = 180
    /// Colours Cadence keeps itself (for sources that can't store one): seriesID or meeting id → palette id.
    var localEventColors: [String: String] = [:]
    var wrapUpEnabled = true
    var wrapUpMinutes = 5
    var wrapUpOnlyBackToBack = false
    var summaryEnabled = true
    /// Minutes after midnight.
    var summaryTime = 8 * 60 + 30
    var tomorrowPreview = true
    /// Hour from which the agenda also shows tomorrow (it always does once today is done).
    var tomorrowFromHour = 17
    /// Use colours set on individual events (Google, ICS) instead of the calendar colour.
    var useEventColors = true
    /// Offer only the colours a Google calendar has named, hiding stock and unnamed custom ones.
    var namedColorsOnly = false
    /// Step up to a bigger style 15 and 5 minutes before the meeting.
    var panelGrow = false
    /// 0 = always show the next meeting; otherwise only when one starts within this many minutes.
    var panelWithinMinutes = 0
    var panelShowDuringMeetings = true
    /// Notice a meeting ending early from the call stopping (the microphone going quiet), and ask.
    var detectEarlyEnd = true
    /// How long the "Meeting over?" question waits before ending the meeting itself; 0 = never.
    var earlyEndTimeoutSeconds = 60
    /// Single occurrences (Meeting.id) and whole series (Meeting.seriesID) kept off the panel.
    var panelHiddenMeetings: Set<String> = []
    var panelHiddenSeries: Set<String> = []
    /// Listen for a paired iPhone.
    var companionEnabled = true
    /// Let phones reach this Mac over Bluetooth when the network can't (a last resort).
    var companionBluetooth = true
    /// Full-screen alert on the Mac too while the iPhone is displaying, or only on the phone.
    var companionTakeover: CompanionTakeoverMode = .macAndPhone
    /// Still late with the alert on the phone only: bring it up on the Mac after this long.
    var companionEscalation: CompanionEscalation = .thirtySeconds
    /// Which browser profile opens which meeting (default browser only).
    var profileRules = ProfileRules()
    /// Use `profileRules` at all; off, every link opens in the default browser as it is.
    var browserProfilesEnabled = true
    /// Music/Spotify here show on the phone's desk display, with play, pause and skip.
    var shareMediaWithPhone = true
    /// Media remote control: while the phone shows its desk display, the Mac's media keys (volume,
    /// mute, play/pause, next, previous) go to the phone instead. Needs Accessibility access.
    var mediaRemoteControl = false
    /// Stop taking the keys once the phone has been paused this long (off = for as long as the
    /// desk display is up).
    var mediaRemotePauseLimitEnabled = true
    var mediaRemotePauseLimitSeconds = 30
    /// The Mac's mini-player for the phone.
    var mediaHUD: MediaHUDMode = .onKeys
    /// The mini-player sits as a small pill and opens out while the pointer's over it.
    var mediaHUDCompact = false
    /// A meeting alert fades out Music or Spotify on this Mac...
    var fadeMediaForAlerts = false
    /// ...and says which meeting it is.
    var announceAlerts = true
    /// How Cadence updates itself. nil = not chosen yet, so the welcome screen asks.
    @EncodesNil var updateMode: UpdateMode? = nil
    /// The "Finish setting up" checklist in the menu was put away.
    var setupChecklistDismissed = false
    /// Reopen Cadence by itself when it crashes.
    var restartAfterCrash = true

    /// The pause limit for the media remote control, nil when it's off.
    var mediaRemotePauseLimit: TimeInterval? {
        mediaRemotePauseLimitEnabled ? TimeInterval(max(1, mediaRemotePauseLimitSeconds)) : nil
    }

    /// Setup has been through once (finished or closed): set as soon as an update choice exists.
    var setupDone: Bool { updateMode != nil }

    /// The alert settings a setup preset touches.
    var alertSettings: AlertSettings {
        get {
            AlertSettings(takeoverEnabled: takeoverEnabled, takeoverLeadSeconds: takeoverLeadSeconds,
                          takeoverAutoDismissMinutes: takeoverAutoDismissMinutes,
                          headsUpEnabled: headsUpEnabled, headsUpMinutes: headsUpMinutes)
        }
        set {
            takeoverEnabled = newValue.takeoverEnabled
            takeoverLeadSeconds = newValue.takeoverLeadSeconds
            takeoverAutoDismissMinutes = newValue.takeoverAutoDismissMinutes
            headsUpEnabled = newValue.headsUpEnabled
            headsUpMinutes = newValue.headsUpMinutes
        }
    }

    /// Whether an optional feature is on (#142). Each maps to the switch that already ran it.
    func has(_ feature: CadenceFeature) -> Bool {
        switch feature {
        case .workingHours: workSchedule.enabled
        case .runningLate: lateMessages.enabled
        case .iPhone: companionEnabled
        case .browserProfiles: browserProfilesEnabled
        case .assistants: mcpEnabled
        }
    }

    mutating func set(_ feature: CadenceFeature, on: Bool) {
        switch feature {
        case .workingHours: workSchedule.enabled = on
        case .runningLate: lateMessages.enabled = on
        case .iPhone: companionEnabled = on
        case .browserProfiles: browserProfilesEnabled = on
        case .assistants: mcpEnabled = on
        }
    }

    var features: Set<CadenceFeature> { Set(CadenceFeature.allCases.filter(has)) }

    mutating func apply(_ level: FeatureLevel) {
        for f in CadenceFeature.allCases { set(f, on: level.features.contains(f)) }
    }

    private static let key = "Cadence.preferences.v1"

    static func load() -> Preferences {
        guard let data = UserDefaults.standard.data(forKey: key),
              let prefs = try? JSONDecoder().decode(Preferences.self, from: data) else { return Preferences() }
        return prefs
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

extension Preferences {
    private enum LegacyKeys: String, CodingKey {
        case showMenuBarTitle
        case workStart, workEnd
    }

    // Tolerate older/partial saved blobs: any missing key falls back to its default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Preferences()
        filters = try c.decodeIfPresent(FilterSettings.self, forKey: .filters) ?? d.filters
        takeoverEnabled = try c.decodeIfPresent(Bool.self, forKey: .takeoverEnabled) ?? d.takeoverEnabled
        takeoverLeadSeconds = try c.decodeIfPresent(Double.self, forKey: .takeoverLeadSeconds) ?? d.takeoverLeadSeconds
        takeoverAllScreens = try c.decodeIfPresent(Bool.self, forKey: .takeoverAllScreens) ?? d.takeoverAllScreens
        takeoverOnlyWithLink = try c.decodeIfPresent(Bool.self, forKey: .takeoverOnlyWithLink) ?? d.takeoverOnlyWithLink
        takeoverSound = try c.decodeIfPresent(Bool.self, forKey: .takeoverSound) ?? d.takeoverSound
        takeoverAutoDismissMinutes = try c.decodeIfPresent(Int.self, forKey: .takeoverAutoDismissMinutes) ?? d.takeoverAutoDismissMinutes
        lateMessages = (try? c.decodeIfPresent(LateMessageSettings.self, forKey: .lateMessages)) ?? d.lateMessages
        whilePresenting = try c.decodeIfPresent(BusyAlertStyle.self, forKey: .whilePresenting) ?? d.whilePresenting
        whileOnCall = try c.decodeIfPresent(BusyAlertStyle.self, forKey: .whileOnCall) ?? d.whileOnCall
        showPanel = try c.decodeIfPresent(Bool.self, forKey: .showPanel) ?? d.showPanel
        panelHidesWhenIdle = try c.decodeIfPresent(Bool.self, forKey: .panelHidesWhenIdle) ?? d.panelHidesWhenIdle
        if let style = try? c.decodeIfPresent(MenuBarStyle.self, forKey: .menuBarStyle) {
            menuBarStyle = style
        } else {
            // Older builds stored a plain on/off "show title and countdown" toggle.
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            let showTitle = try legacy.decodeIfPresent(Bool.self, forKey: .showMenuBarTitle) ?? true
            menuBarStyle = showTitle ? .full : .icon
        }
        menuBarTitleLength = try c.decodeIfPresent(Int.self, forKey: .menuBarTitleLength) ?? d.menuBarTitleLength
        preferNativeApps = try c.decodeIfPresent(Bool.self, forKey: .preferNativeApps) ?? d.preferNativeApps
        travelMode = try c.decodeIfPresent(TravelMode.self, forKey: .travelMode) ?? d.travelMode
        icsFeeds = try c.decodeIfPresent([ICSFeed].self, forKey: .icsFeeds) ?? d.icsFeeds
        joinHotKey = c.contains(.joinHotKey) ? try c.decodeIfPresent(HotKeySpec.self, forKey: .joinHotKey) : d.joinHotKey
        headsUpEnabled = try c.decodeIfPresent(Bool.self, forKey: .headsUpEnabled) ?? d.headsUpEnabled
        headsUpMinutes = try c.decodeIfPresent(Int.self, forKey: .headsUpMinutes) ?? d.headsUpMinutes
        leaveEnabled = try c.decodeIfPresent(Bool.self, forKey: .leaveEnabled) ?? d.leaveEnabled
        leaveOffsets = try c.decodeIfPresent([Int].self, forKey: .leaveOffsets) ?? d.leaveOffsets
        clashPromptEnabled = try c.decodeIfPresent(Bool.self, forKey: .clashPromptEnabled) ?? d.clashPromptEnabled
        clashOverlapTolerance = try c.decodeIfPresent(TimeInterval.self, forKey: .clashOverlapTolerance) ?? d.clashOverlapTolerance
        useEventColors = try c.decodeIfPresent(Bool.self, forKey: .useEventColors) ?? d.useEventColors
        namedColorsOnly = try c.decodeIfPresent(Bool.self, forKey: .namedColorsOnly) ?? d.namedColorsOnly
        mcpEnabled = try c.decodeIfPresent(Bool.self, forKey: .mcpEnabled) ?? d.mcpEnabled
        mcpAutoApprove = try c.decodeIfPresent(Set<String>.self, forKey: .mcpAutoApprove) ?? d.mcpAutoApprove
        mcpEnrichments = try c.decodeIfPresent(Bool.self, forKey: .mcpEnrichments) ?? d.mcpEnrichments
        showEnrichmentDrawer = try c.decodeIfPresent(Bool.self, forKey: .showEnrichmentDrawer) ?? d.showEnrichmentDrawer
        enrichmentDrawerAutoOpen = try c.decodeIfPresent(Bool.self, forKey: .enrichmentDrawerAutoOpen) ?? d.enrichmentDrawerAutoOpen
        if let schedule = try? c.decodeIfPresent(WorkSchedule.self, forKey: .workSchedule) {
            workSchedule = schedule
        } else {
            // Older builds kept one start and end for find_free_time, Monday to Friday.
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            let start = (try? legacy.decodeIfPresent(Int.self, forKey: .workStart)) ?? nil
            let end = (try? legacy.decodeIfPresent(Int.self, forKey: .workEnd)) ?? nil
            workSchedule = d.workSchedule
            if let start, let end { workSchedule.days = WorkSchedule.weekdays(start: start, end: end) }
        }
        lookAhead = (try? c.decodeIfPresent(LookAhead.self, forKey: .lookAhead)) ?? d.lookAhead
        inviteHorizon = (try? c.decodeIfPresent(InviteHorizon.self, forKey: .inviteHorizon)) ?? d.inviteHorizon
        inviteReviewDaily = try c.decodeIfPresent(Bool.self, forKey: .inviteReviewDaily) ?? d.inviteReviewDaily
        prepReviewDaily = (try? c.decodeIfPresent(Bool.self, forKey: .prepReviewDaily)) ?? d.prepReviewDaily
        newInviteAlert = (try? c.decodeIfPresent(InviteAlertStyle.self, forKey: .newInviteAlert)) ?? d.newInviteAlert
        rsvpWholeSeries = (try? c.decodeIfPresent(Bool.self, forKey: .rsvpWholeSeries)) ?? d.rsvpWholeSeries
        promptPlace = (try? c.decodeIfPresent(PromptPlace.self, forKey: .promptPlace)) ?? d.promptPlace
        colorPromptCalendarIDs = try c.decodeIfPresent(Set<String>.self, forKey: .colorPromptCalendarIDs) ?? d.colorPromptCalendarIDs
        drawerNotesHeight = try c.decodeIfPresent(Double.self, forKey: .drawerNotesHeight) ?? d.drawerNotesHeight
        notesCalendarIDs = try c.decodeIfPresent(Set<String>.self, forKey: .notesCalendarIDs) ?? d.notesCalendarIDs
        calendarLabels = (try? c.decodeIfPresent(CalendarLabelSettings.self, forKey: .calendarLabels)) ?? d.calendarLabels
        localEventColors = try c.decodeIfPresent([String: String].self, forKey: .localEventColors) ?? d.localEventColors
        wrapUpEnabled = try c.decodeIfPresent(Bool.self, forKey: .wrapUpEnabled) ?? d.wrapUpEnabled
        wrapUpMinutes = try c.decodeIfPresent(Int.self, forKey: .wrapUpMinutes) ?? d.wrapUpMinutes
        wrapUpOnlyBackToBack = try c.decodeIfPresent(Bool.self, forKey: .wrapUpOnlyBackToBack) ?? d.wrapUpOnlyBackToBack
        summaryEnabled = try c.decodeIfPresent(Bool.self, forKey: .summaryEnabled) ?? d.summaryEnabled
        summaryTime = try c.decodeIfPresent(Int.self, forKey: .summaryTime) ?? d.summaryTime
        tomorrowPreview = try c.decodeIfPresent(Bool.self, forKey: .tomorrowPreview) ?? d.tomorrowPreview
        dayMoments = try c.decodeIfPresent(Bool.self, forKey: .dayMoments) ?? d.dayMoments
        dayWrapNotification = try c.decodeIfPresent(Bool.self, forKey: .dayWrapNotification) ?? d.dayWrapNotification
        tomorrowFromHour = try c.decodeIfPresent(Int.self, forKey: .tomorrowFromHour) ?? d.tomorrowFromHour
        panelStyle = (try? c.decodeIfPresent(PanelStyle.self, forKey: .panelStyle)) ?? d.panelStyle
        panelGrow = try c.decodeIfPresent(Bool.self, forKey: .panelGrow) ?? d.panelGrow
        panelWithinMinutes = try c.decodeIfPresent(Int.self, forKey: .panelWithinMinutes) ?? d.panelWithinMinutes
        panelShowDuringMeetings = try c.decodeIfPresent(Bool.self, forKey: .panelShowDuringMeetings) ?? d.panelShowDuringMeetings
        detectEarlyEnd = try c.decodeIfPresent(Bool.self, forKey: .detectEarlyEnd) ?? d.detectEarlyEnd
        earlyEndTimeoutSeconds = try c.decodeIfPresent(Int.self, forKey: .earlyEndTimeoutSeconds) ?? d.earlyEndTimeoutSeconds
        panelHiddenMeetings = try c.decodeIfPresent(Set<String>.self, forKey: .panelHiddenMeetings) ?? d.panelHiddenMeetings
        panelHiddenSeries = try c.decodeIfPresent(Set<String>.self, forKey: .panelHiddenSeries) ?? d.panelHiddenSeries
        companionEnabled = try c.decodeIfPresent(Bool.self, forKey: .companionEnabled) ?? d.companionEnabled
        companionBluetooth = try c.decodeIfPresent(Bool.self, forKey: .companionBluetooth) ?? d.companionBluetooth
        companionTakeover = (try? c.decodeIfPresent(CompanionTakeoverMode.self, forKey: .companionTakeover)) ?? d.companionTakeover
        companionEscalation = (try? c.decodeIfPresent(CompanionEscalation.self, forKey: .companionEscalation)) ?? d.companionEscalation
        profileRules = (try? c.decodeIfPresent(ProfileRules.self, forKey: .profileRules)) ?? d.profileRules
        browserProfilesEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .browserProfilesEnabled)) ?? d.browserProfilesEnabled
        shareMediaWithPhone = try c.decodeIfPresent(Bool.self, forKey: .shareMediaWithPhone) ?? d.shareMediaWithPhone
        mediaRemoteControl = try c.decodeIfPresent(Bool.self, forKey: .mediaRemoteControl) ?? d.mediaRemoteControl
        mediaRemotePauseLimitEnabled = try c.decodeIfPresent(Bool.self, forKey: .mediaRemotePauseLimitEnabled) ?? d.mediaRemotePauseLimitEnabled
        mediaRemotePauseLimitSeconds = try c.decodeIfPresent(Int.self, forKey: .mediaRemotePauseLimitSeconds) ?? d.mediaRemotePauseLimitSeconds
        mediaHUD = (try? c.decodeIfPresent(MediaHUDMode.self, forKey: .mediaHUD)) ?? d.mediaHUD
        mediaHUDCompact = try c.decodeIfPresent(Bool.self, forKey: .mediaHUDCompact) ?? d.mediaHUDCompact
        fadeMediaForAlerts = try c.decodeIfPresent(Bool.self, forKey: .fadeMediaForAlerts) ?? d.fadeMediaForAlerts
        announceAlerts = try c.decodeIfPresent(Bool.self, forKey: .announceAlerts) ?? d.announceAlerts
        updateMode = (try? c.decodeIfPresent(UpdateMode.self, forKey: .updateMode)) ?? d.updateMode
        setupChecklistDismissed = try c.decodeIfPresent(Bool.self, forKey: .setupChecklistDismissed) ?? d.setupChecklistDismissed
        restartAfterCrash = try c.decodeIfPresent(Bool.self, forKey: .restartAfterCrash) ?? d.restartAfterCrash
    }
}
