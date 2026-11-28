import CadenceCore
import Foundation

/// The user's meeting notes, mirrored from the Macs (where they're written) and kept here for 90 days,
/// so they can still be read after the meeting drops out of the Macs' snapshots.
extension PhoneState {
    private static var notesFile: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("meeting-notes.json")
    }

    static func loadNotes() -> NotesBook {
        var book = (try? Data(contentsOf: notesFile)).flatMap { try? JSONDecoder().decode(NotesBook.self, from: $0) } ?? NotesBook()
        book.prune()
        return book
    }

    /// Takes in a Mac's notes: each note is kept if it's newer than the copy here.
    func keepNotes(_ incoming: NotesBook?) {
        guard let incoming else { return }
        var book = savedNotes
        for (id, note) in incoming.notes where (book.notes[id]?.updated ?? .distantPast) < note.updated || book.notes[id] == nil {
            book.notes[id] = note
        }
        book.prune()
        guard book != savedNotes else { return }
        savedNotes = book
        if let data = try? JSONEncoder().encode(book) { try? data.write(to: Self.notesFile, options: .atomic) }
    }

    /// The freshest note with text for `m`, under any Mac's id for it.
    func note(for m: Meeting) -> MeetingNote? {
        let ids = Set([m.id] + agenda.copies(of: m).map(\.meeting.id))
        return ids.compactMap { savedNotes.nonEmptyNote(for: $0) }.max { $0.updated < $1.updated }
    }

    func hasNotes(_ m: Meeting) -> Bool { note(for: m) != nil }
}
