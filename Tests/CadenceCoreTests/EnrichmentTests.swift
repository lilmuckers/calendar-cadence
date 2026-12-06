import Foundation
import Testing
@testable import CadenceCore

private let cal = CalendarInfo(id: "c", title: "Work", sourceTitle: "Google", color: .gray)
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func meeting(_ id: String = "ev1@1800000000", recurs: Bool = false, start: Date = t0) -> Meeting {
    Meeting(id: id, title: "Standup", start: start, end: start.addingTimeInterval(1800), calendar: cal, recurs: recurs)
}

private func add(_ book: inout EnrichmentBook, _ m: Meeting, kind: String, content: JSONValue, extra: [String: JSONValue] = [:]) throws -> JSONValue {
    var args: [String: JSONValue] = ["meeting_id": .string(m.id), "kind": .string(kind), "content": content]
    args.merge(extra) { $1 }
    return try EnrichmentTools.call("add_enrichment", args, book: &book, meeting: { id in
        guard id == m.id else { throw MCPToolError("No meeting") }
        return m
    }, client: "Claude", now: t0).result
}

private func bingoSquares(_ n: Int) -> JSONValue { ["squares": .array((1...n).map { .string("word \($0)") })] }

@Suite("Enrichments")
struct EnrichmentTests {
    @Test func parsesEveryKindLeniently() throws {
        let md = try EnrichmentParser.parse(kind: "markdown", "# Hi", seed: "")
        #expect(md == .markdown("# Hi"))
        let check = try EnrichmentParser.parse(kind: "checklist", ["Read the doc", ["text": "Bring numbers"]], seed: "")
        guard case .checklist(let items) = check else { Issue.record("not a checklist"); return }
        #expect(items.map(\.text) == ["Read the doc", "Bring numbers"])
        let stats = try EnrichmentParser.parse(kind: "stats", ["items": [["label": "ARR", "value": 4.2, "trend": "UP"]]], seed: "")
        #expect(stats == .stats([StatTile(id: StableHash.hex("arr"), label: "ARR", value: "4.2", trend: .up)]))
        let log = try EnrichmentParser.parse(kind: "log", ["items": [["type": "decision", "text": "Ship it"]]], seed: "")
        guard case .log(let entries) = log else { Issue.record("not a log"); return }
        #expect(entries.first?.type == .decision && entries.first?.by == .assistant)
        #expect(throws: MCPToolError.self) { try EnrichmentParser.parse(kind: "poll", ["x": 1], seed: "") }
        #expect(throws: MCPToolError.self) { try EnrichmentParser.parse(kind: "checklist", ["items": []], seed: "") }
    }

    @Test func linksAllowWebMailFilesAndAppLinks() throws {
        let ok = try EnrichmentParser.parse(kind: "links", ["items": [
            ["title": "Doc", "url": "https://docs.example.com/x"], "mailto:a@b.co",
            "file:///Users/me/Documents/Q3%20plan.pdf", ["title": "Vault", "url": "obsidian://open?vault=work"], "zoommtg://x",
        ]], seed: "")
        guard case .links(let links) = ok else { Issue.record("not links"); return }
        #expect(links.count == 5 && links[0].host == "docs.example.com" && links[1].host == "Email")
        #expect(links[2].host == "File" && links[2].title == "Q3 plan.pdf" && links[2].url.isFileURL)
        #expect(links[3].url.scheme == "obsidian" && links[3].title == "Vault")
        for bad in ["javascript:alert(1)", "JavaScript:alert(1)", "data:text/html,hi", "vbscript:x", "about:blank", "file://", "not a url", ""] {
            #expect(throws: MCPToolError.self) { try EnrichmentParser.parse(kind: "links", [["url": .string(bad)]], seed: "") }
        }
    }

    @Test func linksKeepTheirGivenName() throws {
        let content = try EnrichmentParser.parse(kind: "links", ["items": [
            ["title": "Q3 plan", "url": "https://docs.google.com/document/d/abc/edit"],
            ["name": "Launch doc", "url": "https://docs.google.com/document/d/def/edit"],
            ["label": "Tracker", "url": "https://linear.app/x"],
            ["title": "  ", "url": "https://www.example.com/page"],
            "https://example.org/bare",
        ]], seed: "")
        guard case .links(let links) = content else { Issue.record("not links"); return }
        #expect(links.map { $0.displayTitle() } == ["Q3 plan", "Launch doc", "Tracker", "www.example.com", "example.org"])
        // The name survives storage / the phone link.
        let decoded = try JSONDecoder().decode(EnrichmentContent.self, from: JSONEncoder().encode(content))
        #expect(decoded == content)
    }

