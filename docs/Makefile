DIAGRAMS_DIR := diagrams
MMD_SOURCES := $(wildcard $(DIAGRAMS_DIR)/*.mmd)
PY_SOURCES := $(wildcard $(DIAGRAMS_DIR)/*.py)
MMD_IMAGES := $(MMD_SOURCES:.mmd=.png)
PY_IMAGES := $(PY_SOURCES:.py=.png)

# mmdc if installed globally, else fall back to npx
MMDC ?= $(shell command -v mmdc 2>/dev/null || echo "npx --yes @mermaid-js/mermaid-cli")

.PHONY: diagrams clean

diagrams: $(MMD_IMAGES) $(PY_IMAGES)

$(DIAGRAMS_DIR)/%.png: $(DIAGRAMS_DIR)/%.mmd
	$(MMDC) -i $< -o $@ -t neutral -b white -s 2

$(DIAGRAMS_DIR)/%.png: $(DIAGRAMS_DIR)/%.py
	cd $(DIAGRAMS_DIR) && python $(notdir $<)

clean:
	rm -f $(DIAGRAMS_DIR)/*.png
