import CadenceCore
import SwiftUI

/// One agenda line: colour bar, time, title, metadata, Join; expands to show map/notes.
struct EventRow: View {
    @Environment(AppState.self) private var state
    let meeting: Meeting
    let expanded: Bool
    let toggle: () -> Void
    @State private var hovering = false

    private var isPast: Bool { meeting.end <= state.now }
    private var isLive: Bool { meeting.isInProgress(at: state.now) && state.earlyEnds[meeting.id] == nil }
    /// Declined meetings a calendar keeps on the agenda: a small greyed-out row (time, title, note)
    /// until expanded, when they read like any other meeting.
    private var isDeclined: Bool { meeting.participation == .declined }
    private var isCompact: Bool { isDeclined && !expanded }
    private var canExpand: Bool { isDeclined || meeting.physicalLocation != nil || notes != nil || meeting.organizer != nil }
    private var notes: String? {
        guard let n = meeting.notes else { return nil }
        let text = MeetingLinkDetector.plainText(n)
        return text.isEmpty ? nil : text
    }

    var body: some View {
        Group {
            if isCompact { declinedRow } else { fullRow }
        }
        .background(
            RoundedRectangle(cornerRadius: Theme.rowCorner, style: .continuous)
                .fill(background)
        )
        .saveFlash(state.saveStates[meeting.id], tint: meeting.tint)
        .animation(.easeOut(duration: 0.25), value: meeting.eventColor)
        .opacity(isCompact ? (isPast ? 0.35 : 0.6) : isPast && !expanded ? 0.45 : 1)
        .onHover { hovering = $0 }
        // This meeting first (reply, join, open, notes, running late), then how it alerts, then
        // what changes its whole calendar, in its own submenu so it isn't changed by mistake.
        .contextMenu {
            EventActionsMenu(meeting: meeting)
            if let link = meeting.joinLink {
                Button("Join") { state.join(meeting) }
                JoinInMenu(meeting: meeting)
                Button("Copy Meeting Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(link.url.absoluteString, forType: .string)
                }
            }
            if state.canOpenInCalendar(meeting) {
                Button(state.openInCalendarLabel(meeting)) { state.openInCalendar(meeting) }
            }
            if state.hasAttachmentsOrNotes(meeting) {
                Button("View Attachments…") { state.onShowAttachments?(meeting) }
            }
            if !meeting.isAllDay {
                NotesMenu(meeting: meeting)
                RunningLateMenu(meeting: meeting)
                Divider()
                ClashAlertsMenu(meeting: meeting)
                PanelVisibilityMenu(meeting: meeting)
            }
            Divider()
            CalendarMenu(meeting: meeting)
        }
    }

