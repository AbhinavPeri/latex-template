{
  description = "LaTeX project template: pinned TeX Live with TeXpresso live preview";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "aarch64-darwin" "x86_64-darwin" "aarch64-linux" "x86_64-linux" ];
      forAllSystems = f:
        nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      # This repo is both a working project and a template of itself, so you can
      # either `git clone` it or `nix flake init -t github:AbhinavPeri/latex-template`.
      templates.default = {
        path = ./.;
        description = "LaTeX project: pinned TeX Live, TeXpresso live preview in Zed";
        welcomeText = ''
          # LaTeX project ready

              direnv allow     # or: nix develop
              make export

          Open the project in Zed for live preview via the TeXpresso extension;
          the dev shell wires it up automatically.
        '';
      };

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [
            # Every package CTAN ships. Swap for a `texlive.combine` of
            # scheme-medium plus named packages to shed the ~7GB closure.
            pkgs.texliveFull

            pkgs.texpresso # incremental XeTeX engine behind the Zed extension
            pkgs.texlab # LSP: completion and diagnostics, alongside texpresso-lsp
            pkgs.fontconfig # texpresso needs a fonts.conf to resolve fonts
            pkgs.gnumake
          ];

          shellHook = ''
            # texpresso links the Nix fontconfig, which ships no default config.
            export FONTCONFIG_FILE="${pkgs.fontconfig.out}/etc/fonts/fonts.conf"

            export TEXMFHOME="$PWD/.texmf"
            export TEXMFVAR="$PWD/.build/texmf-var"
            mkdir -p "$TEXMFVAR"

            # Keep Zed's TeXpresso extension pointed at this flake's binaries.
            # Idempotent: silent unless the store paths actually changed.
            if [ -f ./scripts/zed-setup.sh ]; then
              bash ./scripts/zed-setup.sh --quiet || true
            fi

            echo ""
            echo "  LaTeX environment ready — $(pdftex --version | head -1)"
            echo ""
            echo "    make build      compile to .build/"
            echo "    make export     build and copy the PDF to ./main.pdf"
            echo "    make zed-setup  re-point Zed's TeXpresso extension"
            echo "    make clean      remove build artifacts"
            echo ""
          '';
        };
      });

      # `nix build` produces the PDF in a sandbox, without touching your shell.
      packages = forAllSystems (pkgs: {
        default = pkgs.stdenvNoCC.mkDerivation {
          name = "document";
          src = ./.;
          nativeBuildInputs = [ pkgs.texliveFull ];
          buildPhase = ''
            export TEXMFHOME=./.texmf TEXMFVAR=./.texmf-var
            latexmk -interaction=nonstopmode -pdf -outdir=out main.tex
          '';
          installPhase = ''
            mkdir -p $out
            cp out/main.pdf $out/
          '';
        };
      });
    };
}
