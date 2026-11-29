import CadenceCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// One line or paragraph of inline markdown. On the Mac, text with links is drawn by a text view, so
/// links show the pointing-hand cursor and clicks go through the `openURL` environment (which the app
/// uses to pick the right browser profile or mail account). Everything else is a plain `Text`.
struct InlineMarkdown: View {
    let text: String
    var size: CGFloat
    var weight: Font.Weight = .regular
    var rounded = false
    var italic = false
    var opacity: Double = 0.9
    var strikethrough = false
    /// Off inside something clickable (a checklist row): only the links take clicks, so a click
    /// anywhere else reaches the row, and the text can't be selected.
    var selectable = true

    var body: some View {
        #if os(macOS)
        if MarkdownView.inline(text).runs.contains(where: { $0.link != nil }) {
            // A text view has no baseline SwiftUI can see; give it one so list bullets line up.
            LinkTextView(text: text, style: self)
                .alignmentGuide(.firstTextBaseline) { _ in
                    NSLayoutManager().defaultBaselineOffset(for: .systemFont(ofSize: size, weight: .regular))
                }
        } else {
            plain
        }
        #else
        plain
        #endif
    }

    private var plain: some View {
        let font = Font.system(size: size, weight: weight, design: rounded ? .rounded : .default)
        return MarkdownView.text(text)
            .font(italic ? font.italic() : font)
            .foregroundStyle(.white.opacity(opacity))
            .strikethrough(strikethrough, color: .white.opacity(0.4))
            .fixedSize(horizontal: false, vertical: true)
    }
}

#if os(macOS)
private struct LinkTextView: NSViewRepresentable {
    let text: String
    let style: InlineMarkdown

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// With `linksOnly`, takes clicks only over a link and lets the rest through to what's underneath.
    final class TextView: NSTextView {
        var linksOnly = false

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard linksOnly else { return super.hitTest(point) }
            guard let layout = layoutManager, let container = textContainer, let storage = textStorage,
                  storage.length > 0 else { return nil }
            let local = convert(point, from: superview)
            var fraction: CGFloat = 0
            let glyph = layout.glyphIndex(for: local, in: container, fractionOfDistanceThroughGlyph: &fraction)
            guard layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(local) else { return nil }
            let index = layout.characterIndexForGlyph(at: glyph)
            return storage.attribute(.link, at: index, effectiveRange: nil) == nil ? nil : super.hitTest(point)
        }
    }

    func makeNSView(context: Context) -> NSTextView {
        let tv = TextView(usingTextLayoutManager: false)
        tv.linksOnly = !style.selectable
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.size = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = false
        tv.isHorizontallyResizable = false
        // Colours come from each link's own attributes; the cursor is what says "clickable".
        tv.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        tv.delegate = context.coordinator
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return tv
    }

    func updateNSView(_ tv: NSTextView, context: Context) {
        context.coordinator.open = context.environment.openURL
        let attributed = Self.attributed(text, style)
        if tv.textStorage?.isEqual(to: attributed) != true { tv.textStorage?.setAttributedString(attributed) }
    }

    /// Measured on a separate layout, never the visible view's: SwiftUI asks for several widths while
    /// laying out, and resizing the visible text container for each left it wrapped at a probe's width.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView tv: NSTextView, context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let storage = NSTextStorage(attributedString: Self.attributed(text, style))
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width ?? .greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        return CGSize(width: width ?? ceil(used.width), height: ceil(used.height))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var open: OpenURLAction?

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
            guard let url, let open else { return false }
            open(url)
            return true
        }
    }

    // MARK: Attributed text

    private static func font(_ style: InlineMarkdown, bold: Bool, italic: Bool, code: Bool) -> NSFont {
        let size = code ? style.size - 1 : style.size
        var font = code ? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
            : NSFont.systemFont(ofSize: size, weight: bold ? .bold : nsWeight(style.weight))
        if style.rounded, !code, let d = font.fontDescriptor.withDesign(.rounded) { font = NSFont(descriptor: d, size: size) ?? font }
        if italic || style.italic { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        return font
    }

    private static func nsWeight(_ w: Font.Weight) -> NSFont.Weight {
        switch w {
        case .bold: .bold
        case .semibold: .semibold
        case .medium: .medium
        case .heavy: .heavy
        case .light: .light
        default: .regular
        }
    }

    static let personColor = NSColor(red: 0.45, green: 0.85, blue: 0.8, alpha: 1)
    static let fileColor = NSColor(red: 0.98, green: 0.78, blue: 0.4, alpha: 1)

    static func attributed(_ text: String, _ style: InlineMarkdown) -> NSAttributedString {
        let source = MarkdownView.inline(text)
        let out = NSMutableAttributedString()
        let base = NSColor.white.withAlphaComponent(style.opacity)
        var previous: URL?
        for run in source.runs {
            defer { previous = run.link }
            let piece = String(source[run.range].characters)
            let intent = run.inlinePresentationIntent ?? []
            let font = font(style, bold: intent.contains(.stronglyEmphasized), italic: intent.contains(.emphasized),
                            code: intent.contains(.code))
            var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: base]
            if intent.contains(.strikethrough) || style.strikethrough {
                attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attrs[.strikethroughColor] = NSColor.white.withAlphaComponent(0.4)
            }
            if let url = run.link {
                let kind = LinkKind(url)
                let full: NSColor = switch kind {
                case .person: personColor
                case .file: fileColor
                case .web: .controlAccentColor
                }
                // Dimmed text (a ticked item) dims its links too.
                let color = style.opacity < 0.8 ? full.withAlphaComponent(style.opacity + 0.1) : full
                attrs[.link] = url
                attrs[.foregroundColor] = color
                if kind == .web { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
                if kind != .web, previous != url { out.append(icon(kind, color: color, font: font, link: url)) }
            }
            out.append(NSAttributedString(string: piece, attributes: attrs))
        }
        return out
    }

    /// The small person or document icon before a link, part of the link so it's clickable too.
    private static func icon(_ kind: LinkKind, color: NSColor, font: NSFont, link: URL) -> NSAttributedString {
        let name = kind == .person ? "person.crop.circle.fill" : "doc.fill"
        let config = NSImage.SymbolConfiguration(pointSize: font.pointSize * 0.9, weight: .regular)
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: kind == .person ? "Person" : "File")?
            .withSymbolConfiguration(config) else { return NSAttributedString() }
        // One solid colour, like SwiftUI's monochrome symbols (the person cut out of the circle).
        let image = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = CGRect(x: 0, y: font.descender * 0.6, width: image.size.width, height: image.size.height)
        let s = NSMutableAttributedString(attachment: attachment)
        s.append(NSAttributedString(string: "\u{2009}", attributes: [.font: font]))
        s.addAttribute(.link, value: link, range: NSRange(location: 0, length: s.length))
        return s
    }
}
#endif
