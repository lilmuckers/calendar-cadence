import Foundation

/// How a phone looks for its paired Mac, as a sequence of timed phases:
///
/// 1. `nearby`: Bonjour with peer-to-peer allowed, so the two find each other directly, as AirDrop does;
/// 2. `addresses`: the Mac's saved addresses on the network, one at a time;
/// 3. `bluetooth`: the last resort.
///
/// That's one cycle. After `cycles` of them without the Mac, the search rests for `restFor` and
/// then starts again (or sooner, when asked to). Once a channel connects, the search stops and the
/// phone stays on it; if it goes, the search starts again from the top.
///
/// Pure value type: the caller tells it what's usable, feeds it events and the time, follows
/// `phase`, and calls `advance(now:)` when `until` passes (or a phase's attempts run out early).
public struct LinkSearch: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case idle
        case nearby
        case addresses
        case bluetooth
        /// A few cycles failed: waiting until `until` before trying again.
        case resting
        case connected(CompanionTransportKind)
    }

    /// Bonjour alone, before the saved addresses are dialled (it keeps running after).
    public static let nearbyFor: TimeInterval = 4
    /// Each saved address's dial.
    public static let perAddress: TimeInterval = 5
    /// Scanning for, connecting to and opening a channel with the Mac over Bluetooth.
    public static let bluetoothFor: TimeInterval = 20
    public static let cycles = 3
    public static let restFor: TimeInterval = 30

    public private(set) var phase: Phase = .idle
    /// Which cycle of this round (1...`cycles`); 0 when not searching.
    public private(set) var cycle = 0
    /// When the current phase ends by itself.
    public private(set) var until: Date?

    /// What can be tried, read as each phase starts: phases with nothing to try are skipped.
    public var addressCount = 0
    /// False when Local Network access is denied: Bonjour and the saved addresses can't work.
    public var networkUsable = true
    /// Bluetooth is allowed (the user's setting), permitted and powered on.
    public var bluetoothUsable = false

    public init() {}

    public var isSearching: Bool { [.nearby, .addresses, .bluetooth].contains(phase) }

    // MARK: Events

    /// Start a fresh round from the top: the link was opened, the app came back, or "Try again".
    public mutating func start(now: Date) {
        cycle = 1
        enter(.nearby, now)
    }

    public mutating func stop() {
        phase = .idle
        cycle = 0
        until = nil
    }

    /// Move on to the next phase: the current one's time is up, or everything it had to try failed.
    public mutating func advance(now: Date) {
        switch phase {
        case .nearby: enter(.addresses, now)
        case .addresses: enter(.bluetooth, now)
        case .bluetooth: endCycle(now)
        case .resting: start(now: now)
        case .idle, .connected: break
        }
    }

    /// Stop trying for `duration` (the Mac refused this phone's version: no use asking every few seconds).
    public mutating func rest(now: Date, for duration: TimeInterval = restFor) {
        phase = .resting
        cycle = 0
        until = now.addingTimeInterval(duration)
    }

    /// The Mac welcomed a channel over `kind`. The network wins over Bluetooth, never the reverse.
    public mutating func connected(_ kind: CompanionTransportKind) {
        guard phase != .idle, phase != .connected(.network) else { return }
        phase = .connected(kind)
        cycle = 0
        until = nil
    }

    /// The channel over `kind` went. `remaining`: another channel that's still up (briefly, while
    /// moving between them), which the link stays on; otherwise the search starts again from the top.
    public mutating func disconnected(_ kind: CompanionTransportKind, remaining: CompanionTransportKind? = nil, now: Date) {
        guard phase == .connected(kind) else { return }
        if let remaining {
            phase = .connected(remaining)
        } else {
            start(now: now)
        }
    }

    // MARK: Phases

    private mutating func enter(_ next: Phase, _ now: Date) {
        switch next {
        case .nearby where !networkUsable:
            return enter(.bluetooth, now)
        case .addresses where !networkUsable || addressCount == 0:
            return enter(.bluetooth, now)
        case .bluetooth where !bluetoothUsable:
            return endCycle(now)
        default:
            break
        }
        phase = next
        switch next {
        case .nearby: until = now.addingTimeInterval(Self.nearbyFor)
        // A second over, so the last dial's own timeout ends it first.
        case .addresses: until = now.addingTimeInterval(Self.perAddress * Double(addressCount) + 1)
        case .bluetooth: until = now.addingTimeInterval(Self.bluetoothFor)
        default: until = nil
        }
    }

    private mutating func endCycle(_ now: Date) {
        if cycle >= Self.cycles {
            rest(now: now)
        } else {
            cycle += 1
            enter(.nearby, now)
        }
    }
}