    @Test func linkTitleFallsBackFromPreviewToGivenNameToDomain() {
        let doc = EnrichmentLink(id: "1", title: "Q3 plan", url: URL(string: "https://www.docs.google.com/d/abc")!)
        #expect(doc.displayTitle(previewTitle: "Q3 plan — Google Docs") == "Q3 plan — Google Docs")
        #expect(doc.displayTitle(previewTitle: nil) == "Q3 plan")
        #expect(doc.displayTitle(previewTitle: " ") == "Q3 plan")
        let untitled = EnrichmentLink(id: "2", title: "", url: URL(string: "https://www.docs.google.com/d/abc")!)
        #expect(untitled.displayTitle() == "docs.google.com")
    }

    @Test func peopleTakeHTTPSPhotosOnly() throws {
        let content = try EnrichmentParser.parse(kind: "people", ["items": [
            ["name": "Ada Lovelace", "photo_url": "https://example.com/ada.jpg"],
            ["name": "Alan Turing", "avatar": "https://example.com/alan.png"],
            ["name": "Grace Hopper", "photo_url": "http://example.com/grace.jpg"],
            ["name": "Linus", "photo": "file:///etc/passwd"],
            "Margaret Hamilton",
        ]], seed: "")
        guard case .people(let people) = content else { Issue.record("not people"); return }
        #expect(people.map(\.photo?.absoluteString) == ["https://example.com/ada.jpg", "https://example.com/alan.png", nil, nil, nil])
        // Round-trips through storage / the phone link.
        let data = try JSONEncoder().encode(content)
        #expect(try JSONDecoder().decode(EnrichmentContent.self, from: data) == content)
        #expect(content.json["items"]?.arrayValue?.first?["photo_url"]?.stringValue == "https://example.com/ada.jpg")
    }

    @Test func bingoFitsCardAndSamplesStably() throws {
        // 30 squares for a 5×5 with free centre: 24 picked, the same each time for the same meeting.
        let a = try EnrichmentParser.parse(kind: "bingo", bingoSquares(30), seed: "m1")
        let b = try EnrichmentParser.parse(kind: "bingo", bingoSquares(30), seed: "m1")
        guard case .bingo(let card) = a else { Issue.record("not bingo"); return }
        #expect(a == b && card.size == 5 && card.squares.count == 24 && card.cells.count == 25 && card.cells[12] == nil)
        // Too few for 5×5 → shrinks to 4×4 (no centre on even cards), then 3×3.
        guard case .bingo(let four) = try EnrichmentParser.parse(kind: "bingo", bingoSquares(16), seed: "") else { return }
        #expect(four.size == 4 && four.cellCount == 16)
        guard case .bingo(let three) = try EnrichmentParser.parse(kind: "bingo", bingoSquares(9), seed: "") else { return }
        #expect(three.size == 3 && three.squares.count == 8)
        #expect(throws: MCPToolError.self) { try EnrichmentParser.parse(kind: "bingo", bingoSquares(5), seed: "") }
        // Stored form decodes to the same card.
        let data = try JSONEncoder().encode(a)
        #expect(try JSONDecoder().decode(EnrichmentContent.self, from: data) == a)
    }

    @Test func bingoLines() {
        let squares = (0..<8).map { BingoSquare(id: "s\($0)", text: "\($0)") }
        let card = BingoCard(size: 3, freeCentre: true, squares: squares)
        // Cells: s0 s1 s2 / s3 FREE s4 / s5 s6 s7
        #expect(!card.hasBingo(marked: ["s0", "s1"]))
        #expect(card.lines(marked: ["s0", "s1", "s2"]) == [[0, 1, 2]])
        #expect(card.hasBingo(marked: ["s1", "s6"]))  // middle column through the free centre
        #expect(card.lines(marked: ["s0", "s7"]) == [[0, 4, 8]])
    }

    @Test func unknownKindSurvivesRoundTrip() throws {
        let json = #"{"kind":"poll","value":{"question":"Lunch?"}}"#
        let c = try JSONDecoder().decode(EnrichmentContent.self, from: Data(json.utf8))
        #expect(c == .unsupported(kind: "poll", value: ["question": "Lunch?"]))
        let again = try JSONDecoder().decode(EnrichmentContent.self, from: JSONEncoder().encode(c))
        #expect(again == c)
    }

