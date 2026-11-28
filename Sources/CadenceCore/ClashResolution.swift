import Foundation

/// What happens to the meetings you didn't pick when you settle a clash: Cadence just stops alerting
/// for them, or it also declines them with a short note to the organizer.
public enum ClashResolution {
    /// Suggested notes for a decline, the first being the default.
    public static let notes = [
        "Sorry, I need to attend another meeting.",
        "Sorry, I'm double-booked at this time. I'll catch up afterwards.",
        "Sorry, something more urgent clashes with this. Could we find another time?",
        "Sorry, I can't make this one.",
    ]

    /// The longest note sent. Graph and Google accept more, but a decline comment is meant to be brief.
    public static let maxNoteLength = 500

    /// The meetings left over once `chosen` is kept: every other real meeting in the clash (not a break).
    /// "all" or nil keeps everything, so nothing is left over.
    public static func others(in clash: Clash, keeping chosen: String?) -> [Meeting] {
        others(in: clash.meetings, keeping: chosen)
    }

    /// The same, for a clash's meetings as the phone gets them.
    public static func others(in meetings: [Meeting], keeping chosen: String?) -> [Meeting] {
        guard let chosen, chosen != "all", meetings.contains(where: { $0.id == chosen }) else { return [] }
        return meetings.filter { $0.id != chosen && !$0.isBreak }
    }

    /// Whether `meeting` is one you could decline: an invitation from someone else that isn't cancelled,
    /// over, or already declined. Meetings you organise can't be declined, only cancelled.
    public static func isDeclinable(_ meeting: Meeting, now: Date) -> Bool {
        guard !meeting.isBreak, !meeting.isCanceled, meeting.end > now, meeting.participation != .declined else { return false }
        if let me = meeting.attendees.first(where: \.isSelf)?.email?.lowercased(),
           let organizer = meeting.organizerEmail?.lowercased(), me == organizer { return false }
        return true
    }

    /// The note as it will be sent: trimmed and capped. nil when there's nothing to say.
    public static func cleanNote(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxNoteLength))
    }

    /// How sending a decline turned out for one meeting.
    public enum Outcome: Equatable, Sendable {
        case sending
        case sent
        case failed(String)
    }

    /// The meetings still worth sending to: picked, and not already declined in an earlier try.
    /// A retry after a partial failure only goes to the ones that didn't get through.
    public static func pending(_ picked: [String], outcomes: [String: Outcome]) -> [String] {
        picked.filter { id in
            switch outcomes[id] {
            case .sent?, .sending?: false
            default: true
            }
        }
    }
}
