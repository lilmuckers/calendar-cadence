import AppKit
import CadenceCore
import Observation
import SwiftUI

/// The panel behind the drawer: never activates Cadence, but takes keystrokes while open (log entries).
final class DrawerPanel: NSPanel {
    var acceptsKey = false

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 160, height: 34),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = Self.allSpaces
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = false
    }

    static let allSpaces: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

    override var canBecomeKey: Bool { acceptsKey }
    override var canBecomeMain: Bool { false }

    /// The controller is the only thing that sizes the drawer, and never past its screen. A frame
    /// bigger than every screen comes from a runaway layout pass (#162), so it's refused.
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        let limit = NSScreen.screens.reduce(NSSize.zero) {
            NSSize(width: max($0.width, $1.frame.width), height: max($0.height, $1.frame.height))
        }
        if !NSScreen.screens.isEmpty, frameRect.width > limit.width || frameRect.height > limit.height { return }
        super.setFrame(frameRect, display: flag)
    }
}

@MainActor
@Observable
final class DrawerModel {
    enum Mode { case live, review }
    var expanded = false
    var meetingID: String?
    /// Review shows the notes rendered (the meeting has ended); live has the editor.
    var mode: Mode = .live
}

/// A small "Notes" button at the bottom of the screen during a meeting with enrichments; click it and
/// it slides up into a drawer with the notes, links, checklists, bingo card…
@MainActor
final class EnrichmentDrawerController {
    static let handleSize = NSSize(width: 170, height: 34)
    private let panel = DrawerPanel()
    private let state: AppState
    private let model = DrawerModel()
    /// Opened by hand (menu, countdown panel) for a meeting that isn't the automatic one.
    private var pinnedMeetingID: String?
    private var autoOpened: Set<String> = []

