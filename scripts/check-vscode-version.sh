#!/usr/bin/env bash
# Fail when the VS Code extension has changed since the last release but its
# version has not. TermQ offers an update only for a newer version, so users
# would silently keep the old one.
set -euo pipefail

tag=$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null) || {
  echo "No release tag reachable; nothing to compare with."
  exit 0
}

shipped=(src walkthrough resources README.md package.json tsconfig.json .vscodeignore)
paths=("${shipped[@]/#/vscode-extension/}")

if ! git cat-file -e "$tag:vscode-extension/package.json" 2>/dev/null; then
  echo "$tag had no extension."
  exit 0
fi

if git diff --quiet "$tag" -- "${paths[@]}"; then
  echo "Extension unchanged since $tag."
  exit 0
fi

version() { sed -n 's/^  "version": "\(.*\)",$/\1/p'; }
released=$(git show "$tag:vscode-extension/package.json" | version)
current=$(version <vscode-extension/package.json)

# It must go up: a lower version is never offered to anyone on the higher one.
if [[ "$(printf '%s\n%s\n' "$released" "$current" | sort -V | tail -1)" == "$released" ]]; then
  echo "The extension changed since $tag, which shipped $released; it is now $current."
  echo "Raise \"version\" in vscode-extension/package.json."
  exit 1
fi
echo "Extension $released -> $current."
