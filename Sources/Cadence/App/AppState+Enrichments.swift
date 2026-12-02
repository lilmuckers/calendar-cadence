import CadenceCore
import Foundation

/// Enrichments: assistants attach them over MCP; the user ticks and logs in the drawer or on the phone.
extension AppState {
    func enrichments(for m: Meeting) -> [Enrichment] { enrichments.enrichments(for: m) }

    func enrichmentState(_ e: Enrichment, _ m: Meeting) -> EnrichmentState { enrichments.state(e, m) }

    /// Every meeting with attachments, loaded or stored, oldest first (the attachments window).
    /// Every meeting with an attachment or notes the user wrote (past ones too), in time order.
    var attachedMeetings: [Meeting] {
        var list = enrichments.book.attachedMeetings(known: meetings)
        let ids = Set(list.map(\.id))
        list += notes.book.writtenMeetings(known: meetings + allMeetings, calendars: calendars).filter { !ids.contains($0.id) }
        return list.sorted { ($0.start, $0.title, $0.id) < ($1.start, $1.title, $1.id) }
    }

    /// Whether the Attachments window has anything for `m`: attachments or written notes.
    func hasAttachmentsOrNotes(_ m: Meeting) -> Bool { !enrichments(for: m).isEmpty || hasNotes(m) }

    /// A loaded meeting by id, else the copy stored with its attachments or notes (past meetings).
    func attachmentMeeting(id: String) -> Meeting? {
        meeting(id: id) ?? enrichments.book.storedMeeting(id: id)
            ?? notes.book.note(for: id).map { n in n.placeholder(calendar: calendars.first { $0.id == n.calendarID }) }
    }

    /// What there is to read or do before this meeting (pre-reads, prep checklists), or nil.
    func prep(for m: Meeting) -> MeetingPrep? { enrichments.book.prep(for: m) }

    /// The meeting the drawer is for: the live one with enrichments (latest started), else one starting
    /// within `leadMinutes`.
    func enrichmentFocus(leadMinutes: Double = 5) -> Meeting? {
        let candidates = activeMeetings.filter { !$0.isAllDay && !$0.isCanceled && !enrichments(for: $0).isEmpty }
        if let live = candidates.filter({ $0.isInProgress(at: now) }).max(by: { $0.start < $1.start }) { return live }
        return candidates.first { $0.start > now && $0.start.timeIntervalSince(now) <= leadMinutes * 60 }
    }

    /// Runs an enrichment MCP tool.
    func enrichmentTool(_ name: String, _ arguments: [String: JSONValue], client: String) throws -> JSONValue {
        if name != "get_enrichments", !prefs.mcpEnrichments {
            throw MCPToolError("The user turned off assistant attachments in Cadence (Settings → Assistants).", kind: .denied)
        }
        // Enrichments on meetings from calendars hidden from assistants are out of reach by id too.
        if let id = arguments["enrichment_id"]?.stringValue, let e = enrichments.book.enrichment(id: id),
           let m = (meetings + allMeetings + invites).first(where: { $0.id == e.meetingID }), isHiddenFromAssistants(m) {
            throw MCPToolError("No enrichment with id \(id). Get ids from get_enrichments.")
        }
        let outcome = try enrichments.mutate { book in
            try EnrichmentTools.call(name, arguments, book: &book, meeting: { id in
                guard let m = (self.meetings + self.allMeetings + self.invites).first(where: { $0.id == id }),
                      !self.isHiddenFromAssistants(m) else {
                    throw MCPToolError("No meeting with id \(id). Get ids from get_agenda or get_next_meeting.")
                }
                return m
            }, client: MCPClientNames.display(client))
        }
        if outcome.changed { enrichmentsChanged() }
        return outcome.result
    }

    /// The user ticked, marked or logged something (here or on the phone).
    func applyEnrichment(_ action: EnrichmentAction, meetingID: String) {
        guard let m = attachmentMeeting(id: meetingID), let e = enrichments.book.enrichment(id: action.enrichmentID) else { return }
        let before = enrichments.state(e, m)
        guard let after = enrichments.mutate({ $0.apply(action, meetingID: m.id) }) else { return }
        enrichmentsChanged()
        emit(EnrichmentTools.event(for: action, enrichment: e, before: before, after: after, meeting: m), about: [m])
    }

    private func enrichmentsChanged() {
        companion.pushSnapshot()
    }

    // MARK: Backup

    /// Everything to put in a `.cadbackup` file.
    func attachmentsBackup() -> AttachmentsBackup {
        enrichments.saveNow()
        notes.saveNow()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return AttachmentsBackup(enrichments: enrichments.book, notes: notes.book, appVersion: version)
    }

    /// Merges a backup in (the newer copy of each attachment or note wins), then re-attaches what it
    /// brought to the meetings loaded here. Returns what was added or updated.
    @discardableResult
    func importAttachments(_ backup: AttachmentsBackup) -> (enrichments: MergeCount, notes: MergeCount) {
        let e = enrichments.mutate { $0.merge(backup.enrichments) }
        let n = notes.mutate { $0.merge(backup.notes) }
        reattachMovedMeetings()
        enrichments.mutate { $0.refreshMeetings(from: allMeetings) }
        enrichments.prune()
        notes.prune()
        enrichments.saveNow()
        notes.saveNow()
        companion.pushSnapshot()
        recompute()
        return (e, n)
    }

    /// Points attachments and notes saved on another Mac (or under a sign-in since removed and added
    /// again) at the same meetings here. See `MeetingIDRemap`.
    func reattachMovedMeetings() {
        let remap = MeetingIDRemap.build(enrichments: enrichments.book, notes: notes.book, calendars: calendars, known: allMeetings)
        guard !remap.isEmpty else { return }
        let e = enrichments.mutate { $0.remapIDs(remap) }
        let n = notes.mutate { $0.remapIDs(remap) }
        if e || n { companion.pushSnapshot() }
    }
}

// MARK: - Links in notes and attachments

extension AppState {
    /// Opens a link from a meeting's notes or attachments the way Join would: in the browser profile
    /// chosen for the meeting (or its calendar or account). Email links go to the account's webmail
    /// (Gmail for Google, Outlook on the web for Microsoft 365) in that profile, else to the Mail app.
    /// Anything else (files, app links) opens in whatever handles it.
    func openLink(_ url: URL, for meeting: Meeting) {
        browsers.refresh()
        let profile = profileChoice(for: meeting)?.profile
        let scheme = url.scheme?.lowercased() ?? ""
        var target = url
        if scheme == "mailto" {
            let account = profile?.email ?? MailLink.accountEmail(meeting.calendar.sourceTitle)
                ?? MailLink.accountEmail(meeting.calendar.title)
            guard let webmail = MailLink.webmail(for: meeting.calendar.kind),
                  let compose = MailLink.composeURL(url, webmail: webmail, account: account) else {
                BrowserLauncher.open(url)
                return
            }
            target = compose
        } else if scheme != "http" && scheme != "https" {
            BrowserLauncher.open(url)
            return
        }
        if let profile { BrowserLauncher.open(target, in: profile) } else { BrowserLauncher.open(target) }
    }
}
