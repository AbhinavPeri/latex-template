#!/usr/bin/env bash
# Editor -> PDF jump.  usage: forward-search.sh <line> <file.tex> [column]
#
# Resolves the source position to a PDF rectangle with synctex and leaves it in
# a sentinel file that the running preview window picks up immediately.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
line="${1:?usage: forward-search.sh <line> <file.tex> [column]}"
file="${2:?usage: forward-search.sh <line> <file.tex> [column]}"
col="${3:-1}"
main="${MAIN:-main}"
pdf="$root/.build/$main.pdf"

[[ -f "$pdf" ]] || { echo "no PDF yet at $pdf" >&2; exit 1; }

if ! command -v synctex >/dev/null 2>&1; then
  echo "synctex not on PATH — run inside 'nix develop'" >&2
  exit 1
fi

out="$(synctex view -i "$line:$col:$file" -o "$pdf" 2>/dev/null || true)"

field() { awk -F: -v k="^$1:" '$0 ~ k { print $2; exit }' <<<"$out"; }

page="$(field Page)"; h="$(field h)"; v="$(field v)"
w="$(field W)";      ht="$(field H)"

if [[ -z "$page" || -z "$h" || -z "$v" ]]; then
  echo "synctex found no PDF position for $file:$line" >&2
  exit 1
fi

printf '%s %s %s %s %s\n' "$page" "$h" "$v" "${w:-100}" "${ht:-12}" \
  > "$root/.build/.texpreview-goto"
