#!/usr/bin/env bash
# Opens the live preview window for a PDF, reusing an already-running instance.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pdf="${1:?usage: preview.sh <file.pdf>}"
[[ "$pdf" = /* ]] || pdf="$root/$pdf"

app="$(bash "$root/viewer/build.sh")"
bin="$app/Contents/MacOS/TeXPreview"

if pgrep -f "MacOS/TeXPreview $pdf\$" >/dev/null 2>&1; then
  open -a "$app" 2>/dev/null || true   # already watching this file; just raise it
  exit 0
fi

# Pin the synctex binary from this dev shell so reverse search keeps working
# regardless of how the app's environment is inherited.
if command -v synctex >/dev/null 2>&1; then
  export TEXPREVIEW_SYNCTEX="$(command -v synctex)"
fi

mkdir -p "$(dirname "$pdf")"
nohup env TEXPREVIEW_DEBUG="${TEXPREVIEW_DEBUG:-}" "$bin" "$pdf" >"${TEXPREVIEW_LOG:-/dev/null}" 2>&1 &
