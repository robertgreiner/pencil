import AppKit

private struct Span {
    let kind: Int
    let range: NSRange
}
private final class Spans { var items: [Span] = [] }

private func parse(_ text: String) -> [Span] {
    let result = Spans()
    var utf8 = text
    utf8.withUTF8 { bytes in
        mm_paint(bytes.baseAddress, bytes.count, Unmanaged.passUnretained(result).toOpaque()) {
            ptr, kind, start, len in
            let result = Unmanaged<Spans>.fromOpaque(ptr!).takeUnretainedValue()
            result.items.append(Span(kind: Int(kind), range: NSRange(location: start, length: len)))
        }
    }
    return result.items
}

final class MarkdownEditor: NSTextView {
    private var markers: [NSRange] = []
    private var lastLine: NSRange?
    private var revision = 0
    private var laidOutRevision = -1
    private var paintedLength = -1
    private let writingFont = NSFont.monospacedSystemFont(ofSize: 16, weight: .regular)

    // Explicitly construct a TextKit 1 stack for temporary (display-only) ink.
    static func make() -> MarkdownEditor {
        let store = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(containerSize: NSSize(width: 720, height: CGFloat.greatestFiniteMagnitude))
        store.addLayoutManager(layout)
        layout.addTextContainer(container)
        container.widthTracksTextView = true
        let editor = MarkdownEditor(frame: NSRect(x: 0, y: 0, width: 720, height: 500), textContainer: container)
        editor.isRichText = false
        editor.allowsUndo = true
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticLinkDetectionEnabled = false
        editor.isHorizontallyResizable = false
        editor.isVerticallyResizable = true
        editor.autoresizingMask = [.width]
        editor.minSize = .zero
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.font = editor.writingFont
        editor.textColor = .textColor
        editor.backgroundColor = .textBackgroundColor
        editor.textContainerInset = NSSize(width: 28, height: 34)
        editor.usesFindBar = true
        editor.setAccessibilityLabel("Markdown document")
        return editor
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        let inset = max(20, (size.width - 700) / 2)
        if textContainerInset.width != inset {
            textContainerInset = NSSize(width: inset, height: 34)
        }
    }

    func schedulePaint() {
        revision += 1
        let ticket = revision
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
            guard let self, ticket == self.revision, !self.hasMarkedText() else { return }
            self.repaint()
        }
    }

    func repaint() {
        guard let store = textStorage else { return }
        let source = string
        let all = NSRange(location: 0, length: store.length)
        // Keep large text files editable rather than styling every paragraph
        // on the main thread. Incremental layout is outside this prototype.
        let spans = store.length <= 250_000 ? parse(source) : []
        markers = []
        store.beginEditing()
        store.setAttributes([.font: writingFont, .foregroundColor: NSColor.textColor], range: all)
        for span in spans {
            let r = span.range
            precondition(NSMaxRange(r) <= store.length)
            switch span.kind {
            case MM_MARK: markers.append(r)
            case MM_STRIKE: store.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: r)
            case MM_CODE: store.addAttribute(.backgroundColor, value: NSColor.quaternaryLabelColor, range: r)
            case MM_HEADING, MM_STRONG, MM_EMPHASIS:
                store.enumerateAttribute(.font, in: r) { value, run, _ in
                    var font = value as? NSFont ?? self.writingFont
                    if span.kind == MM_HEADING { font = NSFontManager.shared.convert(font, toSize: 21) }
                    let trait: NSFontTraitMask = span.kind == MM_EMPHASIS ? .italicFontMask : .boldFontMask
                    store.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: trait), range: run)
                }
            default: break
            }
        }
        store.endEditing()
        paintedLength = store.length
        laidOutRevision = revision
        lastLine = nil
        updateMarkerInk()
    }

    func updateMarkerInk() {
        guard laidOutRevision == revision, let layout = layoutManager, let store = textStorage else { return }
        let text = store.string as NSString
        let selection = selectedRange()
        guard text.length == paintedLength, selection.location != NSNotFound,
              NSMaxRange(selection) <= text.length else { return }
        let line = text.lineRange(for: selection)
        guard line != lastLine else { return }
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: NSRange(location: 0, length: text.length))
        for range in markers where NSIntersectionRange(line, range).length == 0 {
            layout.addTemporaryAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, forCharacterRange: range)
        }
        lastLine = line
    }

    @objc func boldMarkdown(_ sender: Any?) { toggle("**") }
    @objc func italicMarkdown(_ sender: Any?) { toggle("_") }

    private func toggle(_ mark: NSString) {
        let selected = selectedRange(), source = string as NSString
        let raw = source.substring(with: selected)
        let n = mark.length, end = NSMaxRange(selected)
        let wrapped = selected.location >= n && end + n <= source.length &&
            source.substring(with: NSRange(location: selected.location - n, length: n)) == mark as String &&
            source.substring(with: NSRange(location: end, length: n)) == mark as String
        let change = wrapped ? NSRange(location: selected.location - n, length: selected.length + 2*n) : selected
        let replacement = wrapped ? raw : (mark as String) + raw + (mark as String)
        // Use the normal text-input path so formatting is an undoable edit.
        breakUndoCoalescing()
        insertText(replacement, replacementRange: change)
        setSelectedRange(NSRange(location: change.location + (wrapped ? 0 : n), length: selected.length))
        breakUndoCoalescing()
    }
}
