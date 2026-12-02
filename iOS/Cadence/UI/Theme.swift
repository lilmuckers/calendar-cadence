import CadenceCore
import SwiftUI

extension Color {
    init(_ c: RGBAColor) {
        self.init(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: c.alpha)
    }
}

extension Meeting {
    var tint: Color { Color(displayColor) }
}

enum Theme {
    static let spring = Animation.spring(response: 0.35, dampingFraction: 0.82)

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    static func range(_ m: Meeting) -> String {
        m.isAllDay ? "All day" : "\(time(m.start)) – \(time(m.end))"
    }

    /// "Zoom · 6 people", "Room 4", "Work"
    static func detail(_ m: Meeting) -> String {
        var parts: [String] = []
        if let service = m.joinLink?.service.displayName { parts.append(service) } else if let place = m.physicalLocation { parts.append(place) }
        if m.attendeeCount > 1 { parts.append("\(m.attendeeCount) people") }
        if parts.isEmpty { parts.append(m.calendar.title) }
        return parts.joined(separator: " · ")
    }
}

/// Small coloured row used in agendas.
struct MeetingRow: View {
    @Environment(PhoneState.self) private var state
    let meeting: Meeting
    var compact = false
    /// Tapping the title side of the row opens the meeting (its attachments and notes). The Notes and
    /// Join buttons keep their own taps.
    var onOpen: (() -> Void)?
    @State private var showNotes = false

    var body: some View {
        if meeting.participation == .declined {
            declinedRow
        } else {
            fullRow
        }
    }

    /// A declined meeting a calendar keeps on the agenda: one small greyed-out line (time, struck-through
    /// title, your note), no attendees or Join. Tap opens it in full; hold to accept after all.
    private var declinedRow: some View {
        let past = meeting.end <= state.now
        let note = MarkdownBlocks.firstLine(state.note(for: meeting)?.markdown)
        return Button { onOpen?() } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(meeting.tint, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    .frame(width: 4)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(meeting.isAllDay ? "All day" : Theme.time(meeting.start)).monospacedDigit()
                        Text(meeting.title).strikethrough().lineLimit(1)
                        Text("Declined").font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.white.opacity(0.1), in: Capsule())
                    }
                    .font(compact ? .caption : .subheadline)
                    if let note {
                        Text(note).font(.caption2).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(onOpen == nil)
        .opacity(past ? 0.35 : 0.6)
        .fixedSize(horizontal: false, vertical: true)
        .contextMenu {
            if !meeting.isCanceled, meeting.end > state.now, state.canRespond(meeting) {
                Button { Task { try? await state.respond(meeting, .accept) } } label: {
                    Label("Accept After All", systemImage: "checkmark")
                }
                Button { Task { try? await state.respond(meeting, .tentative) } } label: {
                    Label(RSVP.tentative.label, systemImage: "questionmark")
                }
            }
            if let onOpen {
                Button(action: onOpen) { Label("Show Details", systemImage: "info.circle") }
            }
        }
        .accessibilityLabel("Declined: \(meeting.title), \(Theme.range(meeting))")
    }

    private var fullRow: some View {
        let past = meeting.end <= state.now
        return HStack(spacing: 12) {
            if let onOpen {
                Button(action: onOpen) { summary }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows what's attached to this meeting")
            } else {
                summary
            }
            if state.hasNotes(meeting) {
                Button { showNotes = true } label: {
                    Image(systemName: "note.text")
                        .font(compact ? .callout : .body)
                        .foregroundStyle(meeting.tint)
                        .frame(width: compact ? 30 : 34, height: compact ? 30 : 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Notes for \(meeting.title)")
            }
            if meeting.joinLink != nil, meeting.end > state.now {
                Button { state.join(meeting) } label: {
                    Image(systemName: meeting.joinLink?.service.symbol ?? "video.fill")
                        .font(compact ? .callout : .body)
                        .frame(width: compact ? 34 : 40, height: compact ? 30 : 34)
                        .background(meeting.tint.opacity(0.25), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Join \(meeting.title)")
            }
        }
        .opacity(past ? 0.45 : 1)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(isPresented: $showNotes) { NotesSheet(meeting: meeting) }
    }

    /// Colour bar, title and time, filling the space up to the buttons.
    private var summary: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(meeting.tint).frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(meeting.title).font(compact ? .subheadline.weight(.semibold) : .headline).lineLimit(1)
                    if meeting.isInProgress(at: state.now) {
                        Text("NOW").font(.caption2.weight(.heavy)).padding(.horizontal, 5).padding(.vertical, 1)
                            .background(meeting.tint.opacity(0.3), in: Capsule())
                    }
                    if onOpen != nil, !state.enrichments(for: meeting).isEmpty {
                        Image(systemName: "paperclip").font(.caption.weight(.semibold)).foregroundStyle(meeting.tint)
                            .accessibilityLabel("Has attachments")
                    }
                }
                Text("\(Theme.range(meeting)) · \(Theme.detail(meeting))")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
        }
        .contentShape(Rectangle())
    }
}

/// Where Join goes right now, for labels.
struct ConnectionPill: View {
    @Environment(PhoneState.self) private var state

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).lineLimit(1)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(.white.opacity(0.08), in: Capsule())
    }

    private var color: Color {
        switch state.link.status {
        case .connected: .green
        case .connecting, .searching: .orange
        case .failed, .noLocalNetwork: .red
        case .off, .unpaired: .gray
        }
    }

    private var text: String {
        let mac = state.link.mac?.displayName ?? "Mac"
        let others = state.link.connected.count - 1
        switch state.link.status {
        case .connected:
            var macs = others > 0 ? "\(mac) +\(others)" : mac
            if state.link.connected.first?.transport == .bluetooth { macs += " · Bluetooth" }
            return state.displaying ? "\(macs) · quiet" : macs
        case .connecting: return "Connecting to \(mac)…"
        case .searching: return "Looking for \(mac)…"
        case .failed: return "\(mac) unavailable"
        case .noLocalNetwork: return "Local Network off"
        case .off: return mac
        case .unpaired: return "On this iPhone"
        }
    }
}
