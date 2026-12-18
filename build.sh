#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
cargo build --release --locked
app="build/Pencil.app"
# Keep the launcher apart from Pencil on case-insensitive filesystems.
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp native/Info.plist "$app/Contents/"
cp native/Pencil.icns "$app/Contents/Resources/"
cp target/release/pencil "$app/Contents/Helpers/pencil"
codesign --force --sign - "$app/Contents/Helpers/pencil"
swiftc -O -module-name PencilEditor -import-objc-header native/Core.h native/*.swift \
  target/release/libpencil_editor.a -o "$app/Contents/MacOS/Pencil"
codesign --force --sign - "$app"
# Finder can reuse a previous icon when only files inside the bundle change.
touch "$app"
if [[ "${1:-}" == "--test" ]]; then
  cargo test --locked
  usage=$("$app/Contents/Helpers/pencil" --help)
  [[ "$usage" == "Usage: pencil "* ]]
  "$app/Contents/MacOS/Pencil" --smoke-test
fi
printf 'Built %s/%s\n' "$PWD" "$app"
