import CadenceCore
import SwiftUI

/// The full-screen alert's prep line: "Pre-read · 10 min" and "Prep · 2 of 4 left" chips, then what to focus on.
struct PrepSummaryView: View {
    let prep: MeetingPrep
    let tint: Color

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                if let label = prep.preReadLabel { PrepChip(label: label, symbol: "book", color: tint) }
                if let label = prep.prepLabel {
                    PrepChip(label: label, symbol: prep.itemsLeft == 0 && prep.itemsTotal > 0 ? "checkmark.circle" : "checklist",
                             color: prep.itemsLeft > 0 ? .orange : tint)
                }
            }
            if !prep.focus.isEmpty {
                Label {
                    Text("Focus on: " + prep.focus.prefix(2).joined(separator: " · "))
                        .lineLimit(1)
                        .truncationMode(.tail)
                } icon: {
                    Image(systemName: "scope").foregroundStyle(tint)
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .help(prep.focus.joined(separator: "\n"))
            }
        }
    }
}

private struct PrepChip: View {
    let label: String
    let symbol: String
    let color: Color

    var body: some View {
        Label(label, systemImage: symbol)
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .foregroundStyle(.white)
            .background(Capsule().fill(color.opacity(0.28)))
            .overlay(Capsule().strokeBorder(color.opacity(0.6)))
    }
}

/// A small book (pre-read) or checklist (prep) mark for the banner and the menu bar.
struct PrepMark: View {
    let prep: MeetingPrep
    let tint: Color
    /// Show the reading time or items left next to the icon.
    var detailed = true

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: prep.preReads > 0 ? "book" : "checklist")
            if detailed, let detail { Text(detail).monospacedDigit() }
        }
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(prep.preReads == 0 && prep.itemsLeft > 0 ? .orange : tint)
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(help)
    }

    private var detail: String? {
        if let m = prep.readingMinutes { return "\(m)m" }
        if prep.itemsLeft > 0 { return "\(prep.itemsLeft)" }
        return nil
    }

    private var help: String {
        [prep.preReadLabel, prep.prepLabel].compactMap { $0 }.joined(separator: " · ")
    }
}
