import AppKit

@objc(VoltaDocument)
final class MarkdownDocument: NSDocument, NSTextViewDelegate {
    private var source = ""
    private var bom = false
    private(set) var editor: MarkdownEditor?
    override class var autosavesInPlace: Bool { true }

    override func read(from data: Data, ofType type: String) throws {
        let hasBOM = data.starts(with: [0xef, 0xbb, 0xbf])
        guard let decoded = String(data: hasBOM ? data.dropFirst(3) : data, encoding: .utf8) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadInapplicableStringEncodingError,
                          userInfo: [NSLocalizedDescriptionKey: "This file is not UTF-8 text. It has not been changed."])
        }
        source = decoded
        bom = hasBOM
        if let editor {
            editor.string = source
            editor.repaint()
        }
    }

    override func data(ofType type: String) throws -> Data {
        var bytes = bom ? Data([0xef, 0xbb, 0xbf]) : Data()
        bytes.append(contentsOf: source.utf8)
        return bytes
    }

    override func makeWindowControllers() {
        let view = MarkdownEditor.make()
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = view
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 640),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable],
                           backing: .buffered, defer: false)
        win.minSize = NSSize(width: 360, height: 240)
        win.contentView = scroll
        win.center()
        addWindowController(NSWindowController(window: win))
        editor = view
        view.string = source
        view.delegate = self
        view.repaint()
        win.makeFirstResponder(view)
    }

    func textDidChange(_ notification: Notification) {
        guard let editor else { return }
        source = editor.string
        editor.schedulePaint()
    }
    func textViewDidChangeSelection(_ notification: Notification) { editor?.updateMarkerInk() }
    func undoManager(for view: NSTextView) -> UndoManager? { undoManager }
}
