#!/usr/bin/env bash
# Continuous build + live preview.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
main="${1:-main}"
pdf="$root/.build/$main.pdf"

bash "$root/scripts/preview.sh" "$pdf"

echo "  watching $main.tex — preview window is live, Ctrl-C to stop"
echo ""
exec latexmk -pdf -pvc -view=none "$main.tex"
