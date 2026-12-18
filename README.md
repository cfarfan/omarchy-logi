<div align="center">

# 🖱️ omarchy-logi

**Native Rust Logitech HID++ 2.0 daemon, Hyprland per-app profile switcher, and Omarchy shell bar plugin.**

*A lightweight, Wayland-native replacement for Logi Options+ and Solaar on [Omarchy](https://omarchy.org/) (Arch Linux + Hyprland).*

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Rust](https://img.shields.io/badge/Built%20with-Rust-orange.svg?logo=rust)](Cargo.toml)
[![Wayland](https://img.shields.io/badge/Wayland-Hyprland-58E1FF.svg)](https://hypr.land/)
[![Omarchy](https://img.shields.io/badge/Omarchy-Shell%20Plugin-7D82D9.svg)](https://omarchy.org/)

</div>

---

## ✨ Why `omarchy-logi`?

Logitech does not ship **Logi Options+** for Linux, and existing tools like **Solaar** cannot detect focused windows on Wayland/Hyprland (making per-app profiles unavailable outside GNOME) while pulling in a Python/GTK runtime.

`omarchy-logi` solves this with a single **~505 KB zero-dependency Rust binary** and a native **Quickshell/QML Omarchy bar widget**:

- **⚡ Zero polling & tiny footprint** — event-driven HID++ 2.0 over `/dev/hidraw*` + Hyprland IPC `.socket2.sock` with real-time JSON push streaming (`omarchy-logi watch`).
- **🪟 Automatic per-app profiles on Hyprland** — switch DPI, SmartShift, scroll direction, haptic strength, and button mappings automatically whenever window focus changes (e.g., *AoE2:DE* vs. *Chrome* vs. *Terminal*).
- **🎛️ 100% inline Omarchy bar popup** — live battery `%` in your bar, plus a compact theme-matching popup for **Controls**, **Buttons**, a **multi-key Combo Builder** (`Super`/`Ctrl`/`Alt`/`Shift` + unlimited keys), and full **Profile CRUD** — no giant tiled settings windows.
- **🔋 Bluetooth BLE sleep-proof** — automatically re-asserts diverted buttons whenever your mouse wakes from Bluetooth idle sleep.
- **🔧 Dynamic button discovery** — queries `0x1B04` directly from any connected Logitech HID++ 2.0 mouse or keyboard (Bluetooth BLE, USB, Logi Bolt, or Unifying).

---

## 🏗️ Architecture

```mermaid
flowchart LR
    M["Logitech HID++ 2.0 Device\n(/dev/hidraw*)"] <--> D["omarchy-logi daemon\n(Rust · systemd --user)"]
    H["Hyprland IPC\n(.socket2.sock)"] -->|activewindow| D
    D -->|/dev/uinput| K["Virtual Keyboard\n(Multi-key Combos)"]
    D -->|sh -c| E["Shell Commands\n(exec:...)"]
    D <-->|Unix Socket JSON + watch| W["Omarchy Bar Widget\n(cfarfan.logi · QML)"]
    C["~/.config/omarchy-logi/config.toml"] --> D
```

---

## 🧩 Supported HID++ 2.0 Features

| Feature ID | Feature | Capabilities |
| :--- | :--- | :--- |
| `0x0005` | **Device Name** | Reads hardware device name |
| `0x1004` / `0x1000` | **Unified / Legacy Battery** | Live battery `%` and charging state |
| `0x1814` / `0x1815` | **Easy-Switch Hosts** | Lists paired hosts and switches host slots (`1..6`) |
| `0x19B0` | **Haptic Feedback** | Live haptic intensity (`0..100%`, tested on MX Master 4) |
| `0x1B04` | **Reprog Controls V4** | Dynamic button enumeration & live CID diversion |
| `0x2111` / `0x2110` | **SmartShift Enhanced** | Ratchet / Free-spin mode, auto-disengage threshold & torque |
| `0x2121` | **HiRes Wheel** | Natural / inverted vertical scroll toggle |
| `0x2150` | **Thumb Wheel** | Inverted horizontal thumb-wheel toggle |
| `0x2201` | **Adjustable DPI** | Live sensitivity control (`200..8000` DPI) |

> Tested live on the **Logitech MX Master 4** over Bluetooth BLE (`046D:B042`), including its squeezeable **Haptic / Actions (`0x01A0`)** thumb pad and **Mouse Gesture (`0x00C3`)** button.

---

## 🚀 Installation

### Prerequisites

- **Omarchy** (Arch Linux + Hyprland + `omarchy-shell`)
- **Rust toolchain** (`cargo` / `rustc`)
- **GTK4 + Libadwaita + PyGObject** (preinstalled on Omarchy, used only for the tiny non-resizable profile rename/create prompt)

### Quick Install

```bash
omarchy plugin add https://github.com/cfarfan/omarchy-logi.git --enable
~/.config/omarchy/plugins/cfarfan.logi/install.sh
```

The first command clones this repo as an Omarchy plugin and puts the widget on your bar. The widget
shows as offline until the second command builds and starts the daemon behind it.

> **Note:** Run `install.sh` as your regular user (do **not** prefix with `sudo`). It prompts for `sudo` internally only to install `/etc/udev/rules.d/60-omarchy-logi.rules`.

### Install from a clone

For development, or to keep the source somewhere else:

```bash
git clone https://github.com/cfarfan/omarchy-logi.git
cd omarchy-logi
./install.sh
```

Here the installer copies the widget (`manifest.json`, `BarWidget.qml`, `i18n/`) into
`~/.config/omarchy/plugins/cfarfan.logi`, replacing what is there, so make plugin changes in the clone.

What `install.sh` does:
1. Compiles `omarchy-logi` in release mode and installs it to `~/.local/bin/omarchy-logi` (plus `omarchy-logi-prompt` for profile rename/create prompts).
2. Installs [60-omarchy-logi.rules](udev/60-omarchy-logi.rules) to `/etc/udev/rules.d/` (sorted before `73-seat-late.rules` so `uaccess` grants non-root access to Logitech `/dev/hidraw*` and `/dev/uinput`).
3. From a clone, copies the Omarchy bar plugin to `~/.config/omarchy/plugins/cfarfan.logi`; either way validates it and adds it to the right section of your bar.
4. Installs and starts the `omarchy-logi.service` systemd user unit.

### Updating

```bash
omarchy plugin update cfarfan.logi
~/.config/omarchy/plugins/cfarfan.logi/install.sh
```

The first command pulls the new version; the second rebuilds the daemon and restarts it. From a
clone, `git pull --ff-only` and run `./install.sh` again instead. If the widget still looks like the
old version afterwards, run `omarchy-restart-shell`.

---

## 🎛️ Using the Bar Widget

Click the **mouse icon + battery %** (`󰍽 100%`) in your Omarchy bar to open the inline popup:

- **Controls tab**:
  - **Profile**: Left-click cycles which profile you are editing (shown as `name · editing`) · Right-click returns to `auto` · closing the popup always resumes automatic per-app switching · **`⚙`** opens the inline **Profiles Manager** (switch, rename `✎`, delete `✕`, create `+ New`, or 1-click **Quick Add from Open App**)
  - **DPI**: `−` / `+` in `200` DPI steps
  - **SmartShift**: toggle **Ratchet** ↔ **Free-spin**
  - **Natural Scroll**: toggle **On** ↔ **Off**
  - **Haptic**: `−` / `+` in `20%` steps (`0%` = Off)
- **Buttons tab**:
  - Dynamically lists every divertable button on your connected device
  - **Left-click** any button to open the inline editor:
    - **Actions**: 1-click presets (`Native`, `Screenshot`, `Workspace ←/→`, `Omarchy Menu`, `Play / Pause`, `Next Track`, `Mute Audio`, `Copy`, `Paste`, `Prev/Next Tab`, `Close Win`, `Fullscreen`)
    - **Combo**: clickable **Modifier pills** (`Super`, `Ctrl`, `Alt`, `Shift`) + **multi-key grid** (supports unlimited multi-key combos, even `Super+...` shortcuts Hyprland normally intercepts)
  - **Right-click** any button in the list to reset it straight back to `Native`

---

## 💻 CLI Reference

| Command | Description |
| :--- | :--- |
| `omarchy-logi daemon` | Run the HID++ 2.0 + Hyprland IPC daemon |
| `omarchy-logi status` | Print live device, profile, open windows, and buttons as JSON |
| `omarchy-logi watch` | Stream real-time JSON updates whenever state changes |
| `omarchy-logi set-dpi <200..8000>` | Set exact mouse DPI |
| `omarchy-logi step-dpi <+N\|-N>` | Adjust DPI by delta (e.g. `200` or `-200`) |
| `omarchy-logi set-smartshift <ratchet\|freespin>` | Set SmartShift wheel mode |
| `omarchy-logi toggle-smartshift` | Toggle Ratchet / Free-spin |
| `omarchy-logi toggle-scroll-invert` | Toggle vertical natural/inverted scroll |
| `omarchy-logi toggle-thumb-invert` | Toggle horizontal thumb-wheel direction |
| `omarchy-logi set-haptic <0..100>` | Set haptic feedback level (`0` = Off) |
| `omarchy-logi step-haptic <+N\|-N>` | Adjust haptic level by delta |
| `omarchy-logi switch-host <1..6>` | Switch Easy-Switch host slot |
| `omarchy-logi set-profile <name\|auto>` | Pin a profile (pauses per-app switching) or return to auto window matching |
| `omarchy-logi create-profile <name> [regex]` | Create a new per-app profile |
| `omarchy-logi rename-profile <old> <new>` | Rename an existing profile |
| `omarchy-logi delete-profile <name>` | Delete a profile |
| `omarchy-logi set-button <prof> <btn> <action>` | Bind a key combo, `exec:<cmd>`, or `native` |
| `omarchy-logi reload` | Reload `~/.config/omarchy-logi/config.toml` |

---

## ⚙️ Configuration

Auto-generated on first run at `~/.config/omarchy-logi/config.toml`:

```toml
[default]
dpi = 1200
smartshift = "ratchet"
smartshift_threshold = 12
smartshift_torque = 75
haptic = 60

[default.buttons]
haptic = "exec:omarchy-capture-screenshot"

[[profile]]
name = "AoE2"
class = "(?i)(steam_app_813780|AoE2DE)"
dpi = 1600
smartshift = "ratchet"
haptic = 40

[profile.buttons]
back = "H"
forward = "Period"

[[profile]]
name = "Browser"
class = "(?i)(google-chrome|chromium|firefox|brave)"
dpi = 1200
smartshift = "freespin"
haptic = 60

[profile.buttons]
back = "exec:hyprctl dispatch \"hl.dsp.focus({ workspace = 'r+1' })\""
forward = "exec:hyprctl dispatch \"hl.dsp.focus({ workspace = 'r-1' })\""
```

Any button value starting with `exec:` runs as a shell command (`sh -c`); anything else is emitted as a simultaneous key combo via `/dev/uinput`.

---

## 🛠️ Troubleshooting

- **Bluetooth mouse not detected right after first pairing**: On initial BLE pairing, BlueZ sometimes creates `/dev/hidraw*` with ID `0000:0000` before caching the Logitech PnP ID (`046D:...`). Toggle the mouse's power switch off and back on once so it reconnects with its real `046D` ID.
- **Check daemon logs**:
  ```bash
  journalctl --user -u omarchy-logi -f
  ```
- **Verify HIDRAW permissions**:
  ```bash
  ls -la /dev/hidraw*
  ```
  Your Logitech `/dev/hidraw*` node should show `crw-rw----+` (granted by `/etc/udev/rules.d/60-omarchy-logi.rules`).

---

## 🤝 Contributing

Issues and pull requests are welcome — especially device testing reports for additional Logitech MX / Ergo / G-series mice and keyboards!

## 📄 License

Distributed under the **MIT License**. See [LICENSE](LICENSE) for details.
