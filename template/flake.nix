{
  description = "A LaTeX project with a full TeX Live toolchain and native live preview";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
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
