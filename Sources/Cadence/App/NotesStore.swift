import CadenceCore
import Foundation
import Observation

/// The user's meeting notes, in Application Support/Cadence/notes.json. The Mac is the source of truth;
/// the phone mirrors it.
@MainActor
@Observable
final class NotesStore {
    private(set) var book: NotesBook

    @ObservationIgnored private let file: URL
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// Off while rendering screenshots, so demo content never reaches the saved file.
    @ObservationIgnored var persists = true

    init(file: URL? = nil) {
        let url = file ?? {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            let dir = base.appendingPathComponent("Cadence", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir.appendingPathComponent("notes.json")
        }()
        self.file = url
        var loaded = (try? Data(contentsOf: url)).flatMap { try? Self.decoder.decode(NotesBook.self, from: $0) } ?? NotesBook()
        loaded.prune()
        book = loaded
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    /// Changes the book and saves it (debounced).
    func mutate<T>(_ body: (inout NotesBook) throws -> T) rethrows -> T {
        var copy = book
        let out = try body(&copy)
        if copy != book {
            book = copy
            scheduleSave()
        }
        return out
    }

    func prune() { mutate { $0.prune() } }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        guard persists,  let data = try? Self.encoder.encode(book) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
