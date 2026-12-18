import AppKit

extension MarkdownEditor {
    @objc func boldMarkdown(_ sender: Any?) { toggle(MM_STRONG, "**", "Bold text") }
    @objc func italicMarkdown(_ sender: Any?) { toggle(MM_EMPHASIS, "_", "Italic text") }
    @objc func strikeMarkdown(_ sender: Any?) { toggle(MM_STRIKE, "~~", "Strikethrough") }
    @objc func codeMarkdown(_ sender: Any?) { toggle(MM_CODE, "`", "Code") }

    func activeSpan(_ kind: Int) -> Span? {
        let range = editingRange
        return spans.first {
            $0.kind == kind && $0.range.location <= range.location && NSMaxRange(range) <= NSMaxRange($0.range)
        }
    }

    private func replaceSelection(_ range: NSRange, with replacement: String, selecting selection: NSRange) {
        guard isEditable else { return }
        breakUndoCoalescing()
        insertText(replacement, replacementRange: range)
        breakUndoCoalescing()
        repaint()
        setSelectedRange(selection)
        scrollRangeToVisible(selection)
        window?.makeFirstResponder(self)
    }

    private func toggle(_ kind: Int, _ mark: String, _ placeholder: String) {
        guard isEditable else { return }
        if !current { repaint() }
        let selected = editingRange, source = string as NSString
        if let span = activeSpan(kind),
           let opening = spans.first(where: { $0.kind == MM_OPEN && $0.range.location == span.range.location }) {
            let inner = NSRange(location: NSMaxRange(opening.range), length: span.range.length - 2 * opening.range.length)
            replaceSelection(span.range, with: source.substring(with: inner),
                             selecting: NSRange(location: span.range.location, length: inner.length))
            return
        }
        let value = selected.length == 0 ? placeholder : source.substring(with: selected)
        let delimiter = kind == MM_CODE && value.contains("`") ? "``" : mark
        let offset = selected.location + delimiter.utf16.count
        replaceSelection(selected, with: delimiter + value + delimiter,
                         selecting: NSRange(location: offset, length: value.utf16.count))
    }

    static let blocks = ["Body", "Heading 1", "Heading 2", "Heading 3", "Bullet list", "Quote"]

    private func prefix(_ line: String) -> String {
        if let range = line.range(of: #"^ {0,3}(?:#{1,6}|[-*+]|>)[ \t]+"#, options: .regularExpression) {
            return String(line[range])
        }
        return ""
    }

    var blockIndex: Int {
        let source = string as NSString
        let line = source.substring(with: source.lineRange(for: selectedRange()))
        let mark = prefix(line).trimmingCharacters(in: .whitespaces)
        if mark.hasPrefix("#") { return min(3, mark.count) }
        return mark == ">" ? 5 : (mark.isEmpty ? 0 : 4)
    }

    @objc func changeBlock(_ sender: NSMenuItem) {
        guard isEditable else { return }
        let prefixToUse = ["", "# ", "## ", "### ", "- ", "> "][sender.tag]
        let source = string as NSString, selected = selectedRange()
        let line = source.lineRange(for: selected)
        let original = source.substring(with: line)
        let old = prefix(original)
        var result = ""
        // Keep CRLF and the final line terminator exactly as written.
        original.enumerateSubstrings(in: original.startIndex..., options: [.byLines, .substringNotRequired]) {
            _, content, enclosing, _ in
            let raw = String(original[content])
            let rest = raw.dropFirst(self.prefix(raw).count)
            if !raw.isEmpty || original == original[enclosing] {
                result += prefixToUse + rest
            }
            result += original[content.upperBound..<enclosing.upperBound]
        }
        if original.isEmpty { result = prefixToUse }
        let cursor = selected.length == 0
            ? NSRange(location: max(line.location, selected.location - old.utf16.count) + prefixToUse.utf16.count, length: 0)
            : NSRange(location: line.location, length: result.utf16.count)
        replaceSelection(line, with: result, selecting: cursor)
    }

    @objc func linkMarkdown(_ sender: Any?) {
        guard isEditable, let window else { return }
        if !current { repaint() }
        let source = string as NSString
        let existing = activeSpan(MM_LINK)
        let labelRange = existing?.range ?? editingRange
        var replacement = labelRange
        if existing != nil, let suffix = spans.first(where: {
            $0.kind == MM_CLOSE && $0.range.location == NSMaxRange(labelRange)
        }) {
            replacement = NSUnionRange(NSRange(location: labelRange.location - 1, length: 1), suffix.range)
        }
        let sheet = NSAlert()
        sheet.messageText = existing == nil ? "Add Link" : "Edit Link"
        sheet.informativeText = "Enter a web address or mailto: link."
        let label = NSTextField(string: source.substring(with: labelRange))
        let address = NSTextField(string: existing?.value ?? "")
        label.placeholderString = "Link text"
        address.placeholderString = "https://example.com"
        label.setAccessibilityLabel("Link text")
        address.setAccessibilityLabel("Address")
        let fields = NSStackView(views: [label, address])
        fields.orientation = .vertical
        fields.alignment = .width
        fields.widthAnchor.constraint(equalToConstant: 300).isActive = true
        fields.setFrameSize(fields.fittingSize)
        label.nextKeyView = address
        sheet.accessoryView = fields
        sheet.addButton(withTitle: existing == nil ? "Add Link" : "Save")
        sheet.addButton(withTitle: "Cancel")
        if existing != nil { sheet.addButton(withTitle: "Remove Link") }
        sheet.window.initialFirstResponder = label.stringValue.isEmpty ? label : address
        func show() {
            sheet.beginSheetModal(for: window) { [weak self] response in
                guard let self, response != .alertSecondButtonReturn, self.string == source as String else { return }
                let url = address.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                let name = label.stringValue.isEmpty ? url : label.stringValue
                let remove = response == .alertThirdButtonReturn
                if !remove && webLink(url) == nil {
                    sheet.informativeText = "Use an address starting with https://, http:// or mailto:."
                    show()
                    return
                }
                let target = url.replacingOccurrences(of: " ", with: "%20")
                    .replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
                self.replaceSelection(replacement, with: remove ? name : "[\(name)](\(target))",
                                      selecting: NSRange(location: replacement.location + (remove ? 0 : 1),
                                                         length: name.utf16.count))
            }
        }
        show()
    }
}
