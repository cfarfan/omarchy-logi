# omarchy-logi

Native Rust **Logitech HID++ 2.0 daemon** + **Hyprland per-app profile switcher** + **Omarchy shell bar widget** (`cfarfan.logi`), built to replace Solaar on Omarchy Linux.

## Features

- **Native HID++ 2.0 over `/dev/hidraw*`** (Bluetooth BLE & USB/Bolt):
  - Unified Battery (`0x1004`) — live % & charging state
  - Adjustable DPI (`0x2201`) — read & set DPI (`200..8000`)
  - SmartShift Enhanced (`0x2111`) — ratchet / free-spin mode, auto-disengage threshold, and ratchet torque
  - Haptic Feedback (`0x19B0`) — live haptic level (`0..100`) for MX Master 4
  - Reprog Controls V4 (`0x1B04`) + `/dev/uinput` — per-app button remapping (`middle`, `back`, `forward`, `gesture`, `smartshift`, `haptic`)
- **Hyprland IPC per-app profiles**: listens to `.socket2.sock` (`activewindow>>class,title`) and applies matching profiles from `~/.config/omarchy-logi/config.toml` automatically.
- **Omarchy Shell Bar Widget (`cfarfan.logi`)**: shows live mouse battery % in the bar with a theme-matching `PopupCard` for switching profiles, DPI, SmartShift, and haptic intensity.

## Install

```bash
./install.sh
```

## CLI Usage

```bash
omarchy-logi status
omarchy-logi set-dpi 1600
omarchy-logi step-dpi 200
omarchy-logi toggle-smartshift
omarchy-logi set-haptic 60
omarchy-logi set-profile AoE2
omarchy-logi set-profile auto
omarchy-logi reload
```

## Configuration

Edit `~/.config/omarchy-logi/config.toml` (auto-created on first run) and run `omarchy-logi reload`.

## License

MIT — see [LICENSE](LICENSE).