    @Test func preReadParsesLeniently() throws {
        let c = try EnrichmentParser.parse(kind: "pre_read", [
            "summary": "  The **Q3 plan** sets launch dates.  ",
            "focus": ["Launch dates", ["text": "Who owns pricing"], "  "],
            "links": [["name": "Q3 plan", "url": "https://docs.example.com/q3"], "mailto:sam@example.com"],
            "reading_minutes": 900,
        ], seed: "")
        guard case .preRead(let p) = c else { Issue.record("not a pre-read"); return }
        #expect(p.summary == "The **Q3 plan** sets launch dates.")
        #expect(p.focus == ["Launch dates", "Who owns pricing"])
        #expect(p.links.map { $0.displayTitle() } == ["Q3 plan", "mailto:sam@example.com"] && p.links[1].host == "Email")
        #expect(p.minutes == 600)
        #expect(c.knownKind == .preRead && c.kind == "pre_read" && c.tickableIDs.isEmpty)
        // A bare string is a summary; links alone are enough.
        #expect(try EnrichmentParser.parse(kind: "pre_read", "Skim the deck", seed: "") == .preRead(PreRead(summary: "Skim the deck")))
        guard case .preRead(let linksOnly) = try EnrichmentParser.parse(kind: "pre_read", ["links": ["https://example.com/deck"]], seed: "")
        else { Issue.record("not a pre-read"); return }
        #expect(linksOnly.summary == nil && linksOnly.links.count == 1)
    }

