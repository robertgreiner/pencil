import AppKit

@objc(PencilDocument)
final class MarkdownDocument: NSDocument, NSTextViewDelegate {
    private var source = ""
    private var bom = false
    var preferences = UserDefaults.standard
    private(set) weak var workspace: Workspace?
    var editor: MarkdownEditor? { workspace?.editor }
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
            if workspace?.mode == .read { workspace?.show(.read) }
        }
    }

    override func data(ofType type: String) throws -> Data {
        var bytes = bom ? Data([0xef, 0xbb, 0xbf]) : Data()
        bytes.append(contentsOf: source.utf8)
        return bytes
    }

    override func makeWindowControllers() {
        let controller = Workspace(preferences: preferences)
        addWindowController(controller)
        workspace = controller
        let view = controller.editor
        view.string = source
        view.delegate = self
        view.repaint()
        controller.window?.makeFirstResponder(view)
    }

    func textDidChange(_ notification: Notification) {
        guard let editor else { return }
        source = editor.string
        editor.schedulePaint()
        if workspace?.mode == .read { workspace?.show(.read) }
    }
    func textViewDidChangeSelection(_ notification: Notification) { workspace?.selectionChanged() }

    func textView(_ textView: NSTextView, willChangeSelectionFromCharacterRange old: NSRange,
                  toCharacterRange proposed: NSRange) -> NSRange {
        editor?.visibleSelection(from: old, to: proposed) ?? proposed
    }
    func undoManager(for view: NSTextView) -> UndoManager? { undoManager }
}
