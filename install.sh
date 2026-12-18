#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID -eq 0 ]]; then
  echo "Error: Run install.sh as your regular user, not with sudo." >&2
  exit 1
fi

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PLUGIN_DEST="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/cfarfan.logi"
SERVICE_DEST="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/omarchy-logi.service"
BIN_DEST="$HOME/.local/bin/omarchy-logi"

# Added with `omarchy plugin add`, this repo is itself the plugin folder. The
# shell watches that folder, so the build goes elsewhere to keep cargo's
# thousands of writes from reloading the plugin over and over.
IN_PLACE=false
TARGET_DIR="$REPO_DIR/target"
if [[ "$(realpath -m "$REPO_DIR")" == "$(realpath -m "$PLUGIN_DEST")" ]]; then
  IN_PLACE=true
  TARGET_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/omarchy-logi/target"
fi
PLUGIN_REPLACED=false

echo "Building omarchy-logi (release)..."
cargo build --release --manifest-path "$REPO_DIR/Cargo.toml" --target-dir "$TARGET_DIR"

echo "Installing binary to $BIN_DEST..."
install -Dm755 "$TARGET_DIR/release/omarchy-logi" "$BIN_DEST"
install -Dm755 "$REPO_DIR/gui/omarchy-logi-gui" "$HOME/.local/bin/omarchy-logi-gui"
install -Dm755 "$REPO_DIR/gui/omarchy-logi-prompt" "$HOME/.local/bin/omarchy-logi-prompt"

if [[ "$IN_PLACE" == true ]]; then
  echo "Omarchy shell plugin already in place at $PLUGIN_DEST."
elif [[ -d "$PLUGIN_DEST/.git" ]]; then
  # A checkout made by `omarchy plugin add` is not ours to overwrite.
  echo "Leaving the git-managed plugin at $PLUGIN_DEST alone (update it with: omarchy plugin update cfarfan.logi)."
else
  echo "Installing Omarchy shell plugin to $PLUGIN_DEST..."
  [[ -d "$PLUGIN_DEST" ]] && PLUGIN_REPLACED=true
  rm -rf "$PLUGIN_DEST"
  mkdir -p "$PLUGIN_DEST"
  cp -r "$REPO_DIR/manifest.json" "$REPO_DIR/BarWidget.qml" "$REPO_DIR/i18n" "$PLUGIN_DEST/"
fi

echo "Installing udev rules for Logitech HID++ & /dev/uinput..."
sudo rm -f /etc/udev/rules.d/99-omarchy-logi.rules
sudo install -Dm644 "$REPO_DIR/udev/60-omarchy-logi.rules" /etc/udev/rules.d/60-omarchy-logi.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=hidraw --subsystem-match=misc

echo "Installing systemd user service to $SERVICE_DEST..."
install -Dm644 "$REPO_DIR/systemd/omarchy-logi.service" "$SERVICE_DEST"
systemctl --user daemon-reload
systemctl --user enable omarchy-logi.service
# restart (not just start) so an already-running daemon picks up the new binary
systemctl --user restart omarchy-logi.service

if command -v omarchy >/dev/null 2>&1; then
  omarchy plugin validate "$PLUGIN_DEST"
  omarchy bar put cfarfan.logi --section right || true

  # A running shell keeps the widget code it already loaded, so a replaced
  # plugin needs a shell restart (the bar blinks for a moment).
  if [[ "$PLUGIN_REPLACED" == true ]] && command -v omarchy-restart-shell >/dev/null 2>&1; then
    echo "Restarting the Omarchy shell to load the updated widget..."
    omarchy-restart-shell >/dev/null 2>&1 || echo "Could not restart the shell; run omarchy-restart-shell yourself." >&2
  fi
fi

echo "Done! Config lives at ~/.config/omarchy-logi/config.toml"
