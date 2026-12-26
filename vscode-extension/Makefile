# Build and install the TermQ extension for VS Code.
# Run from here, or from the repository root with `make -C vscode-extension <target>`.

VSIX := dist/termq-vscode.vsix
EXTENSION := eyelock.termq-vscode
VERSION_FILE := dist/termq-vscode.version
# Another editor or profile: make install CODE="code --profile testing"
CODE ?= code

SOURCES := $(wildcard src/*.ts walkthrough/*.md resources/*) package.json tsconfig.json README.md

.PHONY: build test vsix install uninstall demo-board clean help

help:
	@echo "  build      Compile the extension"
	@echo "  test       Compile and run the tests"
	@echo "  vsix       Package to $(VSIX)"
	@echo "  install    Package and install into VS Code (your everyday one)"
	@echo "  uninstall  Remove it from VS Code"
	@echo "  demo-board An invented board in dist/demo, for screenshots"
	@echo "  clean      Remove build output"

node_modules: package-lock.json
	npm ci --ignore-scripts
	@touch node_modules

build: node_modules
	npm run compile

test: node_modules
	npm test

vsix: $(VSIX)

# out/ is rebuilt from nothing so a deleted source cannot ship in the package.
# The version file travels with the package, so TermQ knows what it carries.
$(VSIX): $(SOURCES) node_modules
	rm -rf out
	npm run compile
	@mkdir -p $(dir $@)
	npx --no-install vsce package --allow-missing-repository --skip-license --out $@
	node -p "require('./package.json').version" > $(VERSION_FILE)
	@echo "Built $(CURDIR)/$@"

install: $(VSIX)
	$(CODE) --install-extension $(VSIX) --force
	@echo "Reload open VS Code windows to use it."

uninstall:
	$(CODE) --uninstall-extension $(EXTENSION)

demo-board:
	node scripts/demo-board.js

clean:
	rm -rf out dist