    init(state: AppState) {
        self.state = state
        let view = EnrichmentDrawerView(model: model,
                                        toggle: { [weak self] in self?.setExpanded(!(self?.model.expanded ?? false)) },
                                        close: { [weak self] in self?.dismiss() })
            .environment(state)
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.autoresizingMask = [.width, .height]
        // The hosting view sits inside a plain container rather than being the content view: as the
        // content view, SwiftUI resizes the window itself after each layout of an animated change
        // (NSHostingView.updateAnimatedWindowSize), and with the drawer's springs and the notes
        // split that could feed back into an endless Update Constraints loop that AppKit ends by
        // aborting (#162). The controller alone sets the panel's frame.
        let container = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        host.frame = container.bounds
        container.addSubview(host)
        panel.contentView = container
        // The panel asks to be on every Space, but macOS can still leave it pinned to one: shown
        // (or made key) on another app's full-screen Space, it can stay stuck to that Space and
        // vanish from every desktop. If it's missing from the Space we land on, put it back.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rejoinActiveSpace() }
        }
    }

    private func rejoinActiveSpace() {
        guard panel.isVisible, !panel.isOnActiveSpace else { return }
        // Ordering out and back in from here re-homes it; re-ordering in place doesn't free it
        // from the full-screen Space.
        panel.orderOut(nil)
        panel.collectionBehavior = DrawerPanel.allSpaces
        panel.orderFrontRegardless()
        if model.expanded { panel.makeKey() }
    }

    /// Opens the drawer for a meeting (from the menu bar or countdown panel).
    func show(_ meeting: Meeting) {
        pinnedMeetingID = meeting.id
        model.mode = meeting.end <= state.now ? .review : .live
        update()
        setExpanded(true)
    }

    /// Opens the drawer on a meeting's notes: to edit while it's on or coming up, to review after it ends.
    func showNotes(_ meeting: Meeting) { show(meeting) }

    /// What the drawer is for when nobody picked a meeting: a live meeting with attachments or notes
    /// switched on (latest started), else one starting within five minutes.
    private func autoFocus() -> Meeting? {
        let options = [state.prefs.showEnrichmentDrawer ? state.enrichmentFocus() : nil, state.notesFocus()].compactMap { $0 }
        let live = options.filter { $0.isInProgress(at: state.now) }
        return live.max { $0.start < $1.start } ?? options.min { $0.start < $1.start }
    }

    /// A hand-opened meeting stays while it's on; one opened to review its notes stays after it ends.
    private func keepsPinned(_ m: Meeting) -> Bool {
        let hasContent = !state.enrichments(for: m).isEmpty || state.notesEnabled(for: m) || state.hasNotes(m)
        return hasContent && (m.end > state.now || model.mode == .review)
    }

    func update() {
        var meeting = autoFocus()
        if let pinned = pinnedMeetingID {
            if let m = state.meeting(id: pinned), keepsPinned(m) { meeting = m } else { pinnedMeetingID = nil }
        }
        if pinnedMeetingID == nil, let meeting { model.mode = meeting.end <= state.now ? .review : .live }
        guard let meeting else {
            if panel.isVisible { hide() }
            model.meetingID = nil
            return
        }
        let changed = model.meetingID != meeting.id
        model.meetingID = meeting.id
        if changed && model.expanded { setExpanded(false, animated: false) }
        if !panel.isVisible {
            panel.setFrame(frame(expanded: model.expanded), display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.25; panel.animator().alphaValue = 1 }
        }
        if state.prefs.enrichmentDrawerAutoOpen, meeting.isInProgress(at: state.now), !autoOpened.contains(meeting.id) {
            autoOpened.insert(meeting.id)
            setExpanded(true)
        }
    }

    private func hide() {
        panel.acceptsKey = false
        model.expanded = false
        panel.orderOut(nil)
    }

    /// The close button: collapse, and forget a hand-opened meeting.
    private func dismiss() {
        pinnedMeetingID = nil
        setExpanded(false)
        update()
    }

    private func setExpanded(_ expanded: Bool, animated: Bool = true) {
        guard model.meetingID != nil else { return }
        panel.acceptsKey = expanded
        let target = frame(expanded: expanded)
        if expanded {
            // Grow the window first, then let the content spring in.
            panel.setFrame(target, display: true, animate: false)
            withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) { model.expanded = true }
            panel.makeKey()
        } else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { model.expanded = false }
            panel.resignKey()
            let shrink = { [weak self] in
                guard let self, !self.model.expanded else { return }
                self.panel.setFrame(self.frame(expanded: false), display: true)
            }
            if animated { DispatchQueue.main.asyncAfter(deadline: .now() + 0.33, execute: shrink) } else { shrink() }
        }
    }

    /// Bottom-centre of the screen with the mouse (else the main one).
    private func frame(expanded: Bool) -> NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens.first
        let v = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = expanded
            ? NSSize(width: min(560, v.width - 40), height: min(640, v.height * 0.7))
            : Self.handleSize
        return NSRect(x: v.midX - size.width / 2, y: v.minY + 8, width: size.width, height: size.height)
    }
}

/// Handle when collapsed; the whole drawer when open. The window is sized to the drawer while it
/// animates, so the content slides up from the handle's spot at the bottom.
struct EnrichmentDrawerView: View {
    @Environment(AppState.self) private var state
    let model: DrawerModel
    let toggle: () -> Void
    let close: () -> Void

