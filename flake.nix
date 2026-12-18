{
  description = "A LaTeX project: full TeX Live toolchain and a native live-preview window";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    # This repo is both a working project and a template of itself, so you can
    # either `git clone` it or `nix flake init -t github:you/latex-template`.
    {
      templates.default = {
        path = ./.;
        description = "LaTeX project: full TeX Live, latexmk, native live preview";
        welcomeText = ''
          # LaTeX project ready

              nix develop      # or: direnv allow
              make watch

          A preview window opens and reloads on every save, keeping your scroll
          position. Command-click any text in the PDF to jump to its source line.
        '';
      };
    }
    //
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};

        # Every package CTAN ships. Swap for `scheme-medium` if you'd rather not
        # carry ~7GB in the store; add individual packages via
        # `texlive.combine { inherit (texlive) scheme-medium tikz-cd ...; }`.
        tex = pkgs.texliveFull;

        tools = [
          tex
          pkgs.texlab # LSP: completion, diagnostics, formatting
          pkgs.gnumake
        ] ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [
          pkgs.zathura
        ];
      in
      {
        devShells.default = pkgs.mkShell {
          packages = tools;

          shellHook = ''
            export TEXMFHOME="$PWD/.texmf"
            export TEXMFVAR="$PWD/.build/texmf-var"
            mkdir -p "$TEXMFVAR"

            echo ""
            echo "  LaTeX environment ready — $(pdftex --version | head -1)"
            echo ""
            echo "    make watch    continuous build + live preview"
            echo "    make build    one-shot build to .build/"
            echo "    make clean    remove build artifacts"
            echo ""
          '';
        };

        packages.default = self.packages.${system}.document;

        packages.document = pkgs.stdenvNoCC.mkDerivation {
          name = "document";
          src = ./.;
          nativeBuildInputs = [ tex ];
          buildPhase = ''
            export TEXMFHOME=./.texmf TEXMFVAR=./.texmf-var
            latexmk -interaction=nonstopmode -pdf -outdir=out main.tex
          '';
          installPhase = ''
            mkdir -p $out
            cp out/main.pdf $out/
          '';
        };

        apps.watch = {
          type = "app";
          program = "${pkgs.writeShellScript "watch" ''
            exec ${pkgs.gnumake}/bin/make watch
          ''}";
        };
      });
}
