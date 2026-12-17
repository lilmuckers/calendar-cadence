import AppKit
import CadenceCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Model

/// A row in the mention list: someone for "@", a link or file for "#".
enum NoteMention: Equatable, Identifiable {
    case person(MentionPerson)
    case reference(MentionReference)

    var id: String {
        switch self {
        case .person(let p): return "p:" + p.id
        case .reference(let r): return "r:" + r.id
        }
    }

    var insertion: String {
        switch self {
        case .person(let p): return MentionMatcher.insertion(for: p)
        case .reference(let r): return MentionMatcher.insertion(for: r)
        }
    }
}

/// Ties the notes text view to the toolbar, the @-mention list and saving.
@MainActor
@Observable
final class NotesEditorModel {
    let meetingID: String
    /// Who can be mentioned: attendees, with any attendee briefs an assistant attached.
    private(set) var people: [MentionPerson]
    /// When the notes were last written to the store.
    private(set) var savedAt: Date?
    /// Links and files from the meeting's attachments, for "#".
    private(set) var references: [MentionReference] = []
    /// People matching the "@…" (or links matching the "#…") being typed, best first (empty: no list).
    private(set) var mentions: [NoteMention] = []
    var mentionIndex = 0
    /// Where the caret is, top-left in the editor's own coordinates (for placing the mention list).
    private(set) var caretPoint: CGPoint = .zero

    @ObservationIgnored weak var textView: NSTextView?
    @ObservationIgnored private var mentionRange: NSRange?
    /// What the store last held, so an assistant's append can be told apart from our own saves.
    @ObservationIgnored private var lastSaved: String
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let save: (String) -> Void
    @ObservationIgnored var onEscape: () -> Void = {}

    init(meeting: Meeting, markdown: String, updated: Date?, save: @escaping (String) -> Void) {
        meetingID = meeting.id
        people = MentionMatcher.people(attendees: meeting.attendees)
        lastSaved = markdown
        savedAt = updated
        self.save = save
    }

    var text: String { textView?.string ?? lastSaved }
    var initialText: String { lastSaved }

    func update(meeting: Meeting, briefs: [PersonBrief]) {
        people = MentionMatcher.people(attendees: meeting.attendees, briefs: briefs)
    }

    func update(references list: [MentionReference]) {
        references = list
    }

    // MARK: Saving

