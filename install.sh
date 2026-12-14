#!/usr/bin/env bash
# Install LUNA for the current user. Re-run after updating the source.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/umbriel/luna"
BIN_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
APPLICATION_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"

install -d "$CONFIG_DIR/lib" "$BIN_DIR" "$APPLICATION_DIR"
install -m 0644 "$ROOT/shell.qml" "$CONFIG_DIR/shell.qml"
install -m 0755 "$ROOT/lib/catalog.py" "$ROOT/lib/desktop.py" "$CONFIG_DIR/lib/"
install -m 0644 "$ROOT/lib/__init__.py" "$CONFIG_DIR/lib/__init__.py"
install -m 0755 "$ROOT/bin/luna" "$BIN_DIR/luna"
# Compatibility alias for existing Umbriel keybinds/desktop entries.
ln -sfn luna "$BIN_DIR/umbriel-launchpad"
install -m 0644 "$ROOT/packaging/local.umbriel.Launchpad.desktop" \
    "$APPLICATION_DIR/local.umbriel.Launchpad.desktop"

if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "$APPLICATION_DIR/local.umbriel.Launchpad.desktop"
fi
if command -v qs >/dev/null 2>&1; then
    # Reload main is picked up automatically; stop a running instance so the
    # next open uses the freshly installed files.
    qs kill -p "$CONFIG_DIR" >/dev/null 2>&1 || true
fi

printf 'LUNA installed:\n  QML:      %s/shell.qml\n  Launcher: %s/luna\n' "$CONFIG_DIR" "$BIN_DIR"
printf 'Bind Mod+Space in Umbriel to: spawn "$HOME/.local/bin/luna"\n'
