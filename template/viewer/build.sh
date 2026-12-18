#!/usr/bin/env bash
# Compiles the live-preview viewer into a proper .app bundle.
#
# This deliberately uses the *system* Swift toolchain rather than a Nix-provided
# one: nixpkgs' darwin Swift can't link cleanly against the Apple SDK, and PDFKit
# is only available there. Requires Xcode or the Command Line Tools.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(dirname "$here")"
app="$root/.build/TeXPreview.app"
bin="$app/Contents/MacOS/TeXPreview"
src="$here/main.swift"

if [[ -x "$bin" && "$bin" -nt "$src" ]]; then
  echo "$app"
  exit 0
fi

# A Nix dev shell points SDKROOT/DEVELOPER_DIR at a nixpkgs SDK stub that ships
# no Swift standard library, and injects CFLAGS that confuse the Apple driver.
# Reach past all of it to the real Xcode toolchain.
unset SDKROOT DEVELOPER_DIR MACOSX_DEPLOYMENT_TARGET
unset NIX_CFLAGS_COMPILE NIX_LDFLAGS NIX_CFLAGS_LINK CPATH LIBRARY_PATH

if ! /usr/bin/xcrun --find swiftc >/dev/null 2>&1; then
  echo "error: no Swift toolchain found. Install the Xcode Command Line Tools:" >&2
  echo "         xcode-select --install" >&2
  exit 1
fi

DEVELOPER_DIR="$(/usr/bin/xcode-select -p)"; export DEVELOPER_DIR
SDKROOT="$(/usr/bin/xcrun --sdk macosx --show-sdk-path)"; export SDKROOT

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>                <string>TeXPreview</string>
  <key>CFBundleDisplayName</key>         <string>TeXPreview</string>
  <key>CFBundleExecutable</key>          <string>TeXPreview</string>
  <key>CFBundleIdentifier</key>          <string>local.texpreview</string>
  <key>CFBundlePackageType</key>         <string>APPL</string>
  <key>CFBundleShortVersionString</key>  <string>1.0</string>
  <key>CFBundleIconFile</key>            <string>AppIcon</string>
  <key>NSPrincipalClass</key>            <string>NSApplication</string>
  <key>NSHighResolutionCapable</key>     <true/>
  <key>LSApplicationCategoryType</key>   <string>public.app-category.productivity</string>
  <key>LSUIElement</key>                 <false/>
</dict>
</plist>
PLIST

/usr/bin/xcrun swiftc -swift-version 5 -O "$src" -o "$bin" \
  -framework AppKit -framework PDFKit -framework CoreImage

# Ad-hoc signature: enough for a locally built app, no notarization needed since
# it never passes through Gatekeeper quarantine.
codesign --force --sign - "$app" >/dev/null 2>&1 || true

touch "$app"
echo "$app"
