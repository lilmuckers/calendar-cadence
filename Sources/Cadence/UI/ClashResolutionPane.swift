import CadenceCore
import SwiftUI

/// The second step of the clash card, once you've picked the meeting to keep: just stop alerting for the
/// others ("Just ignore"), or also decline the ones you tick with a note to the organizer. Each decline
/// reports on its own row; a retry goes only to the ones that didn't get through.
struct ClashResolutionPane: View {
    @Environment(AppState.self) private var state
    let clash: Clash
    let kept: Meeting
    let back: () -> Void
    /// Settle the clash (keep alerting for `kept` only) and close the card.
    let done: () -> Void

    @State private var picked: Set<String> = []
    @State private var note = ClashResolution.notes[0]
    @State private var outcomes: [String: ClashResolution.Outcome] = [:]
    @State private var sending = false

    static func height(others: Int) -> CGFloat { CGFloat(222 + others * 54) }

    private var others: [Meeting] { ClashResolution.others(in: clash, keeping: kept.id) }
    private var toSend: [String] { ClashResolution.pending(others.map(\.id).filter(picked.contains), outcomes: outcomes) }
    private var anyFailed: Bool { outcomes.values.contains { if case .failed = $0 { true } else { false } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            ForEach(others) { row($0) }
            noteField
            buttons
        }
        .onAppear {
            // With one other meeting, ticking it is the obvious intent. With several, choose explicitly.
            let declinable = others.filter { state.canDeclineWithNote($0) }
            if others.count == 1 { picked = Set(declinable.map(\.id)) }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: back) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(.primary.opacity(0.1)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(sending)
            .help("Pick a different meeting")
            VStack(alignment: .leading, spacing: 1) {
                Text(kept.isBreak ? "Keeping your \(kept.title) break" : "Keeping \(kept.title)")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text(others.count == 1 ? "Decline the other one too?" : "Decline any of the others too?")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func row(_ m: Meeting) -> some View {
        let canDecline = state.canDeclineWithNote(m)
        let isOn = picked.contains(m.id)
        let outcome = outcomes[m.id]
        return Button {
            guard canDecline, !sending, outcome != .sent else { return }
            if isOn { picked.remove(m.id) } else { picked.insert(m.id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: statusSymbol(outcome, on: isOn, enabled: canDecline))
                    .font(.system(size: 14))
                    .foregroundStyle(statusTint(outcome, on: isOn))
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(m.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Group {
                        switch outcome {
                        case .failed(let why)?: Text(why).foregroundStyle(.red)
                        case .sent?: Text("Declined · note sent")
                        case .sending?: Text("Declining…")
                        case nil: Text(canDecline ? "\(Theme.range(m)) · \(m.calendar.title)" : "\(Theme.range(m)) · can't decline from Cadence")
                        }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(isOn ? 0.1 : 0.06)))
            .contentShape(Rectangle())
            .opacity(canDecline ? 1 : 0.55)
        }
        .buttonStyle(PressableStyle())
        .help(canDecline ? "" : "Only Google and Microsoft invitations from someone else can be declined from Cadence")
    }

    private var noteField: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Note to the organizer").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Menu("Suggestions") {
                    ForEach(ClashResolution.notes, id: \.self) { suggestion in
                        Button(suggestion) { note = suggestion }
                    }
                }
                .menuStyle(.borderlessButton)
                .font(.system(size: 11))
                .fixedSize()
                .disabled(sending)
            }
            TextField("Write a note", text: $note, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .lineLimit(2...3)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(0.06)))
                .disabled(sending)
        }
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Button("Just ignore", action: done)
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .disabled(sending)
                .help("Alert for \(kept.title) only and leave the others as they are")
            Spacer()
            Button(action: send) {
                HStack(spacing: 6) {
                    if sending { ProgressView().controlSize(.small) } else { Image(systemName: "paperplane.fill") }
                    Text(sending ? "Declining…" : anyFailed ? "Retry" : toSend.count > 1 ? "Decline \(toSend.count)" : "Decline")
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .foregroundStyle(.white)
                .background(Capsule().fill(Color.accentColor))
            }
            .buttonStyle(PressableStyle())
            .disabled(sending || toSend.isEmpty || ClashResolution.cleanNote(note) == nil)
        }
    }

    private func statusSymbol(_ outcome: ClashResolution.Outcome?, on: Bool, enabled: Bool) -> String {
        switch outcome {
        case .sent?: "checkmark.circle.fill"
        case .failed?: "exclamationmark.triangle.fill"
        case .sending?: "circle.dotted"
        case nil: !enabled ? "minus.circle" : on ? "checkmark.square.fill" : "square"
        }
    }

    private func statusTint(_ outcome: ClashResolution.Outcome?, on: Bool) -> Color {
        switch outcome {
        case .sent?: .green
        case .failed?: .red
        default: on ? .accentColor : .secondary
        }
    }

    /// Declines each picked meeting in turn. All sent: settle and close. Any failed: stay open with
    /// the reason on its row, so a retry goes only to those.
    private func send() {
        let ids = toSend
        let text = note
        let byID = Dictionary(others.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        sending = true
        for id in ids { outcomes[id] = .sending }
        Task {
            for id in ids {
                guard let m = byID[id] else { continue }
                do {
                    try await state.declineWithNote(m, note: text)
                    outcomes[id] = .sent
                } catch {
                    outcomes[id] = .failed(error.localizedDescription)
                }
            }
            sending = false
            if !anyFailed {
                try? await Task.sleep(for: .seconds(0.9))
                done()
            }
        }
    }
}
