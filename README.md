# latex-template

A LaTeX project skeleton: a pinned full TeX Live toolchain and live preview in
Zed via [TeXpresso](https://github.com/let-def/texpresso), wired up
automatically by the dev shell.

This repo is simultaneously a working project and a template of itself, so you
can start a new paper either way.

## Starting a new project

**By cloning** — the repo root *is* the project:

```sh
git clone --depth 1 git@github.com:AbhinavPeri/latex-template.git my-paper
cd my-paper && rm -rf .git && git init && git add -A && git commit -m "init"
direnv allow
```

The `git commit` matters: flakes only read git-tracked files, so `nix develop`
fails with *"Path 'flake.nix' is not tracked by Git"* until something is
committed.

**Or with Nix**, which skips the git dance:

```sh
mkdir my-paper && cd my-paper
nix flake init -t github:AbhinavPeri/latex-template
direnv allow     # or: nix develop
```

## Commands

| Command | What it does |
| --- | --- |
| `make build` | Compile to `.build/main.pdf` |
| `make export` | Build, then copy the PDF to `./main.pdf` for sharing |
| `make zed-setup` | Re-point Zed's TeXpresso extension (the dev shell does this for you) |
| `make clean` / `distclean` | Remove intermediates / everything generated |

`nix build` compiles the PDF in a sandbox without touching your shell.

## Live preview

Install the [TeXpresso extension](https://zed.dev/extensions/texpresso) in Zed
alongside the LaTeX extension, then open the project. The preview updates on
save and follows your cursor, recompiling incrementally rather than rerunning
the whole document.

Nothing to configure. The dev shell runs `scripts/zed-setup.sh`, which writes
`.build/bin/texpresso` — a wrapper with this flake's TeX Live and fontconfig
paths baked in — and points `.zed/settings.json` at it. The wrapper is
necessary: Zed spawns language servers with its own environment, so the bare
binary fails with `cannot find kpsewhich`. It regenerates itself after
`nix flake update`, and rewrites nothing when paths are unchanged.

If the preview doesn't appear on first open, run *editor: restart language
server* from the command palette.

### Engine note

TeXpresso uses **XeTeX**; `make build` uses whatever `.latexmkrc` specifies
(pdflatex by default). Output is equivalent for most documents, but set
`$pdf_mode = 5` if you want preview and final build to match exactly.

For the same reason `main.tex` guards microtype behind `\ifPDFTeX` —
TeXpresso's patched engine raises phantom errors on it.

## Adding packages

`texliveFull` ships every package on CTAN, so `\usepackage` just works. To trim
the ~7GB closure, edit `flake.nix`:

```nix
pkgs.texlive.combine {
  inherit (pkgs.texlive) scheme-medium tikz-cd biblatex siunitx;
}
```

## Requirements

Nix with flakes, and Zed with the TeXpresso and LaTeX extensions.
`flake.lock` pins nixpkgs, so the toolchain is identical on any machine.

## Previous versions

A native macOS PDFKit viewer (`TeXPreview`) with SyncTeX and editor-agnostic
live reload lived here until the switch to TeXpresso. It's preserved on the
`texpreview-viewer` branch and tag `v1-texpreview`.
