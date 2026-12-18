import AppKit

final class MarkdownEditor: NSTextView, NSLayoutManagerDelegate {
    private(set) var mode = Mode.write
    private(set) var scale: CGFloat = 1
    private(set) var spans: [Span] = []
    private var markers = IndexSet()
    private var bullets = IndexSet()
    private var closings = IndexSet()
    private var focused = false
    private var dimParagraphs = false
    private var lastLine: NSRange?
    private var revision = 0
    private var painted = -1
    private var paintedLength = -1
    var didPaint: (() -> Void)?
    static let stylingLimit = 250_000
    var plain: Bool { (textStorage?.length ?? 0) > Self.stylingLimit }

    // TextKit 1 gives us a display-only glyph pass over unmodified Markdown.
    static func make() -> MarkdownEditor {
        let store = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(containerSize: NSSize(width: 720, height: CGFloat.greatestFiniteMagnitude))
        store.addLayoutManager(layout)
        layout.addTextContainer(container)
        container.widthTracksTextView = true
        let view = MarkdownEditor(frame: NSRect(x: 0, y: 0, width: 720, height: 500), textContainer: container)
        layout.delegate = view
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.backgroundColor = .textBackgroundColor
        view.usesFindBar = true
        view.setAccessibilityLabel("Markdown document")
        return view
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        updateMargins()
    }

