import AppKit
import CoreGraphics

/// Notices when one of Cadence's "every Space" windows has stopped being on every Space.
///
/// A window with `.canJoinAllSpaces` can still end up tied by the window server to a fixed list of
/// Spaces (seen with the notes drawer: one desktop and one full-screen app's Space, nowhere else).
/// Once that happens nothing public frees it: re-setting the collection behaviour, ordering it out
/// and back in, changing its level or `.moveToActiveSpace` all leave it on that list, and
/// `isOnActiveSpace` still says true. A new window is on every Space again, so a watched window
/// found missing gets rebuilt by its owner.
///
/// Missing means: showing (visible, not faded out) but not among the windows on screen on the
/// Space we've just switched to.
@MainActor
enum SpaceKeeper {
    private struct Watch {
        let window: () -> NSWindow?
        let rebuild: () -> Void
    }

    private static var watches: [Watch] = []
    private static var observer: NSObjectProtocol?
    private static var pending: DispatchWorkItem?

    /// Rebuild `window()` with `rebuild` whenever it's found missing from the Space just switched to.
    static func watch(_ window: @escaping () -> NSWindow?, rebuild: @escaping () -> Void) {
        watches.append(Watch(window: window, rebuild: rebuild))
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { scheduleCheck() }
        }
    }

    /// The notification comes as the switch starts; check once the new Space has settled.
    private static func scheduleCheck() {
        pending?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { check() } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private static func check() {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let onScreen = Set(info.compactMap { $0[kCGWindowNumber as String] as? Int })
        for watch in watches {
            guard let window = watch.window(), window.isVisible, window.alphaValue > 0,
                  !onScreen.contains(window.windowNumber) else { continue }
            watch.rebuild()
        }
    }
}
