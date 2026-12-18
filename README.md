# Volta

A native Markdown editor for macOS. **Write in the file, not beside a preview.**

Open a draft and start typing. Headings and emphasis take shape in place. On the line you’re editing, the Markdown marks stay easy to see; when you move on, they fade. The file on disk is still ordinary UTF-8 text.

![The Stair open in Volta. Heading hashes and the asterisks around “volta” are lighter than the words.](docs/volta.png)

## Take it for a spin

You’ll need a Mac, Apple’s Command Line Tools (or Xcode), and a current stable [Rust toolchain](https://rustup.rs/). Volta builds from source; there’s no notarized download yet.

```sh
git clone https://github.com/robertgreiner/volta.git
cd volta
./build.sh
open -a "$PWD/build/Volta.app" examples/the-stair.md
```

Move the cursor between the poem and its margin note. Watch the asterisks, not the words.

### One command for a draft

Volta comes with a launcher called **`pencil`**. If `~/.local/bin` is on your PATH, link it once from the project folder:

```sh
mkdir -p "$HOME/.local/bin"
ln -s "$PWD/build/Volta.app/Contents/MacOS/pencil" "$HOME/.local/bin/pencil"
```

Then, from any directory:

```sh
pencil draft.md            # Open the file, or create it if it doesn’t exist
pencil "First draft.md"    # Spaces are fine
pencil                    # Bring Volta forward
```

The parent folder must exist. The launcher doesn’t truncate existing files or change your default Markdown editor. If you move the app, update the symlink.

## At the keyboard

| Shortcut | What it does |
| --- | --- |
| ⌘N / ⌘O | Start a draft / open a file |
| ⌘B / ⌘I | Wrap the selection in bold / italic Markdown |
| ⌘F / ⌥⌘F | Find / find and replace |
| ⌘Z / ⇧⌘Z | Undo / redo |
| ⌘S | Save the Markdown source |

Volta styles headings, emphasis, strikethrough, and inline code. Other Markdown stays editable as written. Large documents (over 250,000 UTF-16 units) switch to plain editing instead of restyling on every pause.

## Why “Volta”?

A *volta* is a turn in a poem’s thought or feeling. In [**The Stair**](examples/the-stair.md), the turn comes in the third line:

> I used to curse the stair that creaked  
> each time you came home late.  
> Last night it creaked in the empty house.  
> I called your name before I caught myself.

What used to wake the speaker in annoyance now wakes them in hope.

## How it’s built

Rust uses [pulldown-cmark](https://github.com/pulldown-cmark/pulldown-cmark) to find Markdown spans and translate byte offsets into the UTF-16 ranges used by TextKit. Swift and AppKit handle the writing surface, native find bar, undo, and document saves. There’s no browser engine or separate rendering pane.

Run `./build.sh --test` to build the app, test the parser and launcher, and exercise a real Mac document through editing, undo, saving, and reopening.

## Credits and license

Inspired by [DHH’s Omawrite](https://github.com/omacom/omawrite) and [Peter Mukhortov’s Write](https://github.com/mukhortov/write). Volta is a separate implementation, not a fork. Its source is [MIT licensed](LICENSE); its dependencies retain their own licenses.
