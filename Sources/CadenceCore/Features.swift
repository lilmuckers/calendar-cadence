import Foundation

/// The optional parts of Cadence beyond the essentials (calendars, the agenda, alerts and reminders).
/// Each can be turned off, which also hides its Settings tab, so someone who only wants the basics
/// sees only the basics (#142).
public enum CadenceFeature: String, CaseIterable, Codable, Identifiable, Sendable {
    case workingHours, runningLate, iPhone, browserProfiles, assistants

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .workingHours: "Working hours & breaks"
        case .runningLate: "Running-late messages"
        case .iPhone: "iPhone companion"
        case .browserProfiles: "Browser profiles"
        case .assistants: "AI assistants"
        }
    }

    public var detail: String {
        switch self {
        case .workingHours: "Focus time, breaks kept clear, a nudge when work ends."
        case .runningLate: "Tell the organiser you're late in one click, by email, Slack or Teams."
        case .iPhone: "Alerts, a desk clock and the Lock Screen on your iPhone."
        case .browserProfiles: "Open each meeting in the right Chrome, Edge or Firefox profile."
        case .assistants: "Let Claude and other AI assistants see your calendar and add notes."
        }
    }

    public var symbol: String {
        switch self {
        case .workingHours: "briefcase"
        case .runningLate: "paperplane"
        case .iPhone: "iphone"
        case .browserProfiles: "globe"
        case .assistants: "sparkles"
        }
    }
}

/// A starting point for which optional features are on.
public enum FeatureLevel: String, CaseIterable, Identifiable, Sendable {
    /// Calendars, the agenda and alerts only.
    case essentials
    /// Every feature.
    case everything

    public var id: String { rawValue }

    public var features: Set<CadenceFeature> {
        switch self {
        case .essentials: []
        case .everything: Set(CadenceFeature.allCases)
        }
    }

    /// The level these features match exactly, or nil for a mix.
    public static func matching(_ on: Set<CadenceFeature>) -> FeatureLevel? {
        allCases.first { $0.features == on }
    }
}