    func textChanged() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
        refreshMentions()
    }

    /// Saves now if anything's waiting (the drawer collapsing, the meeting ending).
    func flush() {
        saveTask?.cancel()
        saveTask = nil
        let current = text
        guard current != lastSaved else { return }
        lastSaved = current
        save(current)
        savedAt = Date()
    }

    /// The store changed: an assistant appended to the notes (or this editor's own save came back).
    /// Added text goes on the end without moving the caret.
    func storeChanged(_ markdown: String, updated: Date?) {
        guard markdown != lastSaved else { return }
        guard let tv = textView else { lastSaved = markdown; return }
        let selection = tv.selectedRanges
        if markdown.hasPrefix(lastSaved) {
            let added = String(markdown.dropFirst(lastSaved.count))
            let end = (tv.string as NSString).length
            tv.textStorage?.replaceCharacters(in: NSRange(location: end, length: 0), with: added)
        } else if tv.window?.firstResponder !== tv {
            tv.string = markdown
        }
        tv.selectedRanges = selection.map { r in
            let max = (tv.string as NSString).length
            let range = r.rangeValue
            return NSValue(range: NSRange(location: min(range.location, max), length: min(range.length, max - min(range.location, max))))
        }
        lastSaved = markdown
        savedAt = updated ?? savedAt
        if tv.string != lastSaved { textChanged() }
    }

    // MARK: Formatting

    func apply(_ style: MarkdownStyle) {
        guard let tv = textView else { return }
        let (text, selection) = MarkdownFormatting.apply(style, to: tv.string, selection: tv.selectedRange())
        let whole = NSRange(location: 0, length: (tv.string as NSString).length)
        // Through the text view so it can be undone.
        guard tv.shouldChangeText(in: whole, replacementString: text) else { return }
        tv.textStorage?.replaceCharacters(in: whole, with: text)
        tv.didChangeText()
        tv.setSelectedRange(selection)
        tv.window?.makeFirstResponder(tv)
    }

    // MARK: Mentions

    func refreshMentions() {
        guard let tv = textView, tv.selectedRange().length == 0,
              let found = MentionMatcher.activeMention(tv.string, caret: tv.selectedRange().location) else {
            clearMentions()
            return
        }
        let list: [NoteMention] = switch found.trigger {
        case .person: MentionMatcher.suggestions(found.query, people: people).map(NoteMention.person)
        case .reference: MentionMatcher.suggestions(found.query, references: references).map(NoteMention.reference)
        }
        guard !list.isEmpty else { clearMentions(); return }
        if list.map(\.id) != mentions.map(\.id) { mentionIndex = 0 }
        mentions = list
        mentionRange = found.range
        caretPoint = caret(in: tv, at: found.range.location)
    }

    func clearMentions() {
        if !mentions.isEmpty { mentions = [] }
        mentionRange = nil
    }

    func pickMention(_ a: NoteMention? = nil) {
        guard let tv = textView, let range = mentionRange, !mentions.isEmpty || a != nil else { return }
        let picked = a ?? mentions[min(mentionIndex, mentions.count - 1)]
        let insert = picked.insertion + " "
        if tv.shouldChangeText(in: range, replacementString: insert) {
            tv.textStorage?.replaceCharacters(in: range, with: insert)
            tv.didChangeText()
            tv.setSelectedRange(NSRange(location: range.location + (insert as NSString).length, length: 0))
        }
        clearMentions()
        tv.window?.makeFirstResponder(tv)
    }

    /// Keys while the list is up. Returns true when handled.
    func handle(_ selector: Selector) -> Bool {
        if mentions.isEmpty {
            if selector == #selector(NSResponder.cancelOperation(_:)) { flush(); onEscape(); return true }
            return false
        }
        switch selector {
        case #selector(NSResponder.moveUp(_:)): mentionIndex = (mentionIndex - 1 + mentions.count) % mentions.count
        case #selector(NSResponder.moveDown(_:)): mentionIndex = (mentionIndex + 1) % mentions.count
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)): pickMention()
        case #selector(NSResponder.cancelOperation(_:)): clearMentions()
        default: return false
        }
        return true
    }

    private func caret(in tv: NSTextView, at location: Int) -> CGPoint {
        guard let lm = tv.layoutManager, let tc = tv.textContainer, let clip = tv.enclosingScrollView?.contentView else { return .zero }
        lm.ensureLayout(for: tc)
        let glyphs = lm.glyphRange(forCharacterRange: NSRange(location: location, length: 0), actualCharacterRange: nil)
        var rect = lm.boundingRect(forGlyphRange: glyphs, in: tc)
        if location >= lm.numberOfGlyphs, !lm.extraLineFragmentRect.isEmpty { rect = lm.extraLineFragmentRect }
        rect.origin.x += tv.textContainerOrigin.x
        rect.origin.y += tv.textContainerOrigin.y
        let inClip = tv.convert(rect, to: clip)
        return CGPoint(x: inClip.minX - clip.bounds.minX, y: inClip.minY - clip.bounds.minY)
    }
}

// MARK: - Text view

/// Plain-text NSTextView with the editing shortcuts a menu-bar app doesn't get from a main menu,
/// plus ⌘B / ⌘I.
final class NotesTextView: NSTextView {
    weak var model: NotesEditorModel?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command), let key = event.charactersIgnoringModifiers?.lowercased() else {
            return super.performKeyEquivalent(with: event)
        }
        let shift = flags.contains(.shift)
        switch key {
        case "b": MainActor.assumeIsolated { model?.apply(.bold) }
        case "i": MainActor.assumeIsolated { model?.apply(.italic) }
        case "c": copy(nil)
        case "x": cut(nil)
        case "v": pasteAsPlainText(nil)
        case "a": selectAll(nil)
        case "z": if shift { undoManager?.redo() } else { undoManager?.undo() }
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}

/// The editable notes area.
struct NotesEditor: NSViewRepresentable {
    let model: NotesEditorModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let tv = NotesTextView()
        tv.model = model
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
        tv.textColor = .white
        tv.insertionPointColor = .white
        tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: 6, height: 8)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.typingAttributes = [.font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular), .foregroundColor: NSColor.white]
        tv.string = model.initialText
        tv.delegate = context.coordinator
        scroll.documentView = tv
        model.textView = tv
        DispatchQueue.main.async { tv.window?.makeFirstResponder(tv) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {}

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        MainActor.assumeIsolated { coordinator.model.flush() }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        let model: NotesEditorModel
        init(model: NotesEditorModel) { self.model = model }

        func textDidChange(_ notification: Notification) { model.textChanged() }
        func textViewDidChangeSelection(_ notification: Notification) { model.refreshMentions() }
        func textDidEndEditing(_ notification: Notification) { model.flush() }
        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool { model.handle(selector) }
    }
}

