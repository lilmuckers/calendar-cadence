import CadenceCore
import Foundation

/// What assistants attached to meetings, mirrored from the Macs (each keeps the real copy of its own).
/// With several Macs, a meeting's attachments come from every Mac that has it, each found through
/// that Mac's own copy of the meeting.
extension PhoneState {
    /// Each Mac's copy of `m` with that Mac's enrichments, highest priority first.
    private func enrichmentSources(_ m: Meeting) -> [(macID: String, meeting: Meeting, book: EnrichmentBook)] {
        agenda.copies(of: m).compactMap { copy in
            snapshots[copy.macID]?.enrichments.map { (copy.macID, copy.meeting, $0) }
        }
    }

    func enrichments(for m: Meeting) -> [Enrichment] {
        if Self.isSample(m) { return sampleBook.enrichments(for: m) }
        var seen = Set<String>()
        return enrichmentSources(m).flatMap { $0.book.enrichments(for: $0.meeting) }.filter { seen.insert($0.id).inserted }
    }

    func enrichmentState(_ e: Enrichment, _ m: Meeting) -> EnrichmentState {
        if Self.isSample(m) { return sampleBook.state(e.id, meetingID: m.id) }
        guard let source = enrichmentSources(m).first(where: { $0.book.enrichment(id: e.id) != nil }) else {
            return EnrichmentState(enrichmentID: e.id, meetingID: m.id, updated: .distantPast)
        }
        return source.book.state(e.id, meetingID: source.meeting.id)
    }

    /// Ticks and log entries go to the Mac, so they need the link to the Mac that owns the enrichment.
    /// The sample meetings' attachments live on the phone, so they can always be ticked.
    func canEditEnrichments(for m: Meeting) -> Bool { Self.isSample(m) || link.isConnected }

    private static func isSample(_ m: Meeting) -> Bool { m.calendar.id == SampleCalendar.calendarID }

    /// The meeting the desk's Notes button is for: a live one with attachments or notes (latest
    /// started), else the focused meeting if it has some.
    var deskEnrichmentMeeting: Meeting? {
        guard prefs.deskEnrichments else { return nil }
        let hasSome = { (m: Meeting) in !self.enrichments(for: m).isEmpty || self.hasNotes(m) }
        if let live = current.filter(hasSome).max(by: { $0.start < $1.start }) { return live }
        if let f = focus?.meeting, hasSome(f) { return f }
        return nil
    }

    /// Applied here straight away, then sent to the Mac that owns the enrichment (whose next snapshot
    /// confirms it), in that Mac's meeting id.
    func applyEnrichment(_ action: EnrichmentAction, meetingID: String) {
        if let m = meeting(id: meetingID), Self.isSample(m) {
            _ = sampleBook.apply(action, meetingID: m.id)
            return
        }
        guard link.isConnected, let m = meeting(id: meetingID),
              let source = enrichmentSources(m).first(where: { $0.book.enrichment(id: action.enrichmentID) != nil }),
              link.link(source.macID)?.isConnected == true else { return }
        updateSnapshotEnrichments(macID: source.macID) { $0.apply(action, meetingID: source.meeting.id) }
        link.send(.enrichmentAction(meetingID: source.meeting.id, action: action), to: source.macID)
    }
}
