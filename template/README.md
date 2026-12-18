# LaTeX project

A pinned, full TeX Live toolchain plus a native macOS live-preview window.

## Quick start

```sh
nix develop      # or `direnv allow` once, then it's automatic
make watch
```

A preview window opens and stays in sync with every save. Edit `main.tex`.

## Commands

| Command | What it does |
| --- | --- |
| `make watch` | Continuous rebuild + live preview window |
| `make build` | Compile once to `.build/main.pdf` |
| `make open` | Open the preview window without a build loop |
| `make stop` | Close the preview window |
| `make clean` | Remove build intermediates |
| `make distclean` | Remove `.build/` entirely, including the compiled viewer |

Build a different file with `make watch MAIN=paper`.

## The preview window

`TeXPreview` is a small PDFKit app built from `viewer/main.swift` on first use.
It renders pages through the same framework Preview.app uses, so output is
identical — but it reloads in place without losing your scroll position.

| Key | Action |
| --- | --- |
| ⌘-click in the PDF | Jump to the source line that produced it |
| ⌘+ / ⌘- | Zoom |
| ⌘0 / ⌘9 | Actual size / fit width |
| ⌘⇧I | Invert colors (night reading) |
| ⌘R | Force reload |
| ⌃⌘F | Full screen |

### Jumping from editor to PDF

```sh
make forward LINE=120
```

Bound as a task in both editors:

- **VS Code** — run *LaTeX: forward search* from the command palette. To bind a
  key, add to your `keybindings.json`:
  ```json
  { "key": "cmd+alt+j", "command": "workbench.action.tasks.runTask",
    "args": "LaTeX: forward search" }
  ```
- **Zed** — `task: spawn` → *LaTeX: forward search*.

### Using a different editor for ⌘-click

VS Code, Cursor, and Zed are detected automatically. Override with:

```sh
export TEXPREVIEW_EDITOR='nvim --server /tmp/nvim.sock --remote-send "<cmd>e +{line} {file}<cr>"'
```

`{file}` and `{line}` are substituted.

## Adding packages

The environment ships `texliveFull` — every package on CTAN — so `\usepackage`
should simply work. To trim it down, edit `flake.nix`:

```nix
tex = pkgs.texlive.combine {
  inherit (pkgs.texlive) scheme-medium tikz-cd biblatex siunitx;
};
```

## Switching engines

Set the engine in `.latexmkrc` (`$pdf_mode = 1` pdflatex, `4` lualatex,
`5` xelatex). XeLaTeX and LuaLaTeX are needed for system fonts via `fontspec`.

## Reproducing elsewhere

`flake.lock` pins nixpkgs, so the toolchain is byte-identical on any machine.
`nix build` produces the PDF in a sandbox without touching your shell.

## Requirements

Nix with flakes, and Xcode Command Line Tools for the viewer (`xcode-select
--install`). Everything else comes from the flake.
