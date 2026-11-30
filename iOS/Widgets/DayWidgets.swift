import AppIntents
import SwiftUI
import WidgetKit

// The two bigger widgets: today's agenda (large) and the next meeting with what's attached to it
// (medium and large). Both can be set to show only on working days or during working hours; outside
// those they show the mascot off duty. Tapping a meeting opens it in the app with its attachments.

// MARK: - Configuration

enum WidgetShowingOption: String, AppEnum {
    case always, workWeek, workDay

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Show"
    static let caseDisplayRepresentations: [WidgetShowingOption: DisplayRepresentation] = [
        .always: "All the time",
        .workWeek: "On working days",
        .workDay: "During working hours",
    ]

    var value: WidgetShowing {
        switch self {
        case .always: .always
        case .workWeek: .workWeek
        case .workDay: .workDay
        }
    }
}

struct WidgetShowingIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Show"
    static let description = IntentDescription("When the widget shows your day. Working days and hours come from your schedule in Cadence.")

    @Parameter(title: "Show", default: .always)
    var showing: WidgetShowingOption

    init() {}
}

// MARK: - Timeline

struct DayEntry: TimelineEntry {
    let date: Date
    let schedule: WidgetSchedule?
    let showing: WidgetShowing

    /// No schedule saved yet (app not opened since install, or no App Group).
    var unknown: Bool { schedule == nil }
    /// Outside the days or hours the widget is set to show.
    var offDuty: Bool { !(schedule?.shows(showing, at: date) ?? true) }
    var live: WidgetMeeting? { schedule?.live(at: date) }
    var next: WidgetMeeting? { schedule?.next(after: date) }
    var tomorrow: WidgetMeeting? { schedule?.tomorrowFirst(after: date) }
    var segment: WidgetSegment? { schedule?.segment(at: date) }
    var mood: ActivityMood { schedule?.mood(at: date) ?? .calm }

    static var sample: DayEntry {
        // Late in the evening the sample day would run past midnight, so it stops moving at 20:00.
        let cal = Calendar.current
        let now = min(Date(), cal.date(bySettingHour: 20, minute: 0, second: 0, of: Date()) ?? Date())
        func at(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }
        let meetings = [
            WidgetMeeting(id: "s1", title: "Team Stand-up", start: at(-50), end: at(-35), red: 0.35, green: 0.75, blue: 0.45, hasLink: true),
            WidgetMeeting(id: "s2", title: "Design Review", start: at(23), end: at(53), red: 0.35, green: 0.55, blue: 0.95, hasLink: true,
                          attachments: [WidgetAttachment(title: "Agenda", symbol: "list.bullet.clipboard"),
                                        WidgetAttachment(title: "Pre-read: new onboarding", symbol: "book"),
                                        WidgetAttachment(title: "Who's coming", symbol: "person.2")]),
            WidgetMeeting(id: "s3", title: "1:1 with Sam", start: at(90), end: at(120), red: 0.95, green: 0.6, blue: 0.25, hasLink: false,
                          attachments: [WidgetAttachment(title: "Your notes", symbol: "note.text")]),
            WidgetMeeting(id: "s4", title: "Quarterly Planning", start: at(150), end: at(210), red: 0.7, green: 0.45, blue: 0.9, hasLink: true,
                          attachments: [WidgetAttachment(title: "Numbers", symbol: "chart.bar"), WidgetAttachment(title: "Links", symbol: "link")]),
        ]
        return DayEntry(date: now, schedule: WidgetSchedule(meetings: meetings, generatedAt: now), showing: .always)
    }
}

struct DayProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> DayEntry { .sample }

    func snapshot(for configuration: WidgetShowingIntent, in context: Context) async -> DayEntry {
        let schedule = WidgetSchedule.load()
        // The gallery shows a sample when there's nothing real to preview.
        if context.isPreview, schedule?.today(at: Date()).contains(where: { $0.end > Date() }) != true { return .sample }
        return DayEntry(date: Date(), schedule: schedule, showing: configuration.showing.value)
    }

    func timeline(for configuration: WidgetShowingIntent, in context: Context) async -> Timeline<DayEntry> {
        let now = Date()
        let schedule = WidgetSchedule.load()
        let dates = schedule?.entryDates(from: now) ?? [now]
        let entries = dates.map { DayEntry(date: $0, schedule: schedule, showing: configuration.showing.value) }
        // As for Next Meeting: come back on our own in case the app's reload was dropped.
        let refresh = min(dates.last.flatMap { $0 > now ? $0 : nil } ?? .distantFuture, now.addingTimeInterval(WidgetSchedule.refreshInterval))
        return Timeline(entries: entries, policy: .after(refresh))
    }
}

