MAIN ?= main
FILE ?= $(MAIN).tex
OUT  := .build
PDF  := $(OUT)/$(MAIN).pdf

.PHONY: build watch viewer open forward stop clean distclean help

## watch — continuous rebuild with a live preview window
watch: viewer
	@bash ./scripts/watch.sh $(MAIN)

## build — compile once
build:
	@latexmk -pdf $(MAIN).tex

## open — open the preview window without starting a build loop
open: viewer
	@bash ./scripts/preview.sh $(PDF)

## forward — scroll the preview to a source line:  make forward LINE=42
forward:
	@bash ./scripts/forward-search.sh $(LINE) $(FILE)

## viewer — compile the preview app (no-op once built)
viewer:
	@bash viewer/build.sh >/dev/null

## stop — close the preview window
stop:
	@pkill -f 'TeXPreview.app/Contents/MacOS/TeXPreview' 2>/dev/null || true

## clean — remove build intermediates, keep the PDF
clean:
	@latexmk -c $(MAIN).tex

## distclean — remove everything generated, including the compiled viewer
distclean:
	@latexmk -C $(MAIN).tex 2>/dev/null || true
	@rm -rf $(OUT)

help:
	@grep -E '^## ' Makefile | sed 's/^## /  /'
