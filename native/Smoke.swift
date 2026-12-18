import AppKit

// Runs without showing a window. Tests the actual app bundle, Rust/Swift
// boundary, responder-chain editor and AppKit document infrastructure.
func smokeTest() throws {
    installMenus(NSApp)
    let controller = NSDocumentController.shared
    let type = "net.daringfireball.markdown"
    let doc = try controller.makeUntitledDocument(ofType: type) as! MarkdownDocument
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("Draft.md")
    let original = "# First\r\n\r\n🦀 café and `code`\r\n"
    let bytes = Data([0xef, 0xbb, 0xbf]) + Data(original.utf8)
    try bytes.write(to: file)
    try doc.read(from: file, ofType: type)
    doc.makeWindowControllers()
    defer { doc.close() }
    let editor = doc.editor!
    precondition(editor.string == original)
    let untouched = try doc.data(ofType: type)
    precondition(untouched == bytes)
    let selection = (original as NSString).range(of: "café")
    editor.setSelectedRange(selection)
    editor.boldMarkdown(nil)
    precondition(editor.string.contains("🦀 **café**"))
    precondition(editor.selectedRange().length == selection.length)
    editor.repaint()
    precondition(editor.textStorage!.string == editor.string)
    let ink = editor.layoutManager!
    precondition(ink.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) != nil)
    editor.setSelectedRange(NSRange(location: 0, length: 0))
    editor.updateMarkerInk()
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
    print("Mac smoke test passed: document registration, UTF-8/BOM/CRLF, format, undo/redo, save/reopen.")
}
