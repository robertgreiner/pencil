import AppKit

final class PencilMenu: NSMenu {
    var commands: [PaletteCommand] = []
}

struct PaletteCommand {
    let item: NSMenuItem
    let symbol: String
    let keywords: String
    let editing: Bool
    var title: String
    var checked = false

    init(item: NSMenuItem, symbol: String, keywords: String = "", editing: Bool = false) {
        self.item = item
        self.symbol = symbol
        self.keywords = keywords
        self.editing = editing
        title = item.title
    }

    var shortcut: String {
        guard !item.keyEquivalent.isEmpty else { return "" }
        let flags = item.keyEquivalentModifierMask
        return (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "")
            + item.keyEquivalent.uppercased()
    }

    func matches(_ words: [Substring]) -> Bool {
        let text = "\(title) \(item.menu?.title ?? "") \(keywords) \(shortcut)".lowercased()
        return words.allSatisfy { text.contains($0) }
    }
}

private final class CommandRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        NSColor.controlAccentColor.withAlphaComponent(0.16).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 1), xRadius: 7, yRadius: 7).fill()
    }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

// Keep the keyboard in the search field even when a row is clicked.
private final class CommandTable: NSTableView {
    override var acceptsFirstResponder: Bool { false }

    override func mouseDown(with event: NSEvent) {
        let index = row(at: convert(event.locationInWindow, from: nil))
        if index >= 0 { selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false) }
    }

    override func mouseUp(with event: NSEvent) {
        if selectedRow >= 0 && selectedRow == row(at: convert(event.locationInWindow, from: nil)) {
            sendAction(action, to: target)
        }
    }
}

