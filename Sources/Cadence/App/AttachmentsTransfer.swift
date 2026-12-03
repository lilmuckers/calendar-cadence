import AppKit
import CadenceCore
import UniformTypeIdentifiers

/// Back up and restore what assistants attached to meetings, what the user ticked and logged on it, and
/// their own meeting notes, as a `.cadbackup` file (JSON). For a reinstall, a restored Mac or a new one.
@MainActor
enum AttachmentsTransfer {
    /// Declared in Info.plist (UTExportedTypeDeclarations), conforming to public.json.
    static let fileType = UTType(exportedAs: "com.cadence.calendarmonitor.attachments", conformingTo: .json)

    /// What the Restore panel lets you pick. Besides the declared type: whatever macOS calls a
    /// .cadbackup file when it hasn't registered the declaration (a build run from elsewhere), so the
    /// file is never greyed out.
    static var openableTypes: [UTType] {
        var types = [fileType, .json]
        if let byExtension = UTType(filenameExtension: AttachmentsBackup.fileExtension), !types.contains(byExtension) {
            types.append(byExtension)
        }
        return types
    }

    // MARK: Export

    static func export(_ state: AppState) {
        let backup = state.attachmentsBackup()
        let panel = NSSavePanel()
        panel.title = "Back Up Attachments & Notes"
        panel.message = "Every meeting attachment, what you ticked and logged on them, and your meeting notes."
        panel.allowedContentTypes = [fileType]
        let day = Date().formatted(.iso8601.year().month().day())
        panel.nameFieldStringValue = "Cadence Attachments \(day).\(AttachmentsBackup.fileExtension)"
        panel.canCreateDirectories = true
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try backup.data().write(to: url, options: .atomic)
        } catch {
            fail("Couldn't back up attachments and notes", error)
        }
    }

    // MARK: Import

    static func chooseAndImport(_ state: AppState) {
        let panel = NSOpenPanel()
        panel.title = "Restore Attachments & Notes"
        panel.allowedContentTypes = openableTypes
        panel.allowsMultipleSelection = false
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importFile(url, into: state)
    }

    /// Reads `url`, says what it holds, and merges it in on confirmation.
    static func importFile(_ url: URL, into state: AppState) {
        let backup: AttachmentsBackup
        do {
            if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > AttachmentsBackup.maxFileSize {
                throw CocoaError(.fileReadTooLarge)
            }
            backup = try AttachmentsBackup.read(Data(contentsOf: url))
        } catch {
            fail("Couldn't restore from \(url.lastPathComponent)", error)
            return
        }
        NSApp.activate()

        // What it would do, worked out on copies.
        var enrichments = state.enrichments.book, notes = state.notes.book
        let e = enrichments.merge(backup.enrichments), n = notes.merge(backup.notes)
        guard e.changed + n.changed > 0 else {
            let alert = NSAlert()
            alert.messageText = "Nothing to restore"
            alert.informativeText = "Everything in \(url.lastPathComponent) is already here."
            alert.runModal()
            return
        }

        let alert = NSAlert()
        alert.messageText = "Restore from \(url.lastPathComponent)?"
        var lines = [summary(e, noun: ("attachment", "attachments")), summary(n, noun: ("note", "notes"))].compactMap { $0 }
        lines.append("Where something is in both, the more recently changed copy is kept. Nothing here is removed.")
        alert.informativeText = lines.joined(separator: "\n\n")
        alert.addButton(withTitle: "Restore")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        state.importAttachments(backup)
    }

    private static func summary(_ c: MergeCount, noun: (String, String)) -> String? {
        var parts: [String] = []
        if c.added > 0 { parts.append("\(c.added) new \(c.added == 1 ? noun.0 : noun.1)") }
        if c.updated > 0 { parts.append("\(c.updated) updated") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ") + "."
    }

    private static func fail(_ title: String, _ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