    @Test func preReadNeedsSummaryOrLinkAndLimits() {
        #expect(throws: MCPToolError.self) { try EnrichmentParser.parse(kind: "pre_read", ["focus": ["Dates"]], seed: "") }
        #expect(throws: MCPToolError.self) { try EnrichmentParser.parse(kind: "pre_read", ["summary": "   "], seed: "") }
        #expect(throws: MCPToolError.self) {
            try EnrichmentParser.parse(kind: "pre_read", ["summary": "x", "links": [["url": "javascript:alert(1)"]]], seed: "")
        }
        #expect(throws: MCPToolError.self) {
            try EnrichmentParser.parse(kind: "pre_read", ["summary": .string(String(repeating: "a", count: EnrichmentParser.maxMarkdown + 1))], seed: "")
        }
        #expect(throws: MCPToolError.self) {
            try EnrichmentParser.parse(kind: "pre_read", ["summary": "x", "focus": .array((0...EnrichmentParser.maxFocus).map { .string("p\($0)") })], seed: "")
        }
    }

    @Test func preReadRoundTripsAndOldPeersKeepIt() throws {
        let c = EnrichmentContent.preRead(PreRead(summary: "Read it", focus: ["Dates"],
                                                  links: [EnrichmentLink(id: "l", title: "Doc", url: URL(string: "https://x.example/doc")!, note: "p. 3")],
                                                  minutes: 10))
        let data = try JSONEncoder().encode(c)
        #expect(try JSONDecoder().decode(EnrichmentContent.self, from: data) == c)
        // A build that doesn't know the kind keeps the raw value and sends it back unchanged.
        let raw = try JSONDecoder().decode([String: JSONValue].self, from: data)
        let old = EnrichmentContent.unsupported(kind: "pre_read", value: raw["value"]!)
        #expect(try JSONDecoder().decode(EnrichmentContent.self, from: JSONEncoder().encode(old)) == c)
        #expect(c.json["links"]?.arrayValue?.first?["note"]?.stringValue == "p. 3")
    }

    @Test func preReadForOccurrenceOrSeries() throws {
        var book = EnrichmentBook()
        let monday = meeting("ev1@1800000000", recurs: true)
        let tuesday = meeting("ev1@1800086400", recurs: true, start: t0.addingTimeInterval(86_400))
        let r = try add(&book, monday, kind: "pre_read", content: ["summary": "This week's numbers"],
                        extra: ["id": "once", "sources": [["name": "Weekly report", "url": "https://x.example/r"]]])
        #expect(r["enrichment"]?["title"]?.stringValue == "Pre-read")
        #expect(book.enrichment(id: "once")?.sources.map(\.name) == ["Weekly report"])
        _ = try add(&book, monday, kind: "pre_read", content: ["links": ["https://x.example/charter"]], extra: ["id": "all", "all_occurrences": true])
        #expect(book.enrichments(for: monday).map(\.id) == ["once", "all"])
        #expect(book.enrichments(for: tuesday).map(\.id) == ["all"])
    }

    @Test func prepSummaryCountsPreReadsAndPrepChecklists() throws {
        var book = EnrichmentBook()
        let m = meeting()
        #expect(book.prep(for: m) == nil)
        // Plain attachments aren't prep.
        _ = try add(&book, m, kind: "markdown", content: ["text": "Background"], extra: ["id": "notes"])
        _ = try add(&book, m, kind: "checklist", content: ["Snacks"], extra: ["id": "fun"])
        #expect(book.prep(for: m) == nil)
        _ = try add(&book, m, kind: "pre_read", content: ["summary": "Q3 plan", "focus": ["Dates", "Pricing"], "reading_minutes": 10], extra: ["id": "pr1"])
        _ = try add(&book, m, kind: "pre_read", content: ["links": ["https://x.example/a"], "focus": ["Risks"], "reading_minutes": 5], extra: ["id": "pr2"])
        _ = try add(&book, m, kind: "checklist", content: ["Numbers", "Deck", "Demo", "Risks"], extra: ["id": "todo", "prep": true])
        guard case .checklist(let items) = book.enrichment(id: "todo")?.content else { Issue.record("missing"); return }
        book.apply(.toggle(enrichmentID: "todo", itemID: items[0].id), meetingID: m.id)
        book.apply(.toggle(enrichmentID: "todo", itemID: items[1].id), meetingID: m.id)
        let prep = try #require(book.prep(for: m))
        #expect(prep.enrichmentIDs == ["pr1", "pr2", "todo"])
        #expect(prep.preReads == 2 && prep.readingMinutes == 15)
        #expect(prep.focus == ["Dates", "Pricing", "Risks"])
        #expect(prep.itemsTotal == 4 && prep.itemsLeft == 2)
        #expect(prep.preReadLabel == "2 pre-reads · 15 min")
        #expect(prep.prepLabel == "Prep · 2 of 4 left")
        #expect(prep.shortPrepLabel == "prep 2 of 4 left")
        book.apply(.toggle(enrichmentID: "todo", itemID: items[2].id), meetingID: m.id)
        book.apply(.toggle(enrichmentID: "todo", itemID: items[3].id), meetingID: m.id)
        #expect(book.prep(for: m)?.prepLabel == "Prep done")
    }

    @Test func prepLabelsWithoutTimesOrChecklists() throws {
        var book = EnrichmentBook()
        let m = meeting()
        _ = try add(&book, m, kind: "links", content: ["items": ["https://x.example/deck"]], extra: ["id": "l", "prep": true])
        let prep = try #require(book.prep(for: m))
        #expect(prep.preReadLabel == nil && prep.prepLabel == "Prep" && prep.otherPrep == 1)
        _ = try add(&book, m, kind: "pre_read", content: "Skim the deck", extra: ["id": "p"])
        #expect(book.prep(for: m)?.preReadLabel == "Pre-read")
    }

    @Test func prepFlagIsSetUpdatedReturnedAndOptionalForOldData() throws {
        var book = EnrichmentBook()
        let m = meeting()
        let r = try add(&book, m, kind: "checklist", content: ["Read"], extra: ["id": "c", "prep": true])
        #expect(r["enrichment"]?["prep"]?.boolValue == true)
        _ = try EnrichmentTools.call("update_enrichment", ["enrichment_id": "c", "prep": false], book: &book, meeting: { _ in m }, client: "Claude")
        #expect(book.enrichment(id: "c")?.prep == false)
        // Leaving it out keeps it.
        _ = try EnrichmentTools.call("update_enrichment", ["enrichment_id": "c", "prep": true], book: &book, meeting: { _ in m }, client: "Claude")
        _ = try EnrichmentTools.call("update_enrichment", ["enrichment_id": "c", "title": "Before"], book: &book, meeting: { _ in m }, client: "Claude")
        #expect(book.enrichment(id: "c")?.prep == true)
        let stored = try JSONDecoder().decode(Enrichment.self, from: JSONEncoder().encode(book.enrichment(id: "c")!))
        #expect(stored.prep)
        // Saved books and Macs from before the flag decode as not prep.
        var raw = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(stored)) as? [String: Any])
        raw.removeValue(forKey: "prep")
        #expect(try JSONDecoder().decode(Enrichment.self, from: JSONSerialization.data(withJSONObject: raw)).prep == false)
    }

    @Test func ticksSurviveRewriteByText() throws {
        var book = EnrichmentBook()
        let m = meeting()
        let r = try add(&book, m, kind: "checklist", content: ["Agenda", "Numbers", "Demo"], extra: ["id": "prep"])
        #expect(r["enrichment"]?["id"]?.stringValue == "prep")
        guard case .checklist(let items) = book.enrichment(id: "prep")?.content else { Issue.record("missing"); return }
        book.apply(.toggle(enrichmentID: "prep", itemID: items[0].id), meetingID: m.id)
        book.apply(.toggle(enrichmentID: "prep", itemID: items[2].id), meetingID: m.id)
        // Rewrite: "Demo" removed, "Agenda" kept → its tick stays, the other goes.
        _ = try EnrichmentTools.call("update_enrichment", ["enrichment_id": "prep", "content": ["Agenda", "Risks"]], book: &book,
                                     meeting: { _ in m }, client: "Claude")
        #expect(book.state("prep", meetingID: m.id).checked == [items[0].id])
        #expect(book.items.count == 1)
    }

    @Test func seriesEnrichmentsKeepStatePerOccurrence() throws {
        var book = EnrichmentBook()
        let monday = meeting("ev1@1800000000", recurs: true)
        let tuesday = meeting("ev1@1800086400", recurs: true, start: t0.addingTimeInterval(86_400))
        _ = try add(&book, monday, kind: "bingo", content: bingoSquares(8), extra: ["all_occurrences": true, "id": "b"])
        #expect(book.enrichments(for: tuesday).map(\.id) == ["b"])
        guard case .bingo(let card) = book.enrichment(id: "b")?.content else { return }
        book.apply(.toggle(enrichmentID: "b", itemID: card.squares[0].id), meetingID: monday.id)
        #expect(book.state("b", meetingID: tuesday.id).checked.isEmpty)
        #expect(book.slice(for: [tuesday]).items.count == 1)
        #expect(book.slice(for: [tuesday]).states.isEmpty)
        // One-off meetings ignore all_occurrences.
        var other = EnrichmentBook()
        _ = try add(&other, meeting(), kind: "markdown", content: ["text": "x"], extra: ["all_occurrences": true])
        #expect(other.items.first?.seriesID == nil)
    }

    @Test func getReturnsUserState() throws {
        var book = EnrichmentBook()
        let m = meeting()
        _ = try add(&book, m, kind: "bingo", content: bingoSquares(8), extra: ["id": "b"])
        _ = try add(&book, m, kind: "log", content: ["items": [["type": "action", "text": "Send deck", "owner": "Pat"]]], extra: ["id": "l"])
        guard case .bingo(let card) = book.enrichment(id: "b")?.content else { return }
        let before = book.state("b", meetingID: m.id)
        book.apply(.toggle(enrichmentID: "b", itemID: card.squares[0].id), meetingID: m.id)
        book.apply(.toggle(enrichmentID: "b", itemID: card.squares[1].id), meetingID: m.id)
        let after = book.apply(.toggle(enrichmentID: "b", itemID: card.squares[2].id), meetingID: m.id)!
        book.apply(.addEntry(enrichmentID: "l", entry: LogEntry(type: .decision, text: "  Go with plan B ")), meetingID: m.id)
        #expect(book.apply(.addEntry(enrichmentID: "l", entry: LogEntry(type: .note, text: "   ")), meetingID: m.id) == nil)
        #expect(book.apply(.toggle(enrichmentID: "b", itemID: "nope"), meetingID: m.id) == nil)

        let got = try EnrichmentTools.call("get_enrichments", ["meeting_id": .string(m.id)], book: &book, meeting: { _ in m }, client: "x", now: t0)
        let list = got.result["enrichments"]?.arrayValue ?? []
        #expect(list.count == 2 && !got.changed)
        #expect(list[0]["state"]?["has_bingo"]?.boolValue == true)
        #expect(list[0]["state"]?["marked"]?.arrayValue?.count == 3)
        #expect(list[1]["content"]?["items"]?.arrayValue?.first?["owner"]?.stringValue == "Pat")
        #expect(list[1]["state"]?["user_entries"]?.arrayValue?.first?["text"]?.stringValue == "Go with plan B")

        let e = book.enrichment(id: "b")!
        let event = EnrichmentTools.event(for: .toggle(enrichmentID: "b", itemID: card.squares[2].id), enrichment: e,
                                          before: before, after: after, meeting: m)
        #expect(event.type == "enrichment.bingo")
    }

    @Test func removeClearAndLimits() throws {
        var book = EnrichmentBook()
        let m = meeting()
        for i in 0..<EnrichmentBook.maxPerMeeting { _ = try add(&book, m, kind: "markdown", content: ["text": .string("n\(i)")]) }
        #expect(throws: MCPToolError.self) { try add(&book, m, kind: "markdown", content: ["text": "one too many"]) }
        let first = book.items[0].id
        _ = try EnrichmentTools.call("remove_enrichment", ["enrichment_id": .string(first)], book: &book, meeting: { _ in m }, client: "x")
        #expect(book.enrichment(id: first) == nil)
        #expect(throws: MCPToolError.self) {
            try EnrichmentTools.call("remove_enrichment", ["enrichment_id": .string(first)], book: &book, meeting: { _ in m }, client: "x")
        }
        let cleared = try EnrichmentTools.call("clear_enrichments", ["meeting_id": .string(m.id)], book: &book, meeting: { _ in m }, client: "x")
        #expect(cleared.result["removed_count"]?.intValue == EnrichmentBook.maxPerMeeting - 1 && book.isEmpty)
        #expect(throws: MCPToolError.self) {
            try EnrichmentTools.call("add_enrichment", ["meeting_id": "other", "kind": "markdown", "content": ["text": "x"]], book: &book,
                                     meeting: { _ in throw MCPToolError("No meeting") }, client: "x")
        }
    }

    @Test func pruneKeepsAYearOfAttachmentsAndTheirState() throws {
        var book = EnrichmentBook()
        let m = meeting()
        _ = try add(&book, m, kind: "checklist", content: ["Numbers"], extra: ["id": "c"])
        guard case .checklist(let items) = book.enrichment(id: "c")?.content else { Issue.record("missing"); return }
        book.apply(.toggle(enrichmentID: "c", itemID: items[0].id), meetingID: m.id, now: t0)
        book.prune(now: t0.addingTimeInterval(200 * 86_400))
        #expect(book.items.count == 1)
        #expect(book.state("c", meetingID: m.id).checked == [items[0].id])
        book.prune(now: t0.addingTimeInterval(370 * 86_400))
        #expect(book.isEmpty && book.states.isEmpty)
    }

    @Test func pruneCapsTheBookOldestMeetingFirst() {
        let extra = 3
        var book = EnrichmentBook(items: (0..<(EnrichmentBook.maxStored + extra)).map { i in
            Enrichment(id: "e\(i)", meetingID: "m\(i)", title: "N", content: .markdown("x"), updated: t0,
                       meetingEnd: t0.addingTimeInterval(Double(i) * 60))
        })
        book.prune(now: t0)
        #expect(book.items.count == EnrichmentBook.maxStored)
        #expect(book.enrichment(id: "e0") == nil && book.enrichment(id: "e2") == nil && book.enrichment(id: "e3") != nil)
    }

    @Test func storesTheMeetingTrimmedAndKeepsItCurrent() throws {
        var book = EnrichmentBook()
        var m = meeting()
        m.notes = "Long description"
        m.attendees = [Attendee(name: "Sam", email: "sam@x.example")]
        _ = try add(&book, m, kind: "markdown", content: ["text": "x"], extra: ["id": "n"])
        let stored = try #require(book.enrichment(id: "n")?.meeting)
        #expect(stored.id == m.id && stored.title == "Standup" && stored.notes == nil && stored.attendees.isEmpty)
        // Moved and renamed in the calendar: the stored copy and pruning date follow.
        var moved = m
        moved.title = "Standup (moved)"
        moved.start = t0.addingTimeInterval(3600)
        moved.end = t0.addingTimeInterval(5400)
        let first = book.refreshMeetings(from: [moved])
        #expect(first)
        #expect(book.enrichment(id: "n")?.meeting?.title == "Standup (moved)")
        #expect(book.enrichment(id: "n")?.meetingEnd == moved.end)
        let again = book.refreshMeetings(from: [moved])
        #expect(!again)
        // Saved before meetings were stored: decodes without one, then gets filled in.
        var raw = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(book.enrichment(id: "n")!)) as? [String: Any])
        raw.removeValue(forKey: "meeting")
        var old = EnrichmentBook(items: [try JSONDecoder().decode(Enrichment.self, from: JSONSerialization.data(withJSONObject: raw))])
        #expect(old.items[0].meeting == nil)
        old.refreshMeetings(from: [moved])
        #expect(old.items[0].meeting?.title == "Standup (moved)")
    }

    @Test func attachedMeetingsMixLoadedAndStoredOnes() throws {
        var book = EnrichmentBook()
        let past = meeting("past@1", start: t0.addingTimeInterval(-30 * 86_400))
        let today = meeting("today@1")
        let nothing = meeting("bare@1", start: t0.addingTimeInterval(600))
        let weekly = meeting("wk@1", recurs: true, start: t0.addingTimeInterval(-7 * 86_400))
        let weeklyNow = meeting("wk@2", recurs: true, start: t0.addingTimeInterval(7200))
        _ = try add(&book, past, kind: "markdown", content: ["text": "old"])
        _ = try add(&book, today, kind: "markdown", content: ["text": "now"])
        _ = try add(&book, weekly, kind: "markdown", content: ["text": "every week"], extra: ["all_occurrences": true])
        var renamed = today
        renamed.title = "Standup (loaded)"
        let list = book.attachedMeetings(known: [renamed, nothing, weeklyNow])
        #expect(list.map(\.id) == ["past@1", "wk@1", "today@1", "wk@2"])
        // The loaded copy wins over the stored one.
        #expect(list.first { $0.id == "today@1" }?.title == "Standup (loaded)")
        #expect(book.storedMeeting(id: "past@1")?.start == past.start)
        #expect(book.storedMeeting(id: "nope") == nil)
    }

    @Test func meetingsGroupByDay() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let a = meeting("a", start: t0.addingTimeInterval(3600))
        let b = meeting("b", start: t0)
        let c = meeting("c", start: t0.addingTimeInterval(86_400))
        let days = MeetingDay.group([a, c, b], calendar: cal)
        #expect(days.map { $0.meetings.map(\.id) } == [["b", "a"], ["c"]])
        #expect(days[0].day == cal.startOfDay(for: t0))
    }

    @Test func agendaTimeline() {
        let items = [AgendaItem(id: "a", title: "Intro", minutes: 5), AgendaItem(id: "b", title: "Demo", minutes: 10),
                     AgendaItem(id: "c", title: "Q&A", minutes: 15)]
        let at7 = AgendaTimeline.slots(items, start: t0, done: [], now: t0.addingTimeInterval(7 * 60))
        #expect(at7.map(\.status) == [.current, .upcoming, .upcoming])
        #expect(at7[0].overrun == 120 && at7[0].progress == 1)
        let next = AgendaTimeline.slots(items, start: t0, done: ["a"], now: t0.addingTimeInterval(10 * 60))
        #expect(next.map(\.status) == [.done, .current, .upcoming])
        #expect(abs(next[1].progress - 0.5) < 0.001 && next[1].overrun == 0)
        #expect(AgendaTimeline.totalMinutes(items) == 30)
    }

    @Test func sourcesAreParsedKeptAndReturned() throws {
        var book = EnrichmentBook()
        let m = meeting()
        let r = try add(&book, m, kind: "markdown", content: ["text": "Hi"], extra: ["sources": [
            ["name": "Q3 plan", "url": "https://docs.example.com/q3", "description": "Launch dates"],
            "https://wiki.example.com/page",
            ["title": "Sam's email", "url": "javascript:alert(1)", "note": "Budget"],
            "Own knowledge",
            "file:///Users/me/Notes/brief.md",
            ["description": "no name or url"],
        ]])
        let id = try #require(r["enrichment"]?["id"]?.stringValue)
        let sources = try #require(book.enrichment(id: id)?.sources)
        #expect(sources.map(\.name) == ["Q3 plan", "wiki.example.com", "Sam's email", "Own knowledge", "brief.md"])
        #expect(sources.map(\.id) == ["1", "2", "3", "4", "5"])
        #expect(sources[4].url?.isFileURL == true)
        #expect(sources[0].detail == "Launch dates" && sources[2].url == nil && sources[2].detail == "Budget")
        #expect(r["enrichment"]?["sources"]?.arrayValue?.count == 5)

        // Updating content without sources keeps them; passing sources replaces them.
        let call = { (args: [String: JSONValue]) in
            try EnrichmentTools.call("update_enrichment", args, book: &book, meeting: { _ in m }, client: "Claude", now: t0)
        }
        _ = try call(["enrichment_id": .string(id), "content": ["text": "Hello"]])
        #expect(book.enrichment(id: id)?.sources.count == 5)
        _ = try call(["enrichment_id": .string(id), "sources": [["name": "Only one"]]])
        #expect(book.enrichment(id: id)?.sources.map(\.name) == ["Only one"])
        _ = try call(["enrichment_id": .string(id), "sources": []])
        #expect(book.enrichment(id: id)?.sources.isEmpty == true)
        #expect(throws: MCPToolError.self) { try call(["enrichment_id": .string(id), "sources": "nope"]) }

        // Round-trips, and a saved enrichment from before sources decodes with none.
        _ = try call(["enrichment_id": .string(id), "sources": [["name": "Doc", "url": "https://x.example.com"]]])
        let data = try JSONEncoder().encode(book)
        #expect(try JSONDecoder().decode(EnrichmentBook.self, from: data) == book)
        var old = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var items = try #require(old["items"] as? [[String: Any]])
        items[0].removeValue(forKey: "sources")
        old["items"] = items
        let decoded = try JSONDecoder().decode(EnrichmentBook.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(decoded.items.first?.sources == [])
    }

    @Test func toolsAreWritesWithoutApproval() {
        let add = MCPCatalog.tool("add_enrichment")
        #expect(add?.isAction == false && add?.writes == true)
        #expect(add?.definition["annotations"]?["readOnlyHint"]?.boolValue == false)
        #expect(MCPCatalog.tool("get_enrichments")?.definition["annotations"]?["readOnlyHint"]?.boolValue == true)
        #expect(EnrichmentTools.names.allSatisfy { MCPCatalog.tool($0) != nil })
    }

    @Test func companionCarriesEnrichments() throws {
        var book = EnrichmentBook()
        _ = try add(&book, meeting(), kind: "checklist", content: ["One", "Two"])
        let snap = CompanionSnapshot(macName: "Mac", generatedAt: t0, meetings: [meeting()], enrichments: book)
        let frame = try CompanionFraming.encode(.snapshot(snap))
        var decoder = CompanionFrameDecoder()
        #expect(try decoder.append(frame) == [.snapshot(snap)])
        // A snapshot from an older Mac has no enrichments.
        let old = #"{"macName":"Mac","generatedAt":0,"meetings":[],"suppressedIDs":[],"takeoverEnabled":true,"takeoverLeadSeconds":30}"#
        #expect(try JSONDecoder().decode(CompanionSnapshot.self, from: Data(old.utf8)).enrichments == nil)
        let action = CompanionMessage.enrichmentAction(meetingID: "m", action: .addEntry(enrichmentID: "e", entry: LogEntry(id: "x", type: .action, text: "Do it")))
        #expect(try decoder.append(CompanionFraming.encode(action)) == [action])
    }
}

