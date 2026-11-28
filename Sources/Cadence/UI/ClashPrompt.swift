import AppKit
import CadenceCore
import SwiftUI

/// Call-to-action shown as soon as overlapping meetings are found:
/// "These clash — which one should I alert you for?" Each clash is its own card in the
/// right-hand `AlertStack`.
@MainActor
final class ClashPromptController {
    private let state: AppState
    private var cards: [String: AlertStack.Card] = [:]
    /// Each open card's height: the pick list first, then the taller resolution pane.
    private var heights: [String: CGFloat] = [:]
    /// Settled here (any answer, "decide later" included), so a phone showing it can drop it.
    var onSettled: (String) -> Void = { _ in }

    init(state: AppState) { self.state = state }

    func enqueue(_ clash: Clash) {
        guard cards[clash.key] == nil else { return }
        let key = clash.key
        heights[key] = ClashPromptView.pickHeight(clash)
        let isBreak = clash.meetings.contains(where: \.isBreak)
        let titles = clash.meetings.filter { !$0.isBreak }.map(\.title)
        let summary = AlertStack.Summary(
            symbol: isBreak ? "cup.and.saucer.fill" : "exclamationmark.triangle.fill", tint: .orange,
            title: isBreak ? "Break at risk" : "Double-booked: \(clash.meetings.count) meetings",
            subtitle: (clash.meetings.first.map { Theme.range($0) + " · " } ?? "") + titles.joined(separator: " vs "))
        let card = AlertStack.shared.add(summary: summary, height: { [weak self] in self?.heights[key] ?? 200 }) {
            ClashPromptView(clash: clash, choose: { [weak self] choice in
                self?.state.resolveClash(clash, choice: choice)
                self?.close(key)
                self?.onSettled(key)
            }, resized: { [weak self] height in
                guard let self, self.heights[key] != height else { return }
                self.heights[key] = height
                self.cards[key]?.relayout()
            })
            .environment(state)
        }
        cards[key] = card
        NSSound(named: "Funk")?.play()
    }

    /// Closes the card for `key` if it's up (it was settled on the phone).
    func close(_ key: String) {
        heights[key] = nil
        cards.removeValue(forKey: key)?.close()
    }
}

struct ClashPromptView: View {
    @Environment(AppState.self) private var state
    let clash: Clash
    let choose: (String?) -> Void
    /// The card wants a new height (it moved between picking and resolving).
    var resized: (CGFloat) -> Void = { _ in }

    /// The meeting picked to keep, once there are others worth declining: shows the resolution pane.
    @State private var kept: Meeting?

    static func pickHeight(_ clash: Clash) -> CGFloat { CGFloat(118 + clash.meetings.count * 54) }

    /// A break the meeting was booked over (Cadence's stand-in), if that's what this is.
    private var breakTime: Meeting? { clash.meetings.first(where: \.isBreak) }

    var body: some View {
        Group {
            if let kept {
                ClashResolutionPane(clash: clash, kept: kept, back: {
                    self.kept = nil
                    resized(Self.pickHeight(clash))
                }, done: { choose(kept.id) })
            } else {
                pick
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(VisualEffect(material: .hudWindow))
        .background(alignment: .top) {
            LinearGradient(colors: [Color.orange.opacity(0.18), .clear], startPoint: .top, endPoint: .center)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12)))
    }

    /// Picked `m`: if anything left over could be declined, ask what to do with it; otherwise settle now.
    private func picked(_ m: Meeting) {
        let others = ClashResolution.others(in: clash, keeping: m.id)
        guard others.contains(where: { state.canDeclineWithNote($0) }) else { return choose(m.id) }
        kept = m
        resized(ClashResolutionPane.height(others: others.count))
    }

    private var pick: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(nsImage: MenuBarIcon.image(.panicking))
                    .renderingMode(.template)
                    .foregroundStyle(.orange)
                    .scaleEffect(1.4)
                    .frame(width: 28, height: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text(breakTime == nil ? "Double-booked!" : "Break at risk!")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    Text(breakTime.map { "Keep your \($0.title) break, or give it up today?" } ?? "Which one should I alert you for?")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { choose(nil) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(.primary.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Decide later (alerts fire for all of them)")
            }

            ForEach(clash.meetings) { m in
                Button { picked(m) } label: {
                    HStack(spacing: 10) {
                        Capsule().fill(m.tint.gradient).frame(width: 4, height: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.isBreak ? "Keep \(m.title)" : m.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text(m.isBreak ? "\(Theme.range(m)) · \(clash.meetings.count > 2 ? "these meetings" : "the meeting") won't alert" : "\(Theme.range(m)) · \(m.calendar.title)")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: m.isBreak ? "cup.and.saucer.fill" : "bell.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(m.tint)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(0.06)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
            }

            Button { choose("all") } label: {
                Text("Alert me for all of them")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
    }
}
