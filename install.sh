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

echo "Building omarchy-logi (release)..."
cargo build --release --manifest-path "$REPO_DIR/Cargo.toml"

echo "Installing binary to $BIN_DEST..."
install -Dm755 "$REPO_DIR/target/release/omarchy-logi" "$BIN_DEST"
install -Dm755 "$REPO_DIR/gui/omarchy-logi-gui" "$HOME/.local/bin/omarchy-logi-gui"
install -Dm755 "$REPO_DIR/gui/omarchy-logi-prompt" "$HOME/.local/bin/omarchy-logi-prompt"

echo "Installing Omarchy shell plugin to $PLUGIN_DEST..."
mkdir -p "$(dirname "$PLUGIN_DEST")"
rm -rf "$PLUGIN_DEST"
cp -r "$REPO_DIR/plugin/cfarfan.logi" "$PLUGIN_DEST"

echo "Installing udev rules for Logitech HID++ & /dev/uinput..."
sudo rm -f /etc/udev/rules.d/99-omarchy-logi.rules
sudo install -Dm644 "$REPO_DIR/udev/60-omarchy-logi.rules" /etc/udev/rules.d/60-omarchy-logi.rules
sudo udevadm control --reload-rules
sudo udevadm trigger --subsystem-match=hidraw --subsystem-match=misc

echo "Installing systemd user service to $SERVICE_DEST..."
install -Dm644 "$REPO_DIR/systemd/omarchy-logi.service" "$SERVICE_DEST"
systemctl --user daemon-reload
systemctl --user enable --now omarchy-logi.service

if command -v omarchy >/dev/null 2>&1; then
  omarchy plugin validate "$PLUGIN_DEST"
  omarchy bar put cfarfan.logi --section right || true
fi

echo "Done! Config lives at ~/.config/omarchy-logi/config.toml"
