# latex-template

A LaTeX project skeleton: a pinned full TeX Live toolchain and a small native
macOS PDF viewer that live-reloads without losing your place.

This repo is simultaneously a working project and a template of itself, so you
can start a new paper either way.

## Starting a new project

**By cloning** — the repo root *is* the project:

```sh
git clone --depth 1 git@github.com:AbhinavPeri/latex-template.git my-paper
cd my-paper && rm -rf .git && git init
nix develop
make watch
```

**Or with Nix**, which skips the git dance:

```sh
mkdir my-paper && cd my-paper
nix flake init -t github:AbhinavPeri/latex-template
nix develop
make watch
```

On GitHub you can also mark the repo as a template repository and use
*Use this template* to get a fresh repo with no shared history.

## Commands

| Command | What it does |
| --- | --- |
| `make watch` | Continuous rebuild + live preview window |
| `make build` | Compile once to `.build/main.pdf` |
| `make open` | Open the preview window without a build loop |
| `make forward LINE=n` | Scroll the preview to a source line |
| `make stop` | Close the preview window |
| `make clean` / `distclean` | Remove intermediates / everything generated |

Build a different file with `make watch MAIN=paper`.

## The preview window

`TeXPreview` is a PDFKit app built from `viewer/main.swift` into `.build/` on
first use. It renders through the same framework Preview.app uses, so pages are
identical — but it reloads in place, preserving scroll position and zoom.

| Key | Action |
| --- | --- |
| ⌘-click in the PDF | Jump to the source line that produced it |
| ⌘+ / ⌘- | Zoom |
| ⌘0 / ⌘9 | Actual size / fit width |
| ⌘⇧I | Invert colors (night reading) |
| ⌘R | Force reload |
| ⌃⌘F | Full screen |

### Jumping from editor to PDF

`make forward LINE=120`, or run the *LaTeX: forward search* task — it's defined
for both VS Code (`.vscode/tasks.json`) and Zed (`.zed/tasks.json`). To bind a
key in VS Code, add to `keybindings.json`:

```json
{ "key": "cmd+alt+j", "command": "workbench.action.tasks.runTask",
  "args": "LaTeX: forward search" }
```

### A different editor for ⌘-click

VS Code, Cursor, and Zed are detected automatically. Otherwise:

```sh
export TEXPREVIEW_EDITOR='nvim --server /tmp/nvim.sock --remote +{line} {file}'
```

`{file}` and `{line}` are substituted.

## Adding packages

`texliveFull` ships every package on CTAN, so `\usepackage` just works. To trim
it, edit `flake.nix`:

```nix
tex = pkgs.texlive.combine {
  inherit (pkgs.texlive) scheme-medium tikz-cd biblatex siunitx;
};
```

## Switching engines

`.latexmkrc` sets the engine: `$pdf_mode = 1` (pdflatex), `4` (lualatex),
`5` (xelatex). Use 4 or 5 for system fonts via `fontspec`.

## How it fits together

`make watch` starts two independent processes. `latexmk -pvc` watches your
`.tex` sources and rewrites `.build/main.pdf`; the viewer watches that PDF and
knows nothing about LaTeX. They communicate only through the file.

The viewer watches the *directory*, since TeX replaces the PDF rather than
editing it, and retries briefly if it catches a half-written file. Forward
search works the same way: `scripts/forward-search.sh` resolves a source line to
a PDF rectangle with `synctex` and drops the coordinates in
`.build/.texpreview-goto`, which the existing watcher picks up. No daemon, no
ports.

## Requirements

Nix with flakes, plus Xcode Command Line Tools for the viewer
(`xcode-select --install`). Everything else comes from the flake.
`flake.lock` pins nixpkgs, so the toolchain is identical on any machine.