    /// One short line for a declined meeting: time, struck-through title, "Declined", and the note
    /// (yours from the drawer, else the invite's description). No attendees, links or Join.
    private var declinedRow: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 10) {
                Capsule()
                    .strokeBorder(meeting.tint, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    .frame(width: 4, height: 14)
                    .help(meeting.calendar.title)
                Text(meeting.isAllDay ? "All day" : Theme.time(meeting.start))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .frame(width: 58, alignment: .leading)
                Text(meeting.title)
                    .font(.system(size: 12))
                    .strikethrough(color: .secondary)
                    .lineLimit(1)
                Text("Declined")
                    .font(.system(size: 9, weight: .semibold))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(.primary.opacity(0.08)))
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            if let declinedNote {
                Text(declinedNote)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .padding(.leading, 82)
            }
        }
        .foregroundStyle(.secondary)
        .padding(.vertical, 4)
        .padding(.horizontal, 10)
        .contentShape(Rectangle())
        .onTapGesture { toggle() }
        .help("You declined this. Click for details; right-click to accept after all.")
    }

    private var declinedNote: String? {
        MarkdownBlocks.firstLine(state.note(for: meeting)?.markdown) ?? MarkdownBlocks.firstLine(notes)
    }

    private var fullRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Capsule()
                    .fill(meeting.tint.gradient)
                    .frame(width: 4)
                    .frame(maxHeight: .infinity)
                    .help(meeting.calendar.title)

                VStack(alignment: .leading, spacing: 1) {
                    Text(meeting.isAllDay ? "All day" : Theme.time(meeting.start))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    if !meeting.isAllDay {
                        Text(Theme.time(meeting.end))
                            .font(.system(size: 11, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 58, alignment: .leading)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(meeting.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(expanded ? 3 : 1)
                        if isLive { LiveBadge(color: meeting.tint) }
                    }
                    metadata
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 6) {
                    if !isPast {
                        // Only the meeting you're in or heading to next gets the filled pill.
                        JoinButton(meeting: meeting, size: .small,
                                   prominent: isLive || state.next?.id == meeting.id)
                    }
                    if canExpand {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
            .onTapGesture { if canExpand { toggle() } }

            if let save = state.saveStates[meeting.id] {
                SaveIndicator(state: save, tint: meeting.tint)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
            } else if isLive {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(meeting.tint.opacity(0.18))
                        Capsule().fill(meeting.tint.gradient).frame(width: max(4, geo.size.width * progress))
                    }
                }
                .frame(height: 3)
                .padding(.horizontal, 10)
                    .padding(.bottom, 6)
            }

            if expanded {
                EventDetail(meeting: meeting, notes: notes)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var background: Color {
        if isLive { return meeting.tint.opacity(0.12) }
        if expanded || hovering { return .primary.opacity(0.05) }
        return .clear
    }

    private var progress: Double {
        guard meeting.duration > 0 else { return 0 }
        return min(1, max(0, state.now.timeIntervalSince(meeting.start) / meeting.duration))
    }

    /// Second line: the calendar's label (when the menu mixes kinds of meeting), indicators that
    /// need action (clash, RSVP) in colour, then quiet grey ones,
    /// then location and attendee count. Counts and details live in the tooltips and the expanded row.
    private var metadata: some View {
        let isClash = state.clashes.contains(where: { $0.meetings.contains { $0.id == meeting.id } })
        let needsReply = meeting.participation == .tentative || meeting.participation == .pending
        let prep = state.prep(for: meeting)
        let attached = state.enrichments(for: meeting)
        let hasNotes = state.hasNotes(meeting)
        let agendaOnly = state.isAgendaOnly(meeting)
        let hidden = state.isHiddenFromPanel(meeting)
        let actionable = isClash || needsReply
        let quiet = prep != nil || !attached.isEmpty || hasNotes || agendaOnly || hidden
        let details = meeting.physicalLocation != nil || meeting.attendeeCount > 1
        let label = state.menuShowsCalendarLabels ? state.calendarLabel(for: meeting) : nil

        return HStack(spacing: 6) {
            if let label {
                Text(label.name)
                    .fontWeight(.medium)
                    .foregroundStyle(Color(label.color))
                    .help("\(meeting.calendar.title) · right-click → “\(meeting.calendar.title)” Calendar → Label to change it")
                if actionable || quiet || details { dot }
            }
            if actionable {
                HStack(spacing: 5) {
                    if isClash {
                        Image(systemName: state.suppressedByClash.contains(meeting.id) ? "bell.slash.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .help(state.suppressedByClash.contains(meeting.id)
                                  ? "Clash — you chose not to be alerted for this one. Right-click → Clash Alerts to change."
                                  : "Overlaps another meeting. Right-click → Clash Alerts to choose which one alerts.")
                    }
                    if needsReply {
                        Image(systemName: "questionmark.circle.fill")
                            .foregroundStyle(.orange)
                            .help(meeting.participation == .pending ? "Not responded" : "Tentative")
                    }
                }
            }
            if quiet {
                if actionable { dot }
                HStack(spacing: 5) {
                    if let prep {
                        Button { state.onShowEnrichments?(meeting) } label: {
                            Image(systemName: prep.preReads > 0 ? "book" : "checklist")
                        }
                        .buttonStyle(.plain)
                        .help([prep.preReadLabel, prep.prepLabel].compactMap { $0 }.joined(separator: " · "))
                    }
                    if !attached.isEmpty {
                        Button { state.onShowEnrichments?(meeting) } label: { Image(systemName: "paperclip") }
                            .buttonStyle(.plain)
                            .help("Attached by an assistant: " + attached.map(\.title).joined(separator: ", "))
                    }
                    if hasNotes {
                        Button { state.onShowNotes?(meeting) } label: { Image(systemName: "note.text") }
                            .buttonStyle(.plain)
                            .help("Your notes for this meeting")
                    }
                    if agendaOnly {
                        Image(systemName: "bell.slash")
                            .help("Agenda only — this calendar never alerts or clashes")
                    }
                    if hidden {
                        Image(systemName: "eye.slash")
                            .help("Hidden from the countdown panel")
                    }
                }
                .foregroundStyle(.secondary)
            }
            if details {
                if actionable || quiet { dot }
                if let loc = meeting.physicalLocation {
                    Label(loc, systemImage: "mappin").labelStyle(.titleAndIcon).lineLimit(1)
                    if meeting.attendeeCount > 1 { dot }
                }
                if meeting.attendeeCount > 1 {
                    Label("\(meeting.attendeeCount)", systemImage: "person.2.fill").labelStyle(.titleAndIcon)
                }
            }
            if label == nil && !actionable && !quiet && !details {
                // Keep every row two lines tall; the calendar name is the quiet fallback.
                Text(meeting.calendar.title)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private var dot: some View {
        Text("·").foregroundStyle(.tertiary)
    }
}

private struct LiveBadge: View {
    let color: Color
    @State private var pulse = false
    /// The dropdown's window lives on while closed; don't keep a looping animation running in it.
    @Environment(\.windowVisible) private var windowVisible

    var body: some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 5, height: 5)
                .opacity(pulse && windowVisible ? 0.3 : 1)
                .animation(windowVisible ? .easeInOut(duration: 0.9).repeatForever() : nil, value: pulse && windowVisible)
            Text("NOW").font(.system(size: 9, weight: .bold)).tracking(0.5)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Capsule().fill(color.opacity(0.15)))
        .onAppear { pulse = true }
    }
}

/// Expanded section: map + travel time for physical locations, organiser, notes.
private struct EventDetail: View {
    @Environment(AppState.self) private var state
    let meeting: Meeting
    let notes: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let location = meeting.physicalLocation {
                LocationDetail(query: location, tint: meeting.tint, start: meeting.start)
            }
            if let organizer = meeting.organizer {
                Label("Organised by \(organizer)", systemImage: "person.crop.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            if let notes {
                Text(notes)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(8)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.primary.opacity(0.04)))
            }
        }
        .padding(.leading, 14)
    }
}