// An overlay in the document window keeps the text selection and the normal
// responder chain intact. The search field never edits the draft.
final class CommandPalette: NSView, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    let search = NSTextField()
    private let table = CommandTable()
    private let empty = NSTextField(labelWithString: "No matching commands")
    private let count = NSTextField(labelWithString: "")
    private var cardHeight: NSLayoutConstraint!
    private let commands: [PaletteCommand]
    private(set) var results: [PaletteCommand] = []
    var finish: ((NSMenuItem?) -> Void)?

    init(commands: [PaletteCommand], frame: NSRect) {
        self.commands = commands
        super.init(frame: frame)
        setAccessibilityLabel("Command palette")
        let card = NSBox()
        card.boxType = .custom
        card.fillColor = .windowBackgroundColor
        card.cornerRadius = 15
        card.borderWidth = 1
        card.borderColor = .separatorColor
        card.contentViewMargins = .zero
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 22
        shadow.shadowOffset = NSSize(width: 0, height: -6)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.2)
        card.shadow = shadow
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)

        search.placeholderString = "Search commands and options"
        search.setAccessibilityLabel("Search commands and options")
        search.font = .systemFont(ofSize: 16)
        search.isBordered = false
        search.drawsBackground = false
        search.focusRingType = .none
        search.usesSingleLineMode = true
        search.delegate = self
        let glass = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)!)
        glass.contentTintColor = .secondaryLabelColor
        let close = NSButton(title: "Esc", target: self, action: #selector(dismiss))
        close.controlSize = .small
        close.setAccessibilityLabel("Close command palette")
        let header = NSStackView(views: [glass, search, close])
        header.spacing = 10
        let rule = NSBox()
        rule.boxType = .separator

        let list = NSScrollView()
        list.drawsBackground = false
        list.hasVerticalScroller = true
        list.autohidesScrollers = true
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("commands"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.headerView = nil
        table.rowHeight = 38
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .regular
        table.style = .plain
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.setAccessibilityLabel("Commands")
        list.documentView = table
        empty.textColor = .secondaryLabelColor
        let hint = NSTextField(labelWithString: "↑↓  Select      ↩  Run")
        for label in [hint, count] {
            label.font = .systemFont(ofSize: 12)
            label.textColor = .secondaryLabelColor
        }
        let footer = NSStackView(views: [hint, NSView(), count])
        let body = card.contentView!
        for view in [header, rule, list, empty, footer] {
            view.translatesAutoresizingMaskIntoConstraints = false
            body.addSubview(view)
        }
        let width = card.widthAnchor.constraint(equalToConstant: 540)
        cardHeight = card.heightAnchor.constraint(equalToConstant: 400)
        // Keep the search field stationary as results narrow. In a small
        // window, shrink the list before letting the card resize the window.
        let topInset = min(76, max(16, frame.height - 420))
        let position = card.topAnchor.constraint(equalTo: topAnchor, constant: topInset)
        width.priority = NSLayoutConstraint.Priority(100)
        cardHeight.priority = NSLayoutConstraint.Priority(100)
        position.priority = NSLayoutConstraint.Priority(80)
        NSLayoutConstraint.activate([
            width, cardHeight, position,
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -32),
            card.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 16),
            card.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -16),
            header.topAnchor.constraint(equalTo: body.topAnchor),
            header.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -14),
            header.heightAnchor.constraint(equalToConstant: 54),
            rule.topAnchor.constraint(equalTo: header.bottomAnchor),
            rule.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            list.topAnchor.constraint(equalTo: rule.bottomAnchor, constant: 8),
            list.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 18),
            footer.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -18),
            footer.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            footer.heightAnchor.constraint(equalToConstant: 36),
            list.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 8),
            list.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -8),
            empty.centerXAnchor.constraint(equalTo: list.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: list.centerYAnchor)
        ])
        filter()
    }

    required init?(coder: NSCoder) { fatalError("No storyboard") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.16).setFill()
        dirtyRect.fill()
    }

    override func mouseDown(with event: NSEvent) { dismiss() }
    @objc func dismiss() { finish?(nil) }

    func controlTextDidChange(_ notification: Notification) { filter() }
    private func filter() {
        let words = search.stringValue.lowercased().split(whereSeparator: { $0.isWhitespace })
        results = words.isEmpty ? commands : commands.filter { $0.matches(words) }
        table.reloadData()
        empty.isHidden = !results.isEmpty
        count.stringValue = results.count == 1 ? "1 command" : "\(results.count) commands"
        cardHeight.constant = 100 + CGFloat(min(8, max(1, results.count))) * table.rowHeight
        select(0)
    }

    private func select(_ row: Int) {
        guard !results.isEmpty else { return }
        let next = (row + results.count) % results.count
        table.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        table.scrollRowToVisible(next)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(moveUp(_:)), #selector(insertBacktab(_:)): select(table.selectedRow - 1)
        case #selector(moveDown(_:)), #selector(insertTab(_:)): select(table.selectedRow + 1)
        case #selector(insertNewline(_:)): run(table.selectedRow)
        case #selector(cancelOperation(_:)): dismiss()
        default: return false
        }
        return true
    }

    @objc private func clicked() { run(table.selectedRow) }
    private func run(_ row: Int) {
        guard results.indices.contains(row) else { return }
        finish?(results[row].item)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        CommandRow()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let command = results[row]
        let image = NSImageView()
        image.image = NSImage(systemSymbolName: command.symbol, accessibilityDescription: nil)
        image.contentTintColor = .secondaryLabelColor
        image.widthAnchor.constraint(equalToConstant: 22).isActive = true
        let title = NSTextField(labelWithString: command.title)
        title.font = .systemFont(ofSize: 14, weight: .medium)
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let keys = NSTextField(labelWithString: (command.checked ? "✓  " : "") + command.shortcut)
        keys.textColor = .secondaryLabelColor
        let row = NSStackView(views: [image, title, NSView(), keys])
        row.edgeInsets = NSEdgeInsets(top: 0, left: 9, bottom: 0, right: 12)
        row.spacing = 9
        return row
    }
}