// MARK: - Notes section (drawer)

/// The bottom of the drawer: a toolbar and editor while the meeting's on (or after "Edit"), the
/// rendered notes after it ends.
struct NotesSection: View {
    @Environment(AppState.self) private var state
    let meeting: Meeting
    /// Show the rendered notes rather than the editor (the meeting ended).
    let review: Bool
    let onEscape: () -> Void
    @State private var model: NotesEditorModel?
    @State private var editing = false

    var body: some View {
        let note = state.note(for: meeting)
        VStack(alignment: .leading, spacing: 6) {
            if review && !editing {
                NotesReviewView(meeting: meeting, note: note) { editing = true }
            } else if let model {
                toolbar(model)
                NotesEditor(model: model)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.28)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.1)))
                    // An overlay with an offset, so the list never takes part in layout: as part of the
                    // layout it grew the drawer, which moved the caret, which moved the list, and AppKit
                    // gave up on the window ("more Layout Window passes than there are views").
                    .overlay(alignment: .topLeading) {
                        if !model.mentions.isEmpty { MentionList(model: model) }
                    }
            }
        }
        .onAppear(perform: makeModel)
        .onChange(of: meeting.id) { _, _ in model?.flush(); model = nil; editing = false; makeModel() }
        .onChange(of: note?.markdown) { _, markdown in model?.storeChanged(markdown ?? "", updated: state.note(for: meeting)?.updated) }
        .onChange(of: meeting.attendees) { _, _ in model?.update(meeting: meeting, briefs: briefs) }
        .onChange(of: briefs) { _, list in model?.update(meeting: meeting, briefs: list) }
        .onChange(of: references) { _, list in model?.update(references: list) }
        .onDisappear { model?.flush() }
    }

    /// Attendee briefs from any "people" attachment on the meeting.
    private var briefs: [PersonBrief] {
        state.enrichments(for: meeting).flatMap { e -> [PersonBrief] in
            if case .people(let list) = e.content { return list }
            return []
        }
    }

    /// Links and files from the meeting's attachments, for "#".
    private var references: [MentionReference] {
        MentionMatcher.references(enrichments: state.enrichments(for: meeting), meeting: meeting)
    }

    private func makeModel() {
        guard model == nil else { return }
        let m = meeting
        let note = state.note(for: m)
        let made = NotesEditorModel(meeting: m, markdown: note?.markdown ?? "", updated: note?.updated) { [state] text in
            state.saveNote(m, markdown: text)
        }
        made.onEscape = onEscape
        made.update(meeting: m, briefs: briefs)
        made.update(references: references)
        model = made
    }

    private func toolbar(_ model: NotesEditorModel) -> some View {
        HStack(spacing: 2) {
            Text("NOTES").font(.system(size: 10, weight: .heavy)).kerning(1.2).foregroundStyle(meeting.tint)
                .padding(.trailing, 6)
            styleButton(model, .bold, Text("B").bold(), "Bold (⌘B)")
            styleButton(model, .italic, Text("I").italic(), "Italic (⌘I)")
            styleButton(model, .h1, Text("H1"), "Heading")
            styleButton(model, .h2, Text("H2"), "Subheading")
            styleButton(model, .bullet, Image(systemName: "list.bullet"), "Bulleted list")
            styleButton(model, .numbered, Image(systemName: "list.number"), "Numbered list")
            styleButton(model, .quote, Image(systemName: "text.quote"), "Quote")
            Spacer()
            if let saved = model.savedAt {
                Text("Saved · \(Theme.time(saved))").font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.5))
            } else {
                Text(model.references.isEmpty ? "Type @ to mention someone" : "@ for people · # for links").font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
            }
            // Editing notes that were showing rendered: back to the rendered view.
            if review {
                Button("Done") { model.flush(); editing = false }
                    .buttonStyle(.borderless)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.leading, 6)
                    .help("Save and show the notes rendered")
            }
        }
    }

    private func styleButton(_ model: NotesEditorModel, _ style: MarkdownStyle, _ label: some View, _ help: String) -> some View {
        Button { model.apply(style) } label: {
            label.font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 20)
                .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.08)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// People matching what's typed after "@" (links and files after "#"), just above the caret (below it