    var body: some View {
        let meeting = model.meetingID.flatMap(state.meeting(id:))
        ZStack(alignment: .bottom) {
            if let meeting {
                if model.expanded {
                    drawer(meeting)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    handle(meeting)
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .environment(\.colorScheme, .dark)
    }

    /// "Notes" for notes alone, the title of a single attachment, else "Notes · N".
    private func label(_ m: Meeting) -> String {
        let attached = state.enrichments(for: m)
        let notes = state.notesEnabled(for: m) || state.hasNotes(m)
        if attached.isEmpty { return "Notes" }
        if attached.count == 1 && !notes { return attached[0].title }
        return "Notes · \(attached.count)"
    }

    private func handle(_ m: Meeting) -> some View {
        Button(action: toggle) {
            HStack(spacing: 7) {
                Circle().fill(m.tint).frame(width: 8, height: 8)
                Text(label(m))
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.6))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: EnrichmentDrawerController.handleSize.height)
            .background(VisualEffect().clipShape(Capsule()))
            .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Show the notes for \(m.title)")
    }

    private func drawer(_ m: Meeting) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let live = m.isInProgress(at: state.clock.now)
        let ended = m.end <= state.clock.now
        let attached = state.enrichments(for: m)
        let notes = state.notesEnabled(for: m) || state.hasNotes(m) || model.mode == .review
        return VStack(alignment: .leading, spacing: 12) {
            Button(action: toggle) {
                Capsule().fill(.white.opacity(0.3)).frame(width: 40, height: 5).frame(maxWidth: .infinity).padding(.top, 2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ended ? "ENDED \(Theme.time(m.end))"
                         : live ? "ENDS IN \(CountdownFormatter.clock(m.end.timeIntervalSince(state.clock.now)))"
                              : "STARTS IN \(CountdownFormatter.clock(m.start.timeIntervalSince(state.clock.now)))")
                        .font(.system(size: 10, weight: .heavy).monospacedDigit()).kerning(1.2)
                        .foregroundStyle(m.tint)
                    Text(m.title).font(.system(size: 17, weight: .bold, design: .rounded)).lineLimit(1)
                }
                Spacer()
                if m.joinLink != nil && !live && !ended { JoinButton(meeting: m) }
                Button(action: close) {
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                        .frame(width: 26, height: 26).background(Circle().fill(.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .help("Close (Esc)")
            }
            let panel = EnrichmentPanel(meeting: m, enrichments: attached, state: { state.enrichmentState($0, m) },
                                        now: state.clock.now) { action in
                state.applyEnrichment(action, meetingID: m.id)
            }
            let notesSection = NotesSection(meeting: m, review: model.mode == .review || ended, onEscape: toggle)
            if !attached.isEmpty && notes {
                DrawerSplit(top: panel, bottom: notesSection)
            } else if !attached.isEmpty {
                panel.frame(maxHeight: .infinity, alignment: .top)
            } else if notes {
                notesSection.frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(16)
        .foregroundStyle(.white)
        .opensLinks(for: m, state: state)
        .background(VisualEffect().clipShape(shape))
        .background(shape.fill(LinearGradient(colors: [m.tint.opacity(0.25), .clear], startPoint: .top, endPoint: .center)))
        .overlay(shape.strokeBorder(.white.opacity(0.12)))
        .clipShape(shape)
        .onExitCommand(perform: toggle)
    }
}

/// Attachments above, notes below, with a divider to drag between them. The notes' height is
/// remembered (Preferences.drawerNotesHeight); while dragging it's kept in view state, and saved on release.
private struct DrawerSplit<Top: View, Bottom: View>: View {
    @Environment(AppState.self) private var state
    let top: Top
    let bottom: Bottom
    @State private var dragStart: Double?
    @State private var dragging: Double?

    static var minNotes: Double { 90 }
    static var minTop: Double { 110 }
    static var handle: CGFloat { 14 }

    var body: some View {
        GeometryReader { geo in
            let total = Double(geo.size.height - Self.handle)
            let height = clamp(dragging ?? state.prefs.drawerNotesHeight, total: total)
            VStack(spacing: 0) {
                top.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                divider(total: total, current: height)
                bottom.frame(height: height, alignment: .top)
            }
        }
    }

    private func clamp(_ h: Double, total: Double) -> Double {
        min(max(Self.minNotes, h), max(Self.minNotes, total - Self.minTop))
    }

    private func divider(total: Double, current: Double) -> some View {
        Capsule().fill(.white.opacity(dragging == nil ? 0.22 : 0.45)).frame(width: 36, height: 4)
            .frame(maxWidth: .infinity)
            .frame(height: Self.handle)
            .contentShape(Rectangle())
            .onHover { inside in if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() } }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { g in
                        let start = dragStart ?? current
                        dragStart = start
                        // Dragging up (negative y) makes the notes taller.
                        dragging = clamp(start - Double(g.translation.height), total: total)
                    }
                    .onEnded { _ in
                        if let dragging { state.prefs.drawerNotesHeight = dragging.rounded() }
                        dragging = nil
                        dragStart = nil
                    }
            )
            .help("Drag to resize the notes")
            .accessibilityLabel("Resize notes")
    }
}
