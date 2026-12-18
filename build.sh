#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
cargo build --release --locked
app="build/Volta.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp native/Info.plist "$app/Contents/"
cp native/Volta.icns "$app/Contents/Resources/"
cp target/release/pencil "$app/Contents/MacOS/pencil"
codesign --force --sign - "$app/Contents/MacOS/pencil"
swiftc -O -module-name VoltaEditor -import-objc-header native/Core.h native/*.swift \
  target/release/libvolta_editor.a -o "$app/Contents/MacOS/Volta"
codesign --force --sign - "$app"
if [[ "${1:-}" == "--test" ]]; then
  cargo test --locked
  "$app/Contents/MacOS/Volta" --smoke-test
fi
printf 'Built %s/%s\n' "$PWD" "$app"
