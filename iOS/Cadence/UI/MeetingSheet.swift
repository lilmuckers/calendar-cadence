import CadenceCore
import SwiftUI

/// One meeting with everything attached to it: what an assistant added (ticking needs the Mac) and
/// the user's own notes. Opened from an agenda row and from the Agenda and Meeting Prep widgets.
struct MeetingSheet: View {
    @Environment(PhoneState.self) private var state
    @Environment(\.dismiss) private var dismiss
    let meeting: Meeting

    var body: some View {
        let attached = state.enrichments(for: meeting)
        let note = state.note(for: meeting)
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Theme.range(meeting)).font(.subheadline.weight(.semibold)).foregroundStyle(meeting.tint)
                    Text(Theme.detail(meeting)).font(.caption).foregroundStyle(.secondary)
                    if meeting.participation == .declined {
                        declinedBar
                    }
                    if !attached.isEmpty, !state.canEditEnrichments(for: meeting) {
                        Text("Connect to your Mac to tick things off.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !attached.isEmpty {
                    EnrichmentPanel(meeting: meeting, enrichments: attached,
                                    state: { state.enrichmentState($0, meeting) }, now: state.now,
                                    interactive: state.canEditEnrichments(for: meeting), sourcesStyle: .indicator) { action in
                        state.applyEnrichment(action, meetingID: meeting.id)
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                if let note {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("YOUR NOTES", systemImage: "note.text").font(.caption2.weight(.heavy)).kerning(1.2)
                                .foregroundStyle(meeting.tint)
                            Spacer()
                            Text("Updated \(Theme.time(note.updated))").font(.caption2).foregroundStyle(.secondary)
                        }
                        ScrollView {
                            MarkdownView(text: note.markdown).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxHeight: attached.isEmpty ? .infinity : 220, alignment: .top)
                }
                if attached.isEmpty && note == nil {
                    Text("Nothing attached to this meeting yet. An assistant can add notes, links and agendas through Cadence on your Mac.")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding()
            .navigationTitle(meeting.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                if meeting.joinLink != nil, meeting.end > state.now {
                    ToolbarItem(placement: .primaryAction) {
                        Button { state.join(meeting) } label: {
                            Label("Join", systemImage: meeting.joinLink?.service.symbol ?? "video.fill")
                        }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    /// "You declined this" with Accept / Maybe, for changing your mind.
    @ViewBuilder private var declinedBar: some View {
        HStack(spacing: 8) {
            Label("You declined this", systemImage: "xmark.circle").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Spacer()
            if !meeting.isCanceled, meeting.end > state.now, state.canRespond(meeting) {
                Button("Maybe") { reply(.tentative) }.buttonStyle(.bordered)
                Button("Accept") { reply(.accept) }.buttonStyle(.borderedProminent).tint(meeting.tint)
            }
        }
        .controlSize(.small)
        .padding(.top, 6)
    }

    private func reply(_ r: RSVP) {
        Task {
            try? await state.respond(meeting, r)
            dismiss()
        }
    }
}

/// The meeting a widget opened, once the app knows it. A cold start can take a moment to load the
/// agenda, so this waits a little for the meeting to turn up before giving up on it.
struct OpenedMeetingModifier: ViewModifier {
    @Environment(PhoneState.self) private var state
    @State private var shown: Meeting?

    func body(content: Content) -> some View {
        content
            .sheet(item: $shown) { MeetingSheet(meeting: $0) }
            .task(id: state.openedMeetingID) {
                guard let id = state.openedMeetingID else { return }
                for _ in 0..<30 {
                    if let m = state.meeting(id: id) {
                        shown = m
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                state.openedMeetingID = nil
            }
    }
}
