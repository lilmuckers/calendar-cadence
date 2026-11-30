import Foundation

/// What the phone shows while no Mac is connected: the Mac's last snapshot merged with the phone's
/// own calendars, without letting stale data bring back meetings that have gone (#111).
public enum OfflineAgenda {
    /// Saved snapshots more than this much older than the newest are left out: a Mac that has been
    /// asleep for days shouldn't bring back its old agenda.
    public static let staleSnapshotGap: TimeInterval = 6 * 3600

    /// Of `generated` (each saved Mac snapshot's time), the indices worth using.
    public static func freshSnapshots(_ generated: [Date]) -> [Int] {
        guard let newest = generated.max() else { return [] }
        return generated.indices.filter { newest.timeIntervalSince(generated[$0]) <= staleSnapshotGap }
    }

    /// Merges the Mac's meetings with the phone's own.
    ///
    /// When the phone's own copy is older than the Mac's (`ownDate < macDate`, usual after a
    /// stretch connected, when the phone doesn't refetch), a phone calendar that the Mac also shows
    /// (some of its meetings match the Mac's) trusts the Mac: its meetings the Mac no longer has were
    /// cancelled or moved since, so they're dropped. Calendars only on the phone are kept as they are,
    /// as are meetings past what the snapshot covers (its day and the next).
    public static func merge(mac: [Meeting], macDate: Date, own: [Meeting], ownDate: Date?,
                             calendar: Calendar = .current) -> [Meeting] {
        guard !mac.isEmpty else { return own }
        guard !own.isEmpty else { return mac }
        var kept = own
        if (ownDate ?? .distantPast) < macDate {
            let covered = Set(own.filter { o in mac.contains { MeetingDeduplicator.isSameMeeting($0, o) } }.map(\.calendar.id))
            let dayStart = calendar.startOfDay(for: macDate)
            let coverageEnd = calendar.date(byAdding: .day, value: 2, to: dayStart) ?? dayStart.addingTimeInterval(172_800)
            kept = own.filter { o in
                guard covered.contains(o.calendar.id), o.start < coverageEnd, o.end > dayStart else { return true }
                return mac.contains { MeetingDeduplicator.isSameMeeting($0, o) }
            }
        }
        return MeetingDeduplicator.dedupe((mac + kept).sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) })
    }
}
