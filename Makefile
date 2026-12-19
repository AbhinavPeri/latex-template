MAIN ?= main
OUT  := .build
PDF  := $(OUT)/$(MAIN).pdf

.PHONY: build export zed-setup clean distclean help

## build — compile to .build/
build:
	@latexmk -pdf $(MAIN).tex

## export — build, then copy the PDF to the project root for sharing
export: build
	@cp $(PDF) ./$(MAIN).pdf
	@echo "wrote ./$(MAIN).pdf  ($$(du -h ./$(MAIN).pdf | cut -f1))"

## zed-setup — re-point Zed's TeXpresso extension at this flake
zed-setup:
	@bash ./scripts/zed-setup.sh

## clean — remove build intermediates, keep the PDF
clean:
	@latexmk -c $(MAIN).tex

## distclean — remove everything generated
distclean:
	@latexmk -C $(MAIN).tex 2>/dev/null || true
	@rm -rf $(OUT)

help:
	@grep -E '^## ' Makefile | sed 's/^## /  /'
