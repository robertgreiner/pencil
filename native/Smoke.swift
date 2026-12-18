import AppKit

// Runs without showing a window. Tests the actual app bundle, Rust/Swift
// boundary, responder-chain editor and AppKit document infrastructure.
func smokeTest() throws {
    installMenus(NSApp)
    let controller = NSDocumentController.shared
    let type = "net.daringfireball.markdown"
    // Do not read or change the writer's preferences when testing a build.
    let suite = "PencilSmoke.\(UUID().uuidString)"
    let preferences = UserDefaults(suiteName: suite)!
    defer { preferences.removePersistentDomain(forName: suite) }
    let doc = try controller.makeUntitledDocument(ofType: type) as! MarkdownDocument
    doc.preferences = preferences
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("Draft.md")
    let original = "# First\r\n\r\n🦀 café and `code` [here](https://example.org)\r\n"
    let bytes = Data([0xef, 0xbb, 0xbf]) + Data(original.utf8)
    try bytes.write(to: file)
    try doc.read(from: file, ofType: type)
    doc.makeWindowControllers()
    defer { doc.close() }
    let editor = doc.editor!
    precondition(editor.string == original)
    let untouched = try doc.data(ofType: type)
    precondition(untouched == bytes)
    let workspace = doc.workspace!
    let layout = editor.layoutManager!
    func hidden(_ index: Int) -> Bool {
        layout.ensureLayout(for: editor.textContainer!)
        return layout.propertyForGlyph(at: layout.glyphIndexForCharacter(at: index)).contains(.null)
    }
    let url = (original as NSString).range(of: "https://example.org")
    precondition(editor.mode == .write && editor.isEditable && hidden(0) && hidden(url.location))
    workspace.show(.source)
    precondition(!hidden(0) && !hidden(url.location))
    editor.setSelectedRange(NSRange(location: url.location + 3, length: 0))
    workspace.show(.write)
    precondition(editor.selectedRange().location == NSMaxRange(url) + 1)
    precondition(!doc.isDocumentEdited)
    let selection = (original as NSString).range(of: "café")
    editor.setSelectedRange(selection)
    // Exercise the actual menu equivalents without making a window key on CI.
    let shortcuts = NSMenu()
    for item in NSApp.mainMenu!.items.compactMap(\.submenu).flatMap(\.items)
        where ["k", "f"].contains(item.keyEquivalent.lowercased()) {
        let copy = item.copy() as! NSMenuItem
        if let action = item.action, workspace.responds(to: action) { copy.target = workspace }
        shortcuts.addItem(copy)
    }
    let window = workspace.window!
    func shortcut(_ letter: String, code: UInt16, flags: NSEvent.ModifierFlags = .command) {
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                  timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                  context: nil, characters: letter, charactersIgnoringModifiers: letter,
                                  isARepeat: false, keyCode: code)!
        precondition(shortcuts.performKeyEquivalent(with: key))
    }
    let enter = #selector(NSResponder.insertNewline(_:))
    let escape = #selector(NSResponder.cancelOperation(_:))
    func search(_ query: String) -> NSTextView {
        shortcut("k", code: 40)
        let field = workspace.palette!.search.currentEditor() as! NSTextView
        field.insertText(query, replacementRange: NSRange(location: NSNotFound, length: 0))
        return field
    }
    func dimmed(_ index: Int) -> Bool {
        layout.temporaryAttribute(.foregroundColor, atCharacterIndex: index, effectiveRange: nil) != nil
    }
    let content = window.contentView!
    content.layoutSubtreeIfNeeded()
    precondition(workspace.focused && workspace.dimParagraphs)
    precondition(editor.enclosingScrollView!.frame == content.bounds)
    shortcut("F", code: 3, flags: [.command, .shift])
    precondition(!workspace.focused && editor.enclosingScrollView!.frame.height < content.bounds.height)
    let normalInset = editor.textContainerInset
    shortcut("F", code: 3, flags: [.command, .shift])
    precondition(workspace.focused && editor.textContainerInset.height > normalInset.height)
    precondition(dimmed(2) && !dimmed(selection.location))
    editor.setSelectedRange(NSRange(location: 2, length: 0))
    precondition(!dimmed(2) && dimmed(selection.location))
    editor.setSelectedRange(NSUnionRange(NSRange(location: 2, length: 0), selection))
    precondition(!dimmed(2) && !dimmed(selection.location))
    editor.setSelectedRange(selection)
    let field = search("FoCuS")
    precondition(workspace.palette!.results.first?.title == "Exit Focus Mode")
    field.doCommand(by: #selector(NSResponder.moveDown(_:)))
    field.doCommand(by: enter)
    precondition(workspace.focused && !workspace.dimParagraphs && !dimmed(2))
    let empty = search("no such command")
    empty.doCommand(by: enter)
    precondition(workspace.palette!.results.isEmpty)
    empty.doCommand(by: escape)
    precondition(workspace.palette == nil && workspace.focused && window.firstResponder === editor)
    editor.doCommand(by: escape)
    precondition(!workspace.focused && editor.textContainerInset == normalInset)
    let next = Workspace(preferences: UserDefaults(suiteName: suite)!)
    precondition(!next.focused && !next.dimParagraphs)
    next.toggleFocus()
    precondition(Workspace(preferences: preferences).focused && !workspace.focused)
    search("dark theme").doCommand(by: enter)
    precondition(window.appearance?.name == .darkAqua)
    search("system appearance").doCommand(by: enter)
    precondition(window.appearance == nil && editor.selectedRange() == selection)
    precondition(!doc.isDocumentEdited && !doc.undoManager!.canUndo && editor.string == original)
    search("bold").doCommand(by: enter)
    precondition(editor.string.contains("🦀 **café**"))
    precondition(editor.selectedRange().length == selection.length)
    editor.repaint()
    precondition(editor.textStorage!.string == editor.string)
    let formatted = editor.selectedRange()
    let font = editor.textStorage!.attribute(.font, at: formatted.location, effectiveRange: nil) as! NSFont
    precondition(NSFontManager.shared.traits(of: font).contains(.boldFontMask))
    precondition(hidden(formatted.location - 1))
    search("read").doCommand(by: enter)
    let reader = workspace.reader
    search("focus").doCommand(by: enter)
    precondition(workspace.focused && workspace.mode == .read)
    let jump = search("jump first")
    precondition(workspace.palette!.results.count == 1)
    jump.doCommand(by: enter)
    precondition(window.firstResponder === reader && reader.selectedRange().location == 0)
    let unavailable = search("bold")
    precondition(workspace.palette!.results.isEmpty)
    unavailable.doCommand(by: escape)
    reader.doCommand(by: escape)
    precondition(!workspace.focused)
    precondition(!reader.isEditable && reader.string == "First\n🦀 café and code here\n")
    let label = (reader.string as NSString).range(of: "here")
    let link = reader.textStorage!.attribute(.link, at: label.location, effectiveRange: nil) as? URL
    precondition(link?.absoluteString == "https://example.org")
    precondition(webLink("file:///tmp/draft") == nil && webLink("javascript:alert(1)") == nil)
    workspace.larger()
    precondition(reader.scale > 1 && !reader.isEditable)
    workspace.resetSize()
    let duringRead = try doc.data(ofType: type)
    precondition(duringRead == Data([0xef, 0xbb, 0xbf]) + Data(editor.string.utf8))
    workspace.show(.source)
    precondition(editor.selectedRange() == formatted)
    let ink = editor.layoutManager!
    precondition(ink.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) != nil)
    editor.setSelectedRange(NSRange(location: 0, length: 0))
    editor.updateInk()
    precondition(ink.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) == nil)
    let star = (editor.string as NSString).range(of: "**café").location
    precondition(ink.temporaryAttribute(.foregroundColor, atCharacterIndex: star, effectiveRange: nil) != nil)
    let manager = doc.undoManager!
    // AppKit posts document change notifications on the event loop.
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.15))
    precondition(manager.canUndo, "The document has no undo action after formatting")
    precondition(doc.isDocumentEdited, "Formatting failed to mark the document dirty")
    manager.undo()
    precondition(editor.string == original)
    let reverted = try doc.data(ofType: type)
    precondition(reverted == bytes)
    manager.redo()
    workspace.show(.read)
    let output = dir.appendingPathComponent("Output.md")
    var didSave = false, saveError: Error?
    doc.save(to: output, ofType: type, for: .saveAsOperation) { error in
        saveError = error
        didSave = true
    }
    let deadline = Date(timeIntervalSinceNow: 10)
    while !didSave && Date() < deadline { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02)) }
    if let saveError { throw saveError }
    precondition(didSave && !doc.isDocumentEdited, "The native document save never completed")
    let reopened = try controller.makeDocument(withContentsOf: output, ofType: type) as! MarkdownDocument
    let saved = try reopened.data(ofType: type)
    precondition(saved == Data([0xef, 0xbb, 0xbf]) + Data(editor.string.utf8))
    reopened.close()
    do {
        try doc.read(from: Data([0xff]), ofType: type)
        preconditionFailure("Accepted invalid UTF-8")
    } catch {
        let retained = try doc.data(ofType: type)
        precondition(retained == saved)
    }
    workspace.show(.write)
    let endOfLink = NSMaxRange((editor.string as NSString).range(of: "(https://example.org)"))
    editor.setSelectedRange(NSRange(location: endOfLink, length: 0))
    editor.deleteBackward(nil)
    precondition(editor.string.contains("[her](https://example.org)"))
    let partial = (editor.string as NSString).range(of: "[her")
    editor.setSelectedRange(partial)
    editor.insertText("there", replacementRange: NSRange(location: NSNotFound, length: 0))
    precondition(editor.string.contains("[there](https://example.org)"))
    editor.selectAll(nil)
    editor.insertText("- one", replacementRange: editor.selectedRange())
    editor.insertNewline(nil)
    precondition(editor.string == "- one\n- ")
    editor.insertNewline(nil)
    precondition(editor.string == "- one\n")
    print("Mac smoke test passed: Focus, commands, Write, Source, Read, links, format, undo/redo, UTF-8/BOM/CRLF, save/reopen.")
}
