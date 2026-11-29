import AppKit
import CadenceCore
import Observation
import SwiftUI

/// Which meeting the attachments window shows.
@MainActor
@Observable
final class AttachmentsModel {
    var selectedID: String?
    /// Bumped when the window is asked to show a meeting, so the sidebar scrolls to it.
    var revealToken = 0
}

/// Right-click a meeting → View Attachments: every meeting with something attached or notes written
/// (past ones too), grouped by day, and the selected one's attachments and notes. A plain window, since a menu-bar app has no
/// SwiftUI `openWindow` until its menu has been opened.
@MainActor
final class AttachmentsWindowController: NSObject, NSWindowDelegate {
    private let state: AppState
    private let model = AttachmentsModel()
    private var window: NSWindow?

    init(state: AppState) { self.state = state }

    /// Opens (or brings forward) the window on `meeting`, or on the next meeting with attachments.
    func show(_ meeting: Meeting?) {
        let list = state.attachedMeetings
        if let meeting {
            model.selectedID = meeting.id
        } else if model.selectedID == nil || !list.contains(where: { $0.id == model.selectedID }) {
            let now = state.now
            model.selectedID = (list.first { $0.end > now } ?? list.last)?.id
        }
        model.revealToken += 1

        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 620),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Attachments"
            window.isReleasedWhenClosed = false
            window.contentMinSize = NSSize(width: 640, height: 420)
            window.contentView = NSHostingView(rootView: AttachmentsView(model: model).environment(state))
            window.setFrameAutosaveName("Attachments")
            if !window.setFrameUsingName("Attachments") { window.center() }
            // A normal document-style window: its own Space in full screen, Mission Control, ⌘-Tab.
            window.collectionBehavior = [.managed, .participatesInCycle, .fullScreenPrimary]
            window.tabbingMode = .disallowed
            window.delegate = self
            self.window = window
        }
        // Cadence lives in the menu bar (no Dock icon), and an app like that can't give a window its
        // own full-screen Space or put it in ⌘-Tab. While this window is open, behave like a regular app.
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Back to living in the menu bar once the window's closed.
    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { NSApp.setActivationPolicy(.accessory) }
    }
}

struct AttachmentsView: View {
    @Environment(AppState.self) private var state
    @Bindable var model: AttachmentsModel

    var body: some View {
        let meetings = state.attachedMeetings
        let days = MeetingDay.group(meetings)
        NavigationSplitView {
            ScrollViewReader { proxy in
                List(selection: $model.selectedID) {
                    ForEach(days) { day in
                        Section(Self.dayTitle(day.day)) {
                            ForEach(day.meetings) { m in
                                AttachmentsRow(meeting: m, past: m.end < state.now).tag(m.id).id(m.id)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .onAppear { reveal(proxy) }
                .onChange(of: model.revealToken) { reveal(proxy) }
            }
            .navigationSplitViewColumnWidth(min: 240, ideal: 290, max: 400)
        } detail: {
            if let m = meetings.first(where: { $0.id == model.selectedID }) {
                AttachmentsDetail(meeting: m).id(m.id)
            } else {
                ContentUnavailableView("Nothing attached yet", systemImage: "paperclip",
                                       description: Text("Notes you write for a meeting, and anything an assistant attaches to it (links, a pre-read, a checklist), show up here."))
            }
        }
    }

    private func reveal(_ proxy: ScrollViewProxy) {
        guard let id = model.selectedID else { return }
        // After the list has laid out, or the jump lands short.
        DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
    }

    /// "Today", "Tomorrow", "Yesterday", "Thursday 20 November" (with the year when it isn't this one).
    static func dayTitle(_ day: Date, calendar: Calendar = .current, now: Date = Date()) -> String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInTomorrow(day) { return "Tomorrow" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        let style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        return calendar.isDate(day, equalTo: now, toGranularity: .year) ? day.formatted(style) : day.formatted(style.year())
    }
}

private struct AttachmentsRow: View {
    @Environment(AppState.self) private var state
    let meeting: Meeting
    let past: Bool

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(meeting.tint).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(meeting.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(Theme.range(meeting)).font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 4)
            if let prep = state.prep(for: meeting) { PrepMark(prep: prep, tint: meeting.tint, detailed: false) }
            if state.hasNotes(meeting) {
                Image(systemName: "note.text").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    .help("You wrote notes")
            }
            let count = state.enrichments(for: meeting).count
            if count > 0 {
                Label("\(count)", systemImage: "paperclip")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .opacity(past ? 0.7 : 1)
    }
}

private struct AttachmentsDetail: View {
    @Environment(AppState.self) private var state
    let meeting: Meeting

    var body: some View {
        let attached = state.enrichments(for: meeting)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(meeting.title)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .lineLimit(2)
                HStack(spacing: 8) {
                    Circle().fill(meeting.tint).frame(width: 8, height: 8)
                    Text(meeting.start.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    Text("·")
                    Text(Theme.range(meeting)).monospacedDigit()
                    Text("·")
                    Text(meeting.calendar.title)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            }
            if !attached.isEmpty {
                EnrichmentPanel(meeting: meeting, enrichments: attached, state: { state.enrichmentState($0, meeting) },
                                now: state.now, onAction: { state.applyEnrichment($0, meetingID: meeting.id) })
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).fill(Color(white: 0.12)))
            }
            if state.hasNotes(meeting) {
                // The user's own notes, rendered, with Edit (only when they wrote some). Shares the
                // height with the attachments.
                NotesSection(meeting: meeting, review: true, onEscape: {})
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 150, maxHeight: .infinity, alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).fill(Color(white: 0.12)))
                    .environment(\.colorScheme, .dark)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opensLinks(for: meeting, state: state)
    }
}