@Suite("Markdown blocks")
struct MarkdownBlocksTests {
    @Test func firstLineSkipsMarkup() {
        #expect(MarkdownBlocks.firstLine("# Plan\n- [ ] ask") == "Plan")
        #expect(MarkdownBlocks.firstLine("\n\n- [ ] ask about budget") == "ask about budget")
        #expect(MarkdownBlocks.firstLine("> quoted") == "quoted")
        #expect(MarkdownBlocks.firstLine("---\n\n") == nil)
        #expect(MarkdownBlocks.firstLine(nil) == nil)
    }

    @Test func parsesBlocks() {
        let md = """
        # Title
        Some **bold** text
        that wraps.

        - one
          - nested
        - [x] done task
        1. first
        2) second

        > quoted
        ---
        ```swift
        let x = 1
        ```
        """
        let blocks = MarkdownBlocks.parse(md)
        #expect(blocks == [
            .heading(level: 1, text: "Title"),
            .paragraph("Some **bold** text\nthat wraps."),
            .list([
                MarkdownListItem(text: "one"),
                MarkdownListItem(text: "nested", depth: 1),
                MarkdownListItem(text: "done task", task: true),
                MarkdownListItem(text: "first", ordinal: 1),
                MarkdownListItem(text: "second", ordinal: 2),
            ]),
            .quote("quoted"),
            .rule,
            .code(language: "swift", text: "let x = 1"),
        ])
    }

    @Test func edgeCases() {
        #expect(MarkdownBlocks.parse("#hashtag") == [.paragraph("#hashtag")])
        #expect(MarkdownBlocks.parse("#### Deep ##") == [.heading(level: 3, text: "Deep")])
        #expect(MarkdownBlocks.parse("```\nunclosed") == [.code(language: nil, text: "unclosed")])
        #expect(MarkdownBlocks.parse("2026. A year") == [.paragraph("2026. A year")])
        #expect(MarkdownBlocks.parse("").isEmpty)
    }
}
