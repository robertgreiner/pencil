import AppKit

// The reader is a disposable, non-editable view. Keep the editor alive behind
// it so its undo stack, selection and scroll position survive a reading break.
final class Workspace: NSWindowController, NSWindowDelegate {
    let editor = MarkdownEditor.make()
    let reader = MarkdownEditor.make()
    private(set) var mode = Mode.write
    private var zoom = 100
    private let writing = NSScrollView()
    private let reading = NSScrollView()
    private let modes = NSSegmentedControl(labels: Mode.allCases.map(\.title), trackingMode: .selectOne,
                                           target: nil, action: nil)
    private let tools = NSStackView()
    private let block = NSPopUpButton()
    private let compact = NSPopUpButton(frame: .zero, pullsDown: true)
    private let outline = NSPopUpButton(frame: .zero, pullsDown: true)
    private let status = NSTextField(labelWithString: "")
    private let sizeLabel = NSButton(title: "100%", target: nil, action: nil)
    private var visibleText: MarkdownEditor { mode == .read ? reader : editor }

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 880, height: 700),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.minSize = NSSize(width: 390, height: 320)
        window.center()
        window.delegate = self
        let content = window.contentView!
        let header = toolbar()
        let footer = statusBar()
        let top = NSBox(), bottom = NSBox()
        top.boxType = .separator
        bottom.boxType = .separator
        for view in [header, top, writing, reading, bottom, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            let inset: CGFloat = view === header || view === footer ? 16 : 0
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: inset),
                view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -inset)
            ])
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: content.topAnchor),
            header.heightAnchor.constraint(equalToConstant: 50),
            top.topAnchor.constraint(equalTo: header.bottomAnchor),
            bottom.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.heightAnchor.constraint(equalToConstant: 34),
            footer.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])
        for (scroll, view) in [(writing, editor), (reading, reader)] {
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.documentView = view
            NSLayoutConstraint.activate([
                scroll.topAnchor.constraint(equalTo: top.bottomAnchor),
                scroll.bottomAnchor.constraint(equalTo: bottom.topAnchor)
            ])
        }
        reader.isEditable = false
        reader.allowsUndo = false
        reading.isHidden = true
        editor.didPaint = { [weak self] in self?.updateStatus() }
        show(.write)
    }

    required init?(coder: NSCoder) { fatalError("No storyboard") }

    private func button(_ symbol: String, _ label: String, _ action: Selector) -> NSButton {
        let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: label)!
        let control = NSButton(image: icon, target: self, action: action)
        control.isBordered = false
        control.bezelStyle = .accessoryBarAction
        control.toolTip = label
        control.setAccessibilityLabel(label)
        control.widthAnchor.constraint(equalToConstant: 28).isActive = true
        control.heightAnchor.constraint(equalToConstant: 26).isActive = true
        return control
    }

    private func toolbar() -> NSStackView {
        modes.target = self
        modes.action = #selector(selectMode)
        modes.setAccessibilityLabel("Document view")
        modes.segmentStyle = .rounded
        for (i, hint) in ["Visual editor (⌘1)", "Markdown source (⌘2)", "Reading view (⌘3)"].enumerated() {
            modes.setToolTip(hint, forSegment: i)
        }
        compact.addItem(withTitle: "Format")
        compact.toolTip = "Format text"
        for (i, title) in MarkdownEditor.blocks.enumerated() {
            for menu in [block, compact] {
                menu.addItem(withTitle: title)
                let item = menu.lastItem!
                item.tag = i
                item.target = editor
                item.action = #selector(MarkdownEditor.changeBlock)
            }
        }
        block.setAccessibilityLabel("Paragraph style")
        block.toolTip = "Paragraph style"
        tools.addArrangedSubview(block)
        tools.spacing = 4
        compact.menu?.addItem(.separator())
        for (symbol, name, shortcut, kind, action) in [
            ("bold", "Bold", "⌘B", MM_STRONG, #selector(MarkdownEditor.boldMarkdown)),
            ("italic", "Italic", "⌘I", MM_EMPHASIS, #selector(MarkdownEditor.italicMarkdown)),
            ("strikethrough", "Strikethrough", "⇧⌘X", MM_STRIKE, #selector(MarkdownEditor.strikeMarkdown)),
            ("chevron.left.forwardslash.chevron.right", "Inline Code", "⇧⌘C", MM_CODE, #selector(MarkdownEditor.codeMarkdown)),
            ("link", "Add or Edit Link", "⌘K", MM_LINK, #selector(MarkdownEditor.linkMarkdown))
        ] {
            let control = button(symbol, "\(name) (\(shortcut))", action)
            control.target = editor
            control.tag = kind
            tools.addArrangedSubview(control)
            compact.addItem(withTitle: name)
            compact.lastItem?.target = editor
            compact.lastItem?.action = action
        }
        outline.setAccessibilityLabel("Jump to heading")
        let find = button("magnifyingglass", "Find (⌘F)", #selector(findText))
        let row = NSStackView(views: [modes, NSView(), tools, compact, outline, find])
        row.spacing = 12
        return row
    }

    private func statusBar() -> NSStackView {
        status.font = .systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        sizeLabel.target = self
        sizeLabel.action = #selector(resetSize)
        sizeLabel.isBordered = false
        sizeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        sizeLabel.toolTip = "Reset text size (⌘0)"
        sizeLabel.widthAnchor.constraint(equalToConstant: 48).isActive = true
        let row = NSStackView(views: [status, NSView(), button("minus", "Smaller text (⌘−)", #selector(smaller)),
                                      sizeLabel, button("plus", "Larger text (⌘+)", #selector(larger))])
        row.spacing = 2
        return row
    }

    func windowDidResize(_ notification: Notification) { updateControls() }

    private func updateControls() {
        let narrow = (window?.frame.width ?? 880) < 660
        tools.isHidden = mode == .read || narrow
        compact.isHidden = mode == .read || !narrow
        outline.isHidden = mode != .read || outline.numberOfItems < 2
    }

    func selectionChanged() {
        guard mode != .read, editor.current else { return }
        editor.updateMarkerInk()
        block.selectItem(at: editor.blockIndex)
        for case let button as NSButton in tools.arrangedSubviews {
            button.contentTintColor = editor.activeSpan(button.tag) == nil ? .labelColor : .controlAccentColor
        }
    }

    private func updateStatus() {
        guard !editor.plain else {
            status.stringValue = "Large file  ·  Plain text"
            return
        }
        let text = editor.string as NSString
        var destinations = IndexSet()
        for span in editor.spans where span.kind == MM_CLOSE {
            destinations.insert(integersIn: span.range.location..<NSMaxRange(span.range))
        }
        var words = 0
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: [.byWords, .substringNotRequired]) {
            _, range, _, _ in
            if !destinations.contains(range.location) { words += 1 }
        }
        let minutes = words == 0 ? 0 : (words + 219) / 220
        let count = words == 1 ? "1 word" : "\(words.formatted()) words"
        status.stringValue = "\(count)   ·   \(minutes) min read"
        selectionChanged()
    }

    private func buildOutline() {
        outline.removeAllItems()
        outline.addItem(withTitle: "Contents")
        let text = reader.string as NSString
        for span in reader.spans {
            guard let level = span.heading else { continue }
            let title = text.substring(with: span.range).trimmingCharacters(in: .whitespacesAndNewlines)
            let item = NSMenuItem(title: String(title.prefix(70)), action: #selector(jump), keyEquivalent: "")
            item.target = self
            item.tag = span.range.location
            item.indentationLevel = level - 1
            outline.menu?.addItem(item)
        }
    }

    @objc private func jump(_ sender: NSMenuItem) {
        let range = NSRange(location: sender.tag, length: 0)
        reader.setSelectedRange(range)
        if let layout = reader.layoutManager {
            let glyph = layout.glyphIndexForCharacter(at: range.location)
            let rect = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            reader.scroll(NSPoint(x: 0, y: min(rect.minY, max(0, reader.bounds.height - reading.contentSize.height))))
            reading.reflectScrolledClipView(reading.contentView)
        }
        window?.makeFirstResponder(reader)
    }

    @objc private func findText() {
        let item = NSMenuItem()
        item.tag = NSTextFinder.Action.showFindInterface.rawValue
        window?.makeFirstResponder(visibleText)
        visibleText.performTextFinderAction(item)
    }

    @objc private func selectMode() {
        if let next = Mode(rawValue: modes.selectedSegment) { show(next) }
    }
    @objc func switchMode(_ sender: NSMenuItem) {
        if let next = Mode(rawValue: sender.tag) { show(next) }
    }

    func show(_ next: Mode) {
        mode = next
        modes.selectedSegment = mode.rawValue
        reading.isHidden = mode != .read
        writing.isHidden = mode == .read
        let scale = CGFloat(zoom) / 100
        if mode == .read {
            if !editor.current { editor.repaint() }
            reader.display(.read, scale: scale, reading: editor.string)
            buildOutline()
            updateStatus()
        } else {
            editor.display(mode, scale: scale)
        }
        updateControls()
        window?.makeFirstResponder(visibleText)
    }

    @objc func larger() { resize(zoom + 10) }
    @objc func smaller() { resize(zoom - 10) }
    @objc func resetSize() { resize(100) }
    private func resize(_ percent: Int) {
        zoom = min(180, max(80, percent))
        sizeLabel.title = "\(zoom)%"
        visibleText.display(mode, scale: CGFloat(zoom) / 100)
    }
}