    // Changing column width can reflow every paragraph above the viewport.
    // Keep a visible caret, or the middle of the page, anchored to the window.
    func keepingPlace(_ change: () -> Void) {
        let page = visibleRect
        guard let layout = layoutManager, let length = textStorage?.length,
              length > 0, page.height > 0 else { change(); return }
        func lineY(_ index: Int) -> CGFloat {
            let glyph = layout.glyphIndexForCharacter(at: min(index, length - 1))
            return textContainerOrigin.y + layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).midY
        }
        let caret = selectedRange().location
        let trackCaret = isEditable && caret <= length && (page.minY...page.maxY).contains(lineY(caret))
        let anchor = trackCaret ? caret : characterIndexForInsertion(at: NSPoint(x: page.midX, y: page.midY))
        let offset = lineY(anchor) - page.midY
        change()
        let half = visibleRect.height / 2
        let y = lineY(anchor)
        let keepTop = page.minY == 0 && (!trackCaret || y < visibleRect.height - 20)
        let target = y - half - min(max(offset, 20 - half), half - 20)
        scroll(NSPoint(x: 0, y: keepTop ? 0 : max(0, target)))
    }

    func setFocus(_ enabled: Bool, dim: Bool) {
        guard focused != enabled || dimParagraphs != (enabled && dim) else { return }
        focused = enabled
        dimParagraphs = enabled && dim
        let all = NSRange(location: 0, length: textStorage?.length ?? 0)
        layoutManager?.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
        lastLine = nil
        updateMargins()
        updateInk()
    }

    override func cancelOperation(_ sender: Any?) {
        if let workspace = window?.windowController as? Workspace, workspace.focused,
           !hasMarkedText(), enclosingScrollView?.isFindBarVisible != true {
            workspace.toggleFocus()
        } else {
            super.cancelOperation(sender)
        }
    }

    private func updateMargins() {
        let measure: CGFloat = focused ? 620 : (mode == .read ? 640 : (mode == .source ? 740 : 680))
        let inset = NSSize(width: max(20, (frame.width - measure * min(scale, 1.2)) / 2),
                           height: focused ? 60 : (mode == .read ? 46 : 36))
        if textContainerInset != inset { textContainerInset = inset }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if mode != .source, current {
            NSColor.controlAccentColor.withAlphaComponent(0.55).setFill()
            for span in spans where span.kind == MM_QUOTE {
                guard let layout = layoutManager, let container = textContainer else { continue }
                var quoted = span.range
                if let opening = markers.rangeView.first(where: { $0.contains(quoted.location) }) {
                    let start = min(opening.upperBound, NSMaxRange(quoted))
                    quoted = NSRange(location: start, length: NSMaxRange(quoted) - start)
                }
                guard quoted.length > 0 else { continue }
                let glyphs = layout.glyphRange(forCharacterRange: quoted, actualCharacterRange: nil)
                let box = layout.boundingRect(forGlyphRange: glyphs, in: container)
                let bar = NSRect(x: textContainerOrigin.x + 6, y: textContainerOrigin.y + box.minY + 2,
                                 width: 3, height: max(0, box.height - 4))
                if dirtyRect.intersects(bar) { NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5).fill() }
            }
        }
        if string.isEmpty && !hasMarkedText() {
            let hint = mode == .read ? "Nothing to read yet." : "Start writing…"
            hint.draw(at: NSPoint(x: textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 0),
                                  y: textContainerOrigin.y),
                      withAttributes: [.font: Typography(mode: mode, scale: scale).font,
                                       .foregroundColor: NSColor.placeholderTextColor])
        }
    }

    func display(_ mode: Mode, scale: CGFloat, reading source: String? = nil) {
        let switchingToWrite = self.mode == .source && mode == .write
        self.mode = mode
        self.scale = scale
        backgroundColor = mode == .read ? NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(srgbRed: 0.12, green: 0.12, blue: 0.125, alpha: 1)
                : NSColor(srgbRed: 0.993, green: 0.987, blue: 0.966, alpha: 1)
        } : .textBackgroundColor
        enclosingScrollView?.backgroundColor = backgroundColor
        isEditable = mode != .read
        allowsUndo = isEditable
        setAccessibilityLabel(mode == .read ? "Reading view" : "Markdown document")
        updateMargins()
        if let source {
            if source.utf16.count > Self.stylingLimit {
                string = source
                spans = []
            } else {
                let rendered = Markdown(source, reading: true)
                string = rendered.text
                spans = rendered.spans
            }
        }
        repaint()
        if switchingToWrite {
            let selection = selectedRange()
            setSelectedRange(visibleSelection(from: selection, to: selection))
        }
    }

    func schedulePaint() {
        revision += 1
        let ticket = revision
        // Update small drafts before the next display pass. Coalesce longer
        // ones and never restyle text during an input-method composition.
        let delay = (textStorage?.length ?? 0) < 16_000 ? 0.0 : 0.08
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, ticket == self.revision, !self.current, !self.hasMarkedText() else { return }
            self.repaint()
        }
    }

    var current: Bool { painted == revision && paintedLength == textStorage?.length }

    func repaint() {
        guard let store = textStorage else { return }
        let all = NSRange(location: 0, length: store.length)
        if mode != .read {
            spans = plain ? [] : Markdown(string, reading: false).spans
        }
        let type = Typography(mode: plain && mode != .read ? .source : mode, scale: scale)
        painted = revision
        paintedLength = store.length
        lastLine = nil
        markers.removeAll()
        closings.removeAll()
        bullets.removeAll()
        if mode == .write {
            for span in spans {
                if span.kind == MM_OPEN || span.kind == MM_CLOSE {
                    let range = span.range.location..<NSMaxRange(span.range)
                    markers.insert(integersIn: range)
                    if span.kind == MM_CLOSE { closings.insert(integersIn: range) }
                } else if span.kind == MM_BULLET {
                    bullets.insert(span.range.location)
                }
            }
        }
        layoutManager?.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
        store.beginEditing()
        store.setAttributes(type.base, range: all)
        type.apply(spans, to: store)
        store.endEditing()
        typingAttributes = type.base
        layoutManager?.invalidateGlyphs(forCharacterRange: all, changeInLength: 0, actualCharacterRange: nil)
        updateInk()
        needsDisplay = true
        didPaint?()
    }

    // Null glyphs occupy no width. The underlying characters remain available
    // to native selection, undo, the source view and the document serializer.
    func layoutManager(_ manager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties props: UnsafePointer<NSLayoutManager.GlyphProperty>,
                       characterIndexes chars: UnsafePointer<Int>, font: NSFont, forGlyphRange r: NSRange) -> Int {
        guard mode == .write, current, !markers.isEmpty || !bullets.isEmpty, r.length > 0 else { return 0 }
        let indices = chars[0]..<(chars[r.length - 1] + 1)
        guard markers.intersects(integersIn: indices) || bullets.intersects(integersIn: indices) else { return 0 }
        var properties = Array(UnsafeBufferPointer(start: props, count: r.length))
        var output = Array(UnsafeBufferPointer(start: glyphs, count: r.length))
        for i in 0..<r.length {
            if markers.contains(chars[i]) { properties[i].insert(.null) }
            if bullets.contains(chars[i]) {
                var dot: UniChar = 0x2022
                CTFontGetGlyphsForCharacters(font, &dot, &output[i], 1)
            }
        }
        manager.setGlyphs(output, properties: properties, characterIndexes: chars, font: font, forGlyphRange: r)
        return r.length
    }

    // Temporary ink composes with syntax styling without touching the undo
    // stack. Keep every paragraph intersecting a selection at full contrast.
    func updateInk() {
        guard dimParagraphs || mode == .source, current, let layout = layoutManager else { return }
        let text = string as NSString
        let selection = selectedRange()
        guard selection.location != NSNotFound, NSMaxRange(selection) <= text.length else { return }
        let line = text.paragraphRange(for: selection)
        guard line != lastLine else { return }
        lastLine = line
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: NSRange(location: 0, length: text.length))
        if dimParagraphs {
            let end = NSMaxRange(line)
            for range in [NSRange(location: 0, length: line.location),
                          NSRange(location: end, length: text.length - end)] where range.length > 0 {
                layout.addTemporaryAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, forCharacterRange: range)
            }
            return
        }
        for span in spans where span.kind == MM_OPEN || span.kind == MM_CLOSE {
            if NSIntersectionRange(line, span.range).length == 0 {
                layout.addTemporaryAttribute(.foregroundColor, value: NSColor.secondaryLabelColor,
                                             forCharacterRange: span.range)
            }
        }
    }

    // Arrow keys must not stop inside a hidden URL or delimiter.
    func visibleSelection(from old: NSRange, to proposed: NSRange) -> NSRange {
        let i = proposed.location
        guard mode == .write, current, i != NSNotFound, NSMaxRange(proposed) <= paintedLength else { return proposed }
        func boundary(_ offset: Int, forward: Bool) -> Int {
            guard offset > 0, offset < paintedLength, markers.contains(offset), markers.contains(offset - 1),
                  let run = markers.rangeView.first(where: { $0.contains(offset) }) else { return offset }
            return forward ? run.upperBound : run.lowerBound
        }
        if proposed.length == 0 {
            return NSRange(location: boundary(i, forward: old.location <= i), length: 0)
        }
        let start = boundary(i, forward: i >= old.location)
        let end = boundary(NSMaxRange(proposed), forward: NSMaxRange(proposed) > NSMaxRange(old))
        return NSRange(location: start, length: max(0, end - start))
    }

    // AppKit can include a hidden opening or closing delimiter when selecting
    // the visible word. Keep *both* delimiters when replacing the label, or
    // neither when deleting it. A selection across a whole span stays intact.
    var editingRange: NSRange {
        var range = selectedRange()
        guard mode == .write, current, range.length > 0,
              markers.intersects(integersIn: range.location..<NSMaxRange(range)) else { return range }
        for (open, close) in zip(spans, spans.dropFirst()) where open.kind == MM_OPEN && close.kind == MM_CLOSE {
            let whole = NSUnionRange(open.range, close.range)
            let label = NSRange(location: NSMaxRange(open.range),
                                length: close.range.location - NSMaxRange(open.range))
            let overlap = NSIntersectionRange(range, whole)
            if overlap.length == 0 || overlap == whole { continue }
            if overlap == range {
                let inner = NSIntersectionRange(range, label)
                if inner.length > 0 { range = inner }
            } else if NSIntersectionRange(range, label) == label {
                range = NSUnionRange(range, whole)
            }
        }
        return range
    }

    // At a formatting boundary, delete a visible composed character, never
    // a single bracket or part of the hidden destination of a link.
    private func deleteVisible(backward: Bool) -> Bool {
        guard mode == .write, isEditable, !hasMarkedText(), !plain else { return false }
        if !current { repaint() }
        let selection = selectedRange()
        var target = editingRange
        if target.length == 0 {
            var i = target.location - (backward ? 1 : 0)
            if i >= 0, markers.contains(i), let run = markers.rangeView.first(where: { $0.contains(i) }) {
                if backward && !closings.contains(i),
                   let prefix = spans.first(where: { $0.kind == MM_OPEN && NSMaxRange($0.range) == target.location }),
                   ["#", ">"].contains((string as NSString).substring(with: prefix.range).prefix(1)) {
                    target = prefix.range
                } else {
                    i = backward ? run.lowerBound - 1 : run.upperBound
                }
            }
            if target.length == 0 {
                guard i >= 0, i < paintedLength else { return true }
                target = (string as NSString).rangeOfComposedCharacterSequence(at: i)
            }
        }
        // Remove the wrapper as well if the last letter of a label is gone.
        while target.location > 0, markers.contains(target.location - 1), closings.contains(NSMaxRange(target)),
              let open = spans.first(where: { $0.kind == MM_OPEN && NSMaxRange($0.range) == target.location }),
              let close = spans.first(where: { $0.kind == MM_CLOSE && $0.range.location == NSMaxRange(target) }) {
            target = NSUnionRange(open.range, close.range)
        }
        if target == selection || (selection.length == 0 && target.length == 1 &&
            target.location == selection.location - (backward ? 1 : 0)) { return false }
        super.insertText("", replacementRange: target)
        return true
    }

    override func deleteBackward(_ sender: Any?) {
        if !deleteVisible(backward: true) { super.deleteBackward(sender) }
    }

    override func deleteForward(_ sender: Any?) {
        if !deleteVisible(backward: false) { super.deleteForward(sender) }
    }

    // A space or Return after a formatted word belongs outside its closing
    // delimiter. Inserting it just inside would turn **word** into **word **.
    override func insertText(_ value: Any, replacementRange range: NSRange) {
        let selection = selectedRange()
        if mode == .write, !hasMarkedText(), range.location == NSNotFound || range == selection {
            if !current && selection.length > 0 { repaint() }
            if selection.length > 0, editingRange != selection {
                let target = editingRange
                super.insertText(value, replacementRange: target)
                return
            }
            if selection.length == 0, let text = value as? String, text.first?.isWhitespace == true {
                if !current { repaint() }
                guard let end = closings.rangeView.first(where: { $0.contains(selection.location) })?.upperBound else {
                    super.insertText(value, replacementRange: range)
                    return
                }
                super.insertText(value, replacementRange: NSRange(location: end, length: 0))
                setSelectedRange(NSRange(location: end + text.utf16.count, length: 0))
                return
            }
        }
        super.insertText(value, replacementRange: range)
    }

    override func insertNewline(_ sender: Any?) {
        let range = selectedRange()
        let text = string as NSString
        if mode == .write && range.length == 0 {
            let line = text.lineRange(for: range)
            let before = text.substring(with: NSRange(location: line.location, length: range.location - line.location))
            if let prefix = before.range(of: #"^ *(?:[-*+]|>) +"#, options: .regularExpression),
               !spans.contains(where: { $0.kind == MM_BLOCK && NSLocationInRange(range.location, $0.range) }) {
                if prefix.upperBound == before.endIndex {
                    insertText("", replacementRange: NSRange(location: line.location, length: before.utf16.count))
                } else {
                    insertText("\n" + before[prefix], replacementRange: range)
                }
                return
            }
        }
        super.insertNewline(sender)
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if [#selector(boldMarkdown), #selector(italicMarkdown), #selector(codeMarkdown),
            #selector(strikeMarkdown), #selector(linkMarkdown), #selector(changeBlock)].contains(item.action) {
            return isEditable
        }
        return super.validateMenuItem(item)
    }

    override func mouseDown(with event: NSEvent) {
        if mode != .read && current && event.modifierFlags.contains(.command) {
            let point = convert(event.locationInWindow, from: nil)
            let index = characterIndexForInsertion(at: point)
            if let span = spans.first(where: { $0.kind == MM_LINK && NSLocationInRange(index, $0.range) }),
               let url = webLink(span.value) {
                NSWorkspace.shared.open(url)
                return
            }
        }
        super.mouseDown(with: event)
    }
}