/// on the first lines). With attendee briefs attached, rows show the picture and role, and the
/// highlighted person's brief.
private struct MentionList: View {
    static let plainRow: CGFloat = 26
    static let profileRow: CGFloat = 36
    static let briefHeight: CGFloat = 72
    static let lineHeight: CGFloat = 18
    let model: NotesEditorModel

    var body: some View {
        let rows = Array(model.mentions.enumerated())
        let caret = model.caretPoint
        let profiles = model.mentions.contains {
            switch $0 {
            case .person(let p): return p.brief != nil
            case .reference: return true
            }
        }
        let rowHeight = profiles ? Self.profileRow : Self.plainRow
        let highlighted = model.mentions.indices.contains(model.mentionIndex) ? model.mentions[model.mentionIndex] : nil
        let notes: String? = if case .person(let p) = highlighted { p.notes } else { nil }
        // Its size is known up front, so it can be placed without measuring it.
        let height = CGFloat(rows.count) * rowHeight + 8 + (notes == nil ? 0 : Self.briefHeight)
        let above = caret.y - height - 2
        let y = above >= -24 ? above : caret.y + Self.lineHeight + 2
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows, id: \.offset) { i, item in
                Button { model.pickMention(item) } label: {
                    Group {
                        switch item {
                        case .person(let person): personRow(person, profiles: profiles)
                        case .reference(let ref): referenceRow(ref)
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(height: rowHeight)
                    .background(RoundedRectangle(cornerRadius: 5).fill(i == model.mentionIndex ? Color.accentColor.opacity(0.6) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if let notes {
                Divider().padding(.vertical, 2)
                MarkdownView(text: notes, compact: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.horizontal, 8)
                    .frame(height: Self.briefHeight - 5, alignment: .top)
                    .clipped()
            }
        }
        .padding(4)
        .frame(width: 280)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(white: 0.16)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.15)))
        .shadow(radius: 8)
        .frame(height: height, alignment: .top)
        .offset(x: max(0, caret.x - 8), y: y)
    }

    private func personRow(_ person: MentionPerson, profiles: Bool) -> some View {
        HStack(spacing: 8) {
            if profiles {
                PersonAvatar(name: person.name, photo: person.photo, tint: .accentColor, size: 26)
                    .scaleEffect(0.85)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(person.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                if profiles, let detail = person.role ?? person.email {
                    Text(detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if !profiles, let email = person.email, person.attendee?.name != nil {
                Text(email).font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
            }
        }
    }

    private func referenceRow(_ ref: MentionReference) -> some View {
        HStack(spacing: 8) {
            Image(systemName: ref.symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.1)))
            VStack(alignment: .leading, spacing: 1) {
                Text(ref.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text([ref.host, ref.from].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Menus

/// "Take Notes" and "View Notes…" for a meeting's context menu (agenda rows, countdown panel).
struct NotesMenu: View {
    @Environment(AppState.self) private var state
    let meeting: Meeting

    var body: some View {
        if !meeting.isAllDay {
            let on = state.notesEnabled(for: meeting)
            if state.now < meeting.end {
                Toggle("Take Notes", isOn: Binding(get: { on }, set: { state.setNotes(meeting, enabled: $0) }))
            }
            if state.now >= meeting.start && (on || state.hasNotes(meeting)) {
                Button("View Notes…") { state.onShowNotes?(meeting) }
                    .disabled(!state.hasNotes(meeting))
            }
        }
    }
}

// MARK: - Review

/// The notes after the meeting: rendered, with Copy, Export… and Edit.
struct NotesReviewView: View {
    let meeting: Meeting
    let note: MeetingNote?
    let edit: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("NOTES").font(.system(size: 10, weight: .heavy)).kerning(1.2).foregroundStyle(meeting.tint)
                if let note { Text("Updated \(Theme.time(note.updated))").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)) }
                Spacer()
                Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc", action: copy)
                    .disabled(note?.isEmpty ?? true)
                Button("Export…", systemImage: "square.and.arrow.up", action: export)
                    .disabled(note?.isEmpty ?? true)
                Button("Edit", systemImage: "pencil", action: edit)
            }
            .buttonStyle(.borderless)
            .font(.system(size: 11, weight: .medium))
            ScrollView {
                if let note, !note.isEmpty {
                    MarkdownView(text: note.markdown).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("No notes for this meeting.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func copy() {
        guard let note else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(note.markdown, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
    }

    private func export() {
        guard let note else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = NoteExport.filename(note)
        panel.canCreateDirectories = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1) // above the drawer
        NSApp.activate(ignoringOtherApps: true)
        let text = NoteExport.markdown(note, meeting: meeting)
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
