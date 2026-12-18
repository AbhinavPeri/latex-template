{
  description = "Template for LaTeX projects with a native macOS live preview";

  outputs = { self }: {
    templates.default = {
      path = ./template;
      description = "LaTeX project: full TeX Live, latexmk, and a native live-preview window";
      welcomeText = ''
        # LaTeX project ready

        Next steps:

            nix develop      # or: direnv allow
            make watch

        A preview window opens and reloads on every save, keeping your scroll
        position. Command-click any text in the PDF to jump to its source line.

        See README.md for editor integration and how to trim the TeX install.
      '';
    };

    templates.latex = self.templates.default;
  };
}
