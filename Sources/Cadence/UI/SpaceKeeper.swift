import AppKit

/// Keeps Cadence's "every Space" windows (countdown panel, notes drawer, banners, alert cards,
/// media HUD, takeover) on every Space.
///
/// They all ask for `.canJoinAllSpaces`, but macOS can still leave one attached to a single Space:
/// ordered in (or made key) while another app's full-screen Space is active, it can stay stuck
/// there and vanish from every desktop. So on each Space change, any of them that's showing but
/// missing from the Space we landed on is ordered out and back in from here, which re-homes it.
/// Re-ordering it in place doesn't free it from the full-screen Space.
@MainActor
enum SpaceKeeper {
    private static var observer: NSObjectProtocol?

    static func start() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { rejoinActiveSpace() }
        }
    }

    static func rejoinActiveSpace() {
        let stuck = NSApp.windows.filter {
            $0.isVisible && !$0.isOnActiveSpace && $0.collectionBehavior.contains(.canJoinAllSpaces)
        }
        for window in stuck {
            let wasKey = window.isKeyWindow
            let behavior = window.collectionBehavior
            window.orderOut(nil)
            window.collectionBehavior = behavior
            window.orderFrontRegardless()
            if wasKey { window.makeKey() }
        }
    }
}
