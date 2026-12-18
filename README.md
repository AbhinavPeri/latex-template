# latex-template

A Nix flake template for LaTeX projects on macOS: a pinned full TeX Live
toolchain plus a small native PDF viewer that live-reloads without losing your
place.

## Use it

```sh
mkdir my-paper && cd my-paper
nix flake init -t ~/builds/latex-template
nix develop
make watch
```

## What you get

- **`texliveFull`** pinned by `flake.lock` — every CTAN package, no "file not
  found" surprises, byte-identical on any machine.
- **`latexmk`** in continuous mode, with biber and SyncTeX wired up.
- **TeXPreview**, a ~400-line PDFKit app built from source on first run. It
  reloads the PDF in place on every rebuild, preserving scroll position and
  zoom, and supports SyncTeX in both directions (⌘-click the PDF to open the
  source line; `make forward LINE=n` to jump the other way).
- Editor tasks for **VS Code** and **Zed**, and `texlab` for completion.

The viewer compiles with the system Swift toolchain rather than a Nix-provided
one — nixpkgs' darwin Swift can't link against the Apple SDK where PDFKit
lives. Xcode Command Line Tools are the only dependency outside the flake.

## Layout

```
template/
  flake.nix              pinned TeX Live + texlab dev shell
  .latexmkrc             engine, output dir, synctex, biber
  Makefile               watch / build / open / forward / clean
  main.tex, refs.bib     a demo document that exercises the toolchain
  scripts/               watch, preview launcher, forward search
  viewer/main.swift      the preview app
  .vscode/, .zed/        editor tasks and settings
```
