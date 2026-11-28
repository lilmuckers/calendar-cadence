import AppKit
import CadenceCore
import SwiftUI

/// "Prep for today": the meetings with a pre-read or prep, once a day when work starts.
/// One card in the right-hand `AlertStack`, like the invite review.
@MainActor
final class DailyPrepController {
    private let state: AppState
    private var card: AlertStack.Card?

    init(state: AppState) { self.state = state }

    static func height(_ count: Int) -> CGFloat { 66 + CGFloat(min(count, 5)) * 57 + (count > 5 ? 18 : 0) }

    func show(_ items: [DailyPrep.Item]) {
        guard !items.isEmpty else { return }
        card?.close()
        let n = items.count
        let summary = AlertStack.Summary(symbol: "book.fill", tint: .accentColor,
                                         title: n == 1 ? "1 meeting to prep for" : "\(n) meetings to prep for",
                                         subtitle: items.prefix(3).map(\.meeting.title).joined(separator: ", "))
        card = AlertStack.shared.add(summary: summary, height: { [weak self] in Self.height(self?.state.todaysPrep.count ?? n) }) {
            DailyPrepView(close: { [weak self] in self?.close() },
                          open: { [weak self] m in self?.close(); self?.state.onShowAttachments?(m) })
                .environment(state)
        }
        NSSound(named: "Glass")?.play()
    }

    private func close() {
        card?.close()
        card = nil
    }
}

struct DailyPrepView: View {
    @Environment(AppState.self) private var state
    let close: () -> Void
    let open: (Meeting) -> Void

    var body: some View {
        // Live, so ticking prep elsewhere or a meeting ending updates the card.
        let items = state.todaysPrep
        VStack(alignment: .leading, spacing: 10) {
            header(items)
            VStack(spacing: 6) {
                ForEach(items.prefix(5)) { row($0) }
            }
            if items.count > 5 {
                Text("and \(items.count - 5) more").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(VisualEffect(material: .hudWindow))
        .background(alignment: .top) {
            LinearGradient(colors: [Color.accentColor.opacity(0.2), .clear], startPoint: .top, endPoint: .center)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12)))
    }

    private func header(_ items: [DailyPrep.Item]) -> some View {
        let minutes = items.compactMap(\.prep.readingMinutes).reduce(0, +)
        return HStack(spacing: 10) {
            Image(systemName: "book.fill")
                .font(.system(size: 18))
                .foregroundStyle(Color.accentColor)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text("Prep for today").font(.system(size: 14, weight: .bold, design: .rounded))
                Text((items.count == 1 ? "1 meeting" : "\(items.count) meetings") + (minutes > 0 ? " · about \(minutes) min of reading" : ""))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: close) {
                Text("Later").font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Capsule().fill(.primary.opacity(0.1)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
    }

    private func row(_ item: DailyPrep.Item) -> some View {
        let m = item.meeting
        return Button { open(m) } label: {
            HStack(alignment: .center, spacing: 10) {
                Capsule().fill(m.tint.gradient).frame(width: 4, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(Theme.time(m.start)).monospacedDigit().foregroundStyle(.secondary)
                        Text(m.title).lineLimit(1)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 0) {
                        if let read = item.prep.preReadLabel { Text(read).foregroundStyle(.secondary) }
                        if item.prep.preReadLabel != nil, item.prep.prepLabel != nil { Text(" · ").foregroundStyle(.secondary) }
                        if let prep = item.prep.prepLabel { Text(prep).foregroundStyle(item.prep.itemsLeft > 0 ? .orange : .secondary) }
                    }
                    .font(.system(size: 11))
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.tertiary)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help("Open its attachments")
    }
}