/// Context-menu items to keep a meeting (or its whole series) off the countdown panel.
struct PanelVisibilityMenu: View {
    @Environment(AppState.self) private var state
    let meeting: Meeting

    var body: some View {
        if state.isHiddenFromPanel(meeting) {
            Button("Show in Countdown Panel") { state.showInPanel(meeting) }
        } else if state.isRecurring(meeting) {
            Menu("Hide from Countdown Panel") {
                Button("This Event") { state.hideFromPanel(meeting, series: false) }
                Button("All Occurrences") { state.hideFromPanel(meeting, series: true) }
            }
        } else {
            Button("Hide from Countdown Panel") { state.hideFromPanel(meeting, series: false) }
        }
    }
}

/// "Clash Alerts ▸" — change or undo the choice made in the clash prompt.
struct ClashAlertsMenu: View {
    @Environment(AppState.self) private var state
    let meeting: Meeting

    var body: some View {
        ForEach(state.clashes(involving: meeting), id: \.key) { clash in
            let choice = state.clashChoice(clash)
            let others = clash.meetings.filter { $0.id != meeting.id }
            Menu(others.count == 1 ? "Clash Alerts (with \(others[0].title))" : "Clash Alerts") {
                ForEach(clash.meetings) { m in
                    item(m.id == meeting.id ? "Alert for This One Only" : "Alert for “\(m.title)” Only",
                         checked: choice == m.id) { state.resolveClash(clash, choice: m.id) }
                }
                item("Alert for All of Them", checked: choice == "all") { state.resolveClash(clash, choice: "all") }
                Divider()
                Button("Ask Again…") { state.askAgain(clash) }
            }
        }
    }

    @ViewBuilder private func item(_ title: String, checked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if checked { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }
}
