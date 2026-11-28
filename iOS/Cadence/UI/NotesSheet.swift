import CadenceCore
import SwiftUI

/// The user's notes for a meeting, as typed on the Mac: rendered, updating live as the Mac saves.
struct NotesSheet: View {
    @Environment(PhoneState.self) private var state
    @Environment(\.dismiss) private var dismiss
    let meeting: Meeting
    @State private var copied = false

    var body: some View {
        let note = state.note(for: meeting)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(Theme.range(meeting)).font(.subheadline).foregroundStyle(.secondary)
                    if let note {
                        MarkdownView(text: note.markdown)
                        Text("Updated \(Theme.time(note.updated))").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("No notes yet. Type them in the drawer on your Mac.").foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle(meeting.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                if let note {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button {
                            UIPasteboard.general.string = note.markdown
                            copied = true
                            Task {
                                try? await Task.sleep(for: .seconds(1.5))
                                copied = false
                            }
                        } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc") }
                            .accessibilityLabel("Copy notes")
                        ShareLink(item: NoteExport.markdown(note, meeting: meeting), subject: Text(meeting.title)) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// The desk's live preview of the notes, under what an assistant attached.
struct DeskNotesPreview: View {
    @Environment(PhoneState.self) private var state
    let meeting: Meeting

    var body: some View {
        if let note = state.note(for: meeting) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("YOUR NOTES", systemImage: "note.text").font(.caption2.weight(.heavy)).kerning(1.2)
                        .foregroundStyle(meeting.tint)
                    Spacer()
                    Text("Updated \(Theme.time(note.updated))").font(.caption2).foregroundStyle(.white.opacity(0.5))
                }
                ScrollView {
                    MarkdownView(text: note.markdown, compact: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                .defaultScrollAnchor(.bottom)
            }
        }
    }
}
