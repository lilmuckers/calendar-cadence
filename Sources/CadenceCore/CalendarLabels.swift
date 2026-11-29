import Foundation

/// A short local name for a kind of calendar ("Work", "Personal"…), shown on meetings in the menu.
/// Kept on this Mac, so it works whatever the source calls the calendar.
public struct CalendarLabel: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var color: RGBAColor

    public init(id: String = UUID().uuidString, name: String, color: RGBAColor) {
        self.id = id
        self.name = name
        self.color = color
    }
}

/// The user's labels and which calendar wears which.
public struct CalendarLabelSettings: Codable, Hashable, Sendable {
    public var labels: [CalendarLabel] = Self.defaultLabels
    /// Calendar id → label id. A calendar with no entry has no label.
    public var assignments: [String: String] = [:]
    /// Calendars Cadence has already suggested a label for (or the user labelled), so a label the
    /// user removes stays removed instead of being suggested again on the next refresh.
    public var seenCalendarIDs: Set<String> = []

    public init() {}

    public static let work = "work"
    public static let personal = "personal"
    public static let family = "family"
    public static let health = "health"
    public static let sideProject = "side-project"

    public static let defaultLabels: [CalendarLabel] = [
        CalendarLabel(id: work, name: "Work", color: RGBAColor(red: 0.36, green: 0.52, blue: 1.0)),
        CalendarLabel(id: personal, name: "Personal", color: RGBAColor(red: 0.30, green: 0.78, blue: 0.48)),
        CalendarLabel(id: family, name: "Family", color: RGBAColor(red: 1.0, green: 0.62, blue: 0.24)),
        CalendarLabel(id: health, name: "Health", color: RGBAColor(red: 0.96, green: 0.38, blue: 0.48)),
        CalendarLabel(id: sideProject, name: "Side project", color: RGBAColor(red: 0.70, green: 0.48, blue: 1.0)),
    ]

    public func label(id: String?) -> CalendarLabel? {
        guard let id else { return nil }
        return labels.first { $0.id == id }
    }

    public func label(forCalendar calendarID: String) -> CalendarLabel? {
        label(id: assignments[calendarID])
    }

    public mutating func assign(_ labelID: String?, toCalendar calendarID: String) {
        seenCalendarIDs.insert(calendarID)
        if let labelID, labels.contains(where: { $0.id == labelID }) {
            assignments[calendarID] = labelID
        } else {
            assignments[calendarID] = nil
        }
    }

    /// Removes a label and unlabels the calendars that wore it.
    public mutating func remove(labelID: String) {
        labels.removeAll { $0.id == labelID }
        assignments = assignments.filter { $0.value != labelID }
    }

    /// Suggests a label once for each calendar not seen before. Returns whether anything changed.
    @discardableResult
    public mutating func suggest(for calendars: [CalendarInfo]) -> Bool {
        var changed = false
        for cal in calendars where !seenCalendarIDs.contains(cal.id) {
            seenCalendarIDs.insert(cal.id)
            changed = true
            if let id = Self.suggestedLabelID(for: cal), labels.contains(where: { $0.id == id }) {
                assignments[cal.id] = id
            }
        }
        return changed
    }

    /// A first guess from the calendar's name and account: words in the name win, then the
    /// account's email domain (a mail provider's means personal, anything else work), then the kind
    /// of source. Holidays, birthdays and subscribed feeds get nothing.
    public static func suggestedLabelID(for cal: CalendarInfo) -> String? {
        switch cal.kind {
        case .birthdays, .subscribed, .ics: return nil
        default: break
        }
        let name = cal.title.lowercased()
        if ["holiday", "birthday", "week number", "moon"].contains(where: name.contains) { return nil }
        if ["family", "kids", "school"].contains(where: name.contains) { return family }
        if ["health", "gym", "fitness", "doctor", "dentist", "physio", "medical", "workout"].contains(where: name.contains) { return health }
        if ["side project", "freelance", "volunteer", "club"].contains(where: name.contains) { return sideProject }
        if ["personal", "home", "private"].contains(where: name.contains) { return personal }
        if name.contains("work") || name.contains("office") { return work }

        if let domain = emailDomain(in: cal.title) ?? emailDomain(in: cal.sourceTitle) {
            return isMailProvider(domain) ? personal : work
        }
        switch cal.kind {
        case .iCloud: return personal
        case .microsoft, .exchange: return work
        default: return nil
        }
    }

    static func emailDomain(in text: String) -> String? {
        guard let at = text.lastIndex(of: "@") else { return nil }
        let domain = text[text.index(after: at)...]
            .prefix { !$0.isWhitespace && $0 != ")" && $0 != ">" }
            .lowercased()
        return domain.contains(".") ? domain : nil
    }

    static func isMailProvider(_ domain: String) -> Bool {
        let providers = ["gmail.com", "googlemail.com", "icloud.com", "me.com", "mac.com", "outlook.com", "hotmail.com",
                         "hotmail.co.uk", "live.com", "live.co.uk", "msn.com", "yahoo.com", "yahoo.co.uk", "ymail.com",
                         "aol.com", "proton.me", "protonmail.com", "pm.me", "fastmail.com", "gmx.com", "gmx.net", "hey.com"]
        return providers.contains(domain)
    }

    // Missing keys fall back to defaults, so adding a field later does not wipe saved labels.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CalendarLabelSettings()
        labels = try c.decodeIfPresent([CalendarLabel].self, forKey: .labels) ?? d.labels
        assignments = try c.decodeIfPresent([String: String].self, forKey: .assignments) ?? d.assignments
        seenCalendarIDs = try c.decodeIfPresent(Set<String>.self, forKey: .seenCalendarIDs) ?? d.seenCalendarIDs
    }
}
