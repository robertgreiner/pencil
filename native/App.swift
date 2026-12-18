import AppKit

// Establish standard responder-chain menus without a storyboard.
func installMenus(_ app: NSApplication) {
    let bar = PencilMenu()
    func menu(_ title: String) -> NSMenu {
        let item = NSMenuItem()
        let menu = NSMenu(title: title)
        item.submenu = menu
        bar.addItem(item)
        return menu
    }
    @discardableResult
    func item(_ menu: NSMenu, _ title: String, _ action: String, _ key: String,
              _ flags: NSEvent.ModifierFlags = .command, icon: String? = nil,
              keywords: String = "", editing: Bool = false) -> NSMenuItem {
        // AppKit matches letters by case. A lowercase "k" with the Shift
        // mask alone can still claim ⌘K before the View menu sees it.
        let equivalent = flags.contains(.shift) ? key.uppercased() : key
        let i = menu.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: equivalent)
        i.keyEquivalentModifierMask = flags
        if let icon {
            bar.commands.append(PaletteCommand(item: i, symbol: icon, keywords: keywords, editing: editing))
        }
        return i
    }
    let main = menu("Pencil")
    item(main, "About Pencil", "orderFrontStandardAboutPanel:", "")
    main.addItem(.separator())
    item(main, "Hide Pencil", "hide:", "h")
    item(main, "Quit Pencil", "terminate:", "q")
    let file = menu("File")
    item(file, "New", "newDocument:", "n", icon: "square.and.pencil", keywords: "file draft document")
    item(file, "Open…", "openDocument:", "o", icon: "folder", keywords: "file document")
    file.addItem(.separator())
    item(file, "Close", "performClose:", "w")
    item(file, "Save", "saveDocument:", "s", icon: "square.and.arrow.down", keywords: "file")
    item(file, "Save As…", "saveDocumentAs:", "s", [.command, .shift], icon: "doc.on.doc", keywords: "file copy")
    let edit = menu("Edit")
    item(edit, "Undo", "undo:", "z")
    item(edit, "Redo", "redo:", "z", [.command, .shift])
    edit.addItem(.separator())
    for (name, key) in [("Cut", "x"), ("Copy", "c"), ("Paste", "v"), ("Select All", "a")] {
        item(edit, name, name == "Select All" ? "selectAll:" : name.lowercased() + ":", key)
    }
    edit.addItem(.separator())
    for (name, key, tag, flags) in [
        ("Find…", "f", NSTextFinder.Action.showFindInterface, NSEvent.ModifierFlags.command),
        ("Find Next", "g", .nextMatch, .command),
        ("Find Previous", "g", .previousMatch, [.command, .shift]),
        ("Find and Replace…", "f", .showReplaceInterface, [.command, .option])
    ] {
        let replace = tag == .showReplaceInterface
        item(edit, name, "performTextFinderAction:", key, flags, icon: "magnifyingglass",
             keywords: "search", editing: replace).tag = tag.rawValue
    }
    let format = menu("Format")
    item(format, "Bold", "boldMarkdown:", "b", icon: "bold", editing: true)
    item(format, "Italic", "italicMarkdown:", "i", icon: "italic", editing: true)
    item(format, "Strikethrough", "strikeMarkdown:", "x", [.command, .shift], icon: "strikethrough", editing: true)
    item(format, "Inline Code", "codeMarkdown:", "c", [.command, .shift],
         icon: "chevron.left.forwardslash.chevron.right", editing: true)
    item(format, "Add or Edit Link…", "linkMarkdown:", "k", [.command, .shift],
         icon: "link", keywords: "url remove hyperlink", editing: true)
    format.addItem(.separator())
    for (index, title) in MarkdownEditor.blocks.enumerated() {
        item(format, title, "changeBlock:", "", [], icon: "textformat",
             keywords: (1...3).contains(index) ? "paragraph style h\(index)" : "paragraph style",
             editing: true).tag = index
    }
    let view = menu("View")
    item(view, "Command Palette…", "togglePalette", "k")
    view.addItem(.separator())
    item(view, "Focus Mode", "toggleFocus", "f", [.command, .shift], icon: "viewfinder",
         keywords: "distraction free zen hide toolbar")
    item(view, "Dim Other Paragraphs in Focus", "toggleDimming", "", [], icon: "text.alignleft",
         keywords: "highlight fade focus settings options", editing: true)
    view.addItem(.separator())
    for mode in Mode.allCases {
        let symbol = ["pencil", "chevron.left.forwardslash.chevron.right", "book"][mode.rawValue]
        let terms = ["visual wysiwyg edit", "markdown raw edit", "reading preview"][mode.rawValue]
        item(view, mode.title, "switchMode:", String(mode.rawValue + 1), icon: symbol,
             keywords: "mode \(terms)").tag = mode.rawValue
    }
    view.addItem(.separator())
    item(view, "Larger Text", "larger", "=", icon: "plus.magnifyingglass", keywords: "zoom in increase font size")
    item(view, "Smaller Text", "smaller", "-", icon: "minus.magnifyingglass", keywords: "zoom out decrease font size")
    item(view, "Actual Size", "resetSize", "0", icon: "textformat.size", keywords: "zoom reset font 100%")
    view.addItem(.separator())
    for (index, title) in ["System Appearance", "Light Appearance", "Dark Appearance"].enumerated() {
        item(view, title, "chooseAppearance:", "", [], icon: ["circle.lefthalf.filled", "sun.max", "moon"][index],
             keywords: "theme options settings mode").tag = index
    }
    view.addItem(.separator())
    item(view, "Enter Full Screen", "toggleFullScreen:", "f", [.command, .control],
         icon: "arrow.up.left.and.arrow.down.right", keywords: "fullscreen")
    // The palette shares the menu's actions, tags and key equivalents.
    bar.commands = [view, format, edit, file].flatMap { group in bar.commands.filter { $0.item.menu === group } }
    let window = menu("Window")
    item(window, "Minimize", "performMiniaturize:", "m")
    app.windowsMenu = window
    app.mainMenu = bar
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { true }
}
