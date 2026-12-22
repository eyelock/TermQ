# Build and install the TermQ extension for VS Code.
# Run from here, or from the repository root with `make -C vscode-extension <target>`.

VSIX := dist/termq-vscode.vsix
EXTENSION := eyelock.termq-vscode
VSCE := @vscode/vsce@4.1.1
# Another editor or profile: make vsix.install CODE="code --profile testing"
CODE ?= code

SOURCES := $(wildcard src/*.ts walkthrough/*.md resources/*) package.json tsconfig.json README.md

.PHONY: help vsix.build vsix.test vsix.package vsix.install vsix.uninstall vsix.demo-board vsix.clean

help:
	@echo "  vsix.build       Compile the extension"
	@echo "  vsix.test        Compile and run the tests"
	@echo "  vsix.package     Package to $(VSIX)"
	@echo "  vsix.install     Package and install into VS Code (your everyday one)"
	@echo "  vsix.uninstall   Remove it from VS Code"
	@echo "  vsix.demo-board  An invented board in dist/demo, for screenshots"
	@echo "  vsix.clean       Remove build output"

node_modules: package-lock.json
	npm ci
	@touch node_modules

vsix.build: node_modules
	npm run compile

vsix.test: node_modules
	npm test

vsix.package: $(VSIX)

# out/ is rebuilt from nothing so a deleted source cannot ship in the package.
$(VSIX): $(SOURCES) node_modules
	rm -rf out
	npm run compile
	@mkdir -p $(dir $@)
	npx --yes $(VSCE) package --allow-missing-repository --skip-license --out $@
	@echo "Built $(CURDIR)/$@"

vsix.install: $(VSIX)
	$(CODE) --install-extension $(VSIX) --force
	@echo "Reload open VS Code windows to use it."

vsix.uninstall:
	$(CODE) --uninstall-extension $(EXTENSION)

vsix.demo-board:
	node scripts/demo-board.js

vsix.clean:
	rm -rf out dist
