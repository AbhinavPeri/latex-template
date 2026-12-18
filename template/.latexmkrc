# latexmk configuration — see `latexmk -h` or the CTAN manual for all options.

$pdf_mode = 1;    # 1 = pdflatex, 4 = lualatex, 5 = xelatex
$out_dir  = '.build';

# -synctex=1 emits the source<->PDF position map the viewer uses for
# click-to-source. -file-line-error makes errors parseable by editors.
$pdflatex = 'pdflatex -interaction=nonstopmode -synctex=1 -file-line-error %O %S';
$lualatex = 'lualatex -interaction=nonstopmode -synctex=1 -file-line-error %O %S';
$xelatex  = 'xelatex  -interaction=nonstopmode -synctex=1 -file-line-error %O %S';

# biblatex/biber rather than legacy bibtex.
$bibtex_use = 2;

# The viewer watches the PDF itself, so latexmk should never spawn one.
$preview_continuous_mode = 0;
$pdf_previewer = 'NONE';

# How long latexmk waits between filesystem polls in -pvc mode.
$sleep_time = 1;

$clean_ext = 'synctex.gz synctex run.xml bbl glo gls glg nav snm vrb';