// MARK: - Widgets

struct AgendaWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TodayAgenda", intent: WidgetShowingIntent.self, provider: DayProvider()) { entry in
            AgendaWidgetView(entry: entry).dayWidgetBackground()
        }
        .configurationDisplayName("Today's Agenda")
        .description("The rest of today's meetings and what's attached to them. Tap one to open it.")
        .supportedFamilies([.systemLarge])
    }
}

struct MeetingPrepWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "MeetingPrep", intent: WidgetShowingIntent.self, provider: DayProvider()) { entry in
            MeetingPrepView(entry: entry).dayWidgetBackground()
        }
        .configurationDisplayName("Meeting Prep")
        .description("Your next meeting and what's attached to it: agendas, pre-reads, notes.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

private extension View {
    func dayWidgetBackground() -> some View {
        containerBackground(for: .widget) {
            LinearGradient(colors: [Color(white: 0.13), Color(white: 0.06)], startPoint: .top, endPoint: .bottom)
        }
    }
}

private let openURL = URL(string: "cadence-companion://open")!

private func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

// MARK: - Off duty

/// Outside the days or hours the widget shows: the mascot with a coffee before work, waving after.
private struct OffDutyView: View {
    let entry: DayEntry
    var compact = false

    var body: some View {
        let hours = entry.schedule?.workHours(on: entry.date)
        let before = hours.map { entry.date < $0.start } ?? false
        let title = hours == nil ? "Day off" : before ? "Work starts at \(time(hours!.start))" : "Done for the day"
        let detail = hours == nil ? "Your meetings show here on working days." : before ? "Your day shows here once it starts." : "See you tomorrow."
        let layout = compact ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 12))
        layout {
            GooglyMascot(pose: before ? .coffee : .wave, height: compact ? 64 : 110, animated: false).foregroundStyle(.white)
            VStack(alignment: compact ? .leading : .center, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(.white)
                Text(detail).font(.caption).foregroundStyle(.white.opacity(0.65))
            }
            .multilineTextAlignment(compact ? .leading : .center)
            if compact { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(openURL)
    }
}

// MARK: - Attachments

/// Up to `limit` attachment symbols, then "+n".
private struct AttachmentBadges: View {
    let attachments: [WidgetAttachment]
    let tint: Color
    var limit = 3

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(attachments.prefix(limit).enumerated()), id: \.offset) { _, a in
                Image(systemName: a.symbol).font(.system(size: 11, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .background(tint.opacity(0.28), in: Circle())
            }
            if attachments.count > limit {
                Text("+\(attachments.count - limit)").font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(attachments.map(\.title).formatted(.list(type: .and)))
    }
}

/// Attachments as a list of titles, for the prep widget.
private struct AttachmentList: View {
    let attachments: [WidgetAttachment]
    let tint: Color
    let limit: Int
    var large = false

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 7 : 4) {
            if attachments.isEmpty {
                Text("Nothing attached").font(.caption).foregroundStyle(.white.opacity(0.45))
            }
            ForEach(Array(attachments.prefix(limit).enumerated()), id: \.offset) { _, a in
                HStack(spacing: 7) {
                    Image(systemName: a.symbol).font(.system(size: large ? 12 : 10, weight: .semibold))
                        .frame(width: large ? 26 : 20, height: large ? 26 : 20)
                        .background(tint.opacity(0.28), in: Circle())
                    Text(a.title).font(large ? .subheadline.weight(.medium) : .caption.weight(.medium)).lineLimit(1)
                }
                .foregroundStyle(.white)
            }
            if attachments.count > limit {
                Text("+\(attachments.count - limit) more").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

// MARK: - Today's Agenda

struct AgendaWidgetView: View {
    let entry: DayEntry
    /// Most rows first: the agenda shows as many as fit (fewer with large text).
    private static let rowCounts = [6, 5, 4, 3, 2]

    var body: some View {
        if entry.offDuty {
            OffDutyView(entry: entry)
        } else {
            content.widgetURL(openURL)
        }
    }

    private var content: some View {
        let all = entry.schedule?.today(at: entry.date) ?? []
        let firstLeft = all.firstIndex { $0.end > entry.date } ?? all.count
        let left = all.count - firstLeft

        return VStack(alignment: .leading, spacing: 8) {
            header(left: left).layoutPriority(1)
            if left == 0 {
                Spacer(minLength: 0)
                doneBody.frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else {
                ViewThatFits(in: .vertical) {
                    ForEach(Self.rowCounts, id: \.self) { rows(all, firstLeft: firstLeft, count: $0) }
                }
            }
        }
    }

    /// `count` rows from the first meeting still to finish, backed up to fill them with earlier ones,
    /// and how many more there are after.
    private func rows(_ all: [WidgetMeeting], firstLeft: Int, count: Int) -> some View {
        let start = max(0, min(firstLeft, all.count - count))
        let visible = Array(all[start..<min(all.count, start + count)])
        let more = all.count - start - visible.count
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(visible, id: \.id) { AgendaRow(meeting: $0, date: entry.date) }
            Spacer(minLength: 0)
            if more > 0 {
                Text("+\(more) more today").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private func header(left: Int) -> some View {
        HStack(spacing: 8) {
            if let seg = entry.segment {
                GooglyMascot(pose: seg.pose, height: 22, animated: false).foregroundStyle(.white)
            } else {
                GooglyIcon(mood: entry.mood, height: 18).foregroundStyle(iconTint(entry.live ?? entry.next))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.headline).foregroundStyle(.white).lineLimit(1)
                if let seg = entry.segment {
                    Text(seg.title).font(.caption2.weight(.semibold)).foregroundStyle(seg.pose.propColor).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if left > 0 {
                Text(left == 1 ? "1 left" : "\(left) left").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    @ViewBuilder private var doneBody: some View {
        VStack(spacing: 10) {
            GooglyMascot(pose: entry.segment?.pose ?? .wave, height: 90, animated: false).foregroundStyle(.white)
            DoneText(unknown: entry.unknown).font(.headline).foregroundStyle(.white)
            if let first = entry.tomorrow {
                Link(destination: first.detailsURL) {
                    Text("First tomorrow: \(time(first.start)) · \(first.title)")
                        .font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
            }
        }
    }
}

/// One meeting in the agenda: tapping it opens the meeting in the app.
private struct AgendaRow: View {
    let meeting: WidgetMeeting
    let date: Date

    var body: some View {
        let live = meeting.start <= date && date < meeting.end
        let past = meeting.end <= date
        Link(destination: meeting.detailsURL) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(meeting.tint).frame(width: 4)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(meeting.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                        if live {
                            Text("NOW").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(meeting.tint.opacity(0.45), in: Capsule())
                        }
                    }
                    Text("\(time(meeting.start)) – \(time(meeting.end))")
                        .font(.caption2).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 4)
                AttachmentBadges(attachments: meeting.attachments ?? [], tint: meeting.tint)
            }
            .frame(height: 36)
            .opacity(past ? 0.45 : 1)
        }
    }
}

// MARK: - Meeting Prep

/// The meeting the prep widget is about, and how to label it.
private struct PrepTarget {
    var meeting: WidgetMeeting
    var label: String
    /// Counts down to this; nil shows the start time instead (tomorrow's first meeting).
    var countdown: Date?

    init?(_ entry: DayEntry) {
        if let live = entry.live {
            (meeting, label, countdown) = (live, "NOW · ENDS IN", live.end)
        } else if let next = entry.next {
            (meeting, label, countdown) = (next, "NEXT IN", next.start)
        } else if let first = entry.tomorrow {
            (meeting, label, countdown) = (first, "FIRST TOMORROW", nil)
        } else {
            return nil
        }
    }
}

struct MeetingPrepView: View {
    let entry: DayEntry
    @Environment(\.widgetFamily) private var family

    private var large: Bool { family == .systemLarge }

    var body: some View {
        if entry.offDuty {
            OffDutyView(entry: entry, compact: !large)
        } else if let seg = entry.segment {
            momentBody(seg, upNext: PrepTarget(entry)?.meeting)
                .widgetURL(PrepTarget(entry)?.meeting.detailsURL ?? openURL)
        } else if let target = PrepTarget(entry) {
            meetingBody(target).widgetURL(target.meeting.detailsURL)
        } else {
            HStack(spacing: 14) {
                GooglyMascot(pose: .wave, height: large ? 90 : 60, animated: false).foregroundStyle(.white)
                DoneText(unknown: entry.unknown).font(.title3.weight(.semibold)).foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .widgetURL(openURL)
        }
    }

    private func headline(_ target: PrepTarget) -> some View {
        let m = target.meeting
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                GooglyIcon(mood: target.countdown == nil ? .calm : entry.mood, height: 16).foregroundStyle(iconTint(m))
                Text(target.label).font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            Group {
                if let to = target.countdown { CountdownText(target: to) } else { Text(m.start, style: .time) }
            }
            .font(.system(size: large ? 34 : 28, weight: .semibold, design: .rounded)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.6)
            .foregroundStyle(.white)
            Text(m.title).font(.headline).foregroundStyle(.white).lineLimit(large ? 2 : 1)
            Text("\(time(m.start)) – \(time(m.end))").font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
        }
    }

    @ViewBuilder private func meetingBody(_ target: PrepTarget) -> some View {
        let m = target.meeting
        if large {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 3).fill(m.tint).frame(width: 6)
                    headline(target)
                    Spacer(minLength: 4)
                    if m.hasLink, target.countdown != nil { JoinButton(meeting: m) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
                // A long title or large text leaves less room: fewer attachments, then no "Then …".
                let then = thenMeeting(after: m)
                ViewThatFits(in: .vertical) {
                    attached(m, limit: 5, then: then)
                    attached(m, limit: 4, then: then)
                    attached(m, limit: 3, then: then)
                    attached(m, limit: 3, then: nil)
                    attached(m, limit: 2, then: nil)
                    attached(m, limit: 1, then: nil)
                }
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                RoundedRectangle(cornerRadius: 3).fill(m.tint).frame(width: 6)
                headline(target)
                Spacer(minLength: 4)
                AttachmentList(attachments: m.attachments ?? [], tint: m.tint, limit: 3)
                    .frame(maxWidth: 140, alignment: .leading)
            }
        }
    }

    private func attached(_ m: WidgetMeeting, limit: Int, then: WidgetMeeting?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider().overlay(.white.opacity(0.15))
            Text("ATTACHED").font(.caption2.weight(.heavy)).kerning(1.2).foregroundStyle(m.tint)
            AttachmentList(attachments: m.attachments ?? [], tint: m.tint, limit: limit, large: true)
            Spacer(minLength: 0)
            if let then {
                Text("Then \(then.title) at \(time(then.start))").font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
        }
    }

    /// Focus time, a break, before or after work, with the meeting coming up after it.
    @ViewBuilder private func momentBody(_ seg: WidgetSegment, upNext: WidgetMeeting?) -> some View {
        let moment = HStack(spacing: 14) {
            GooglyMascot(pose: seg.pose, height: large ? 70 : 56, animated: false).foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 2) {
                Text(seg.title).font(.headline).foregroundStyle(.white).lineLimit(1)
                if seg.countsDown {
                    CountdownText(target: seg.end)
                        .font(.system(size: large ? 30 : 24, weight: .semibold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .foregroundStyle(seg.pose.propColor)
                }
                Text(seg.detail).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(large ? 2 : 1)
            }
            Spacer(minLength: 0)
        }
        if large {
            VStack(alignment: .leading, spacing: 12) {
                moment.layoutPriority(1)
                if let m = upNext {
                    ViewThatFits(in: .vertical) {
                        ForEach([4, 3, 2, 1], id: \.self) { limit in
                            VStack(alignment: .leading, spacing: 12) {
                                Divider().overlay(.white.opacity(0.15))
                                upNextLine(m)
                                AttachmentList(attachments: m.attachments ?? [], tint: m.tint, limit: limit, large: true)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                moment
                if let m = upNext {
                    HStack(spacing: 8) {
                        upNextLine(m)
                        Spacer(minLength: 4)
                        AttachmentBadges(attachments: m.attachments ?? [], tint: m.tint)
                    }
                }
            }
        }
    }

    private func upNextLine(_ m: WidgetMeeting) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(m.tint).frame(width: 4, height: 14)
            Text(Calendar.current.isDate(m.start, inSameDayAs: entry.date) ? "UP NEXT · \(time(m.start))" : "TOMORROW · \(time(m.start))")
                .font(.caption2.weight(.heavy)).foregroundStyle(.white.opacity(0.6))
            Text(m.title).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
        }
    }

    private func thenMeeting(after m: WidgetMeeting) -> WidgetMeeting? {
        entry.schedule?.following(m).flatMap { $0.start > entry.date ? $0 : nil }
    }
}

private struct JoinButton: View {
    let meeting: WidgetMeeting

    var body: some View {
        Link(destination: meeting.joinURL) {
            VStack(spacing: 2) {
                Image(systemName: "video.fill").font(.title3)
                Text("Join").font(.caption.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(meeting.tint, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}
