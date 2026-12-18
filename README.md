<img align="right" src="native/Pencil.svg" width="104" alt="Pencil app icon">

# Pencil

A native Markdown editor for macOS. **Write in the file, not beside a preview.**

Open a draft in **Write** and edit the formatted text directly. Choose **Source** to see the Markdown, or **Read** to put the editing tools away. Switching views never rewrites the file. It stays ordinary UTF-8 text.

![A book-swap invitation in Pencil. “Be prepared to discuss your selection” is crossed out beside its replacement, “Tell us why you picked it.”](docs/pencil.png)

## Take it for a spin

You’ll need a Mac, Apple’s Command Line Tools (or Xcode), and a current stable [Rust toolchain](https://rustup.rs/). Pencil builds from source; there’s no notarized download yet.

```sh
git clone https://github.com/robertgreiner/pencil.git
cd pencil
./build.sh
open -a "$PWD/build/Pencil.app" examples/book-swap.md
```

In **Write**, select a few words and press ⌘B. Switch to **Source** to see the asterisks. The Markdown marks fade when you leave the line. In **Read**, the same draft appears in larger serif type with a shorter line length and more room between paragraphs.

Press Esc to reveal the toolbar. Use the style menu for headings, quotes and bullet lists. Return continues a list or quote; Return on an empty item ends it. On narrow windows the formatting tools move into **Format**.

Click a web or email link in **Read**, or ⌘-click it while editing. Use **Contents** to jump to a heading in **Read**. The footer shows the word count, estimated reading time and text size.

### Focus and commands

Pencil starts in **Focus** with a narrower page and no toolbar or footer. Move the pointer to the top of the screen to reveal the menu bar. Press **Esc** to leave Focus or **⇧⌘F** to toggle it.

In Write and Source, Pencil dims paragraphs outside your selection. Turn off **View → Dim Other Paragraphs in Focus** to keep the whole page at full contrast. Read never dims the text. Pencil remembers both choices for new windows, even after you quit.

Press **⌘K** to search for a command or option, even in Focus. Try `heading 2`, `dark`, or `zoom`. Use ↑ and ↓ to select a result, then Return to run it. In Read, search for a heading to jump there. Esc closes the palette without running anything.

### One command for a draft

To run **`pencil`** from Terminal, link the bundled launcher from the project folder. Make sure `~/.local/bin` is on your PATH.

```sh
mkdir -p "$HOME/.local/bin"
ln -s "$PWD/build/Pencil.app/Contents/Helpers/pencil" "$HOME/.local/bin/pencil"
```

Then, from any directory:

```sh
pencil draft.md            # Open the file, or create it if it doesn’t exist
pencil "First draft.md"    # Spaces are fine
pencil                    # Bring Pencil forward
```

The parent folder must exist. The launcher doesn’t truncate existing files or change your default Markdown editor. If you move the app, update the symlink.

## At the keyboard

| Shortcut | What it does |
| --- | --- |
| ⌘N / ⌘O | Start a draft / open a file |
| ⌘1 / ⌘2 / ⌘3 | Write / Source / Read |
| ⌘B / ⌘I | Toggle bold / italic |
| ⇧⌘X / ⇧⌘C | Toggle strikethrough / inline code |
| ⇧⌘F | Toggle Focus mode |
| ⌘K | Open or close the command palette |
| ⇧⌘K | Add, edit or remove a link |
| ⌘= / ⌘− / ⌘0 | Enlarge, shrink or reset text size |
| ⌘F / ⌥⌘F | Find / find and replace |
| ⌘Z / ⇧⌘Z | Undo / redo |
| ⌘S | Save the Markdown source |

Write hides common Markdown marks without removing them. For literal syntax, link destinations or exact text replacements, use Source. Read renders lists, task boxes, quotes and code blocks without loading remote images or executing HTML. Files over 250,000 UTF-16 units use plain text instead of live formatting.

## How it’s built

Rust uses [pulldown-cmark](https://github.com/pulldown-cmark/pulldown-cmark) to find Markdown spans and translate byte offsets into the UTF-16 ranges used by TextKit. Swift and AppKit handle the writing surface, native find bar, undo, and document saves. The reader uses the same parser to make a read-only copy. There’s no browser engine.

Run `./build.sh --test` to build the app, test the parser and launcher, and exercise a real Mac document through editing, undo, saving, and reopening.

## Credits and license

Inspired by [DHH’s Omawrite](https://github.com/omacom/omawrite) and [Peter Mukhortov’s Write](https://github.com/mukhortov/write). Pencil is a separate implementation, not a fork. Its source is [MIT licensed](LICENSE); its dependencies retain their own licenses.
