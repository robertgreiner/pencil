import AppKit

// Establish standard responder-chain menus without a storyboard.
func installMenus(_ app: NSApplication) {
    let bar = NSMenu()
    func menu(_ title: String) -> NSMenu {
        let item = NSMenuItem()
        let menu = NSMenu(title: title)
        item.submenu = menu
        bar.addItem(item)
        return menu
    }
    @discardableResult
    func item(_ menu: NSMenu, _ title: String, _ action: String, _ key: String,
              _ flags: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let i = menu.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        i.keyEquivalentModifierMask = flags
        return i
    }
    let main = menu("Pencil")
    item(main, "About Pencil", "orderFrontStandardAboutPanel:", "")
    main.addItem(.separator())
    item(main, "Hide Pencil", "hide:", "h")
    item(main, "Quit Pencil", "terminate:", "q")
    let file = menu("File")
    item(file, "New", "newDocument:", "n")
    item(file, "Open…", "openDocument:", "o")
    file.addItem(.separator())
    item(file, "Close", "performClose:", "w")
    item(file, "Save", "saveDocument:", "s")
    item(file, "Save As…", "saveDocumentAs:", "s", [.command, .shift])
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
    ] { item(edit, name, "performTextFinderAction:", key, flags).tag = tag.rawValue }
    let format = menu("Format")
    item(format, "Bold", "boldMarkdown:", "b")
    item(format, "Italic", "italicMarkdown:", "i")
    item(format, "Strikethrough", "strikeMarkdown:", "x", [.command, .shift])
    item(format, "Inline Code", "codeMarkdown:", "c", [.command, .shift])
    item(format, "Add or Edit Link…", "linkMarkdown:", "k")
    let view = menu("View")
    for mode in Mode.allCases {
        item(view, mode.title, "switchMode:", String(mode.rawValue + 1)).tag = mode.rawValue
    }
    view.addItem(.separator())
    item(view, "Larger Text", "larger", "=")
    item(view, "Smaller Text", "smaller", "-")
    item(view, "Actual Size", "resetSize", "0")
    view.addItem(.separator())
    item(view, "Enter Full Screen", "toggleFullScreen:", "f", [.command, .control])
    let window = menu("Window")
    item(window, "Minimize", "performMiniaturize:", "m")
    app.windowsMenu = window
    app.mainMenu = bar
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { true }
}
