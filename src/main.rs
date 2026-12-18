mod cids;
mod config;
mod hidpp;
mod hyprland;
mod ipc;
mod json;
mod uinput;

use std::collections::{HashMap, HashSet};
use std::env;
use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::{UnixListener, UnixStream};
use std::sync::mpsc;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use cids::cid_from_slug;
use config::{AppConfig, AppProfile, ProfileSettings};
use hidpp::{DeviceState, HidppDevice, HidppEvent, discover_logitech_hidraw};
use ipc::{
    DaemonStatus, IpcRequest, IpcResponse, run_watch_client, send_request_raw, socket_path,
};
use uinput::VirtualKeyboard;

struct DaemonState {
    config: AppConfig,
    device: Option<HidppDevice>,
    snapshot: Option<DeviceState>,
    active_profile: String,
    manual_profile: Option<String>,
    active_window_class: String,
    active_buttons: HashMap<u16, String>,
    active_button_names: HashMap<String, String>,
    diverted_cids: HashSet<u16>,
    prev_pressed_cids: HashSet<u16>,
    vkbd: Option<VirtualKeyboard>,
    watchers: Vec<UnixStream>,
    last_battery_poll: Instant,
    last_discover_try: Instant,
}

impl DaemonState {
    fn new(config: AppConfig) -> Self {
        let vkbd = match VirtualKeyboard::new() {
            Ok(v) => Some(v),
            Err(e) => {
                eprintln!("Info: /dev/uinput unavailable ({e}); button remapping disabled");
                None
            }
        };
        Self {
            config,
            device: None,
            snapshot: None,
            active_profile: "default".into(),
            manual_profile: None,
            active_window_class: String::new(),
            active_buttons: HashMap::new(),
            active_button_names: HashMap::new(),
            diverted_cids: HashSet::new(),
            prev_pressed_cids: HashSet::new(),
            vkbd,
            watchers: Vec::new(),
            last_battery_poll: Instant::now() - Duration::from_secs(600),
            last_discover_try: Instant::now() - Duration::from_secs(60),
        }
    }

    fn broadcast(&mut self) {
        if self.watchers.is_empty() {
            return;
        }
        let resp = IpcResponse {
            ok: true,
            error: None,
            status: Some(self.status()),
        };
        let line = resp.to_json();
        let payload = format!("{line}\n");
        self.watchers
            .retain_mut(|stream| stream.write_all(payload.as_bytes()).is_ok());
    }

    fn add_watcher(&mut self, mut stream: UnixStream) {
        let _ = stream.set_write_timeout(Some(Duration::from_millis(250)));
        let resp = IpcResponse {
            ok: true,
            error: None,
            status: Some(self.status()),
        };
        let line = resp.to_json();
        if writeln!(stream, "{line}").is_ok() {
            self.watchers.push(stream);
        }
    }

    fn ensure_device(&mut self) {
        if self.device.is_some() {
            if let Some(dev) = &self.device {
                if !dev.info.path.exists() {
                    eprintln!("Device disconnected: {}", dev.name);
                    self.device = None;
                    self.snapshot = None;
                    self.diverted_cids.clear();
                    self.broadcast();
                }
            }
            return;
        }

        if self.last_discover_try.elapsed() < Duration::from_secs(2) {
            return;
        }
        self.last_discover_try = Instant::now();

        for cand in discover_logitech_hidraw() {
            match HidppDevice::open(cand.clone()) {
                Ok(mut dev) => {
                    eprintln!(
                        "Connected to {} ({:04X}:{:04X} at {})",
                        dev.name,
                        dev.info.vid,
                        dev.info.pid,
                        dev.info.path.display()
                    );
                    let snap = dev.snapshot();
                    self.snapshot = Some(snap);
                    self.device = Some(dev);
                    self.last_battery_poll = Instant::now();
                    let prof = self.active_profile.clone();
                    self.apply_profile_by_name(&prof);
                    break;
                }
                Err(_) => continue,
            }
        }
    }

    fn refresh_snapshot(&mut self) {
        if let Some(dev) = self.device.as_mut() {
            let snap = dev.snapshot();
            self.snapshot = Some(snap);
            self.last_battery_poll = Instant::now();
        }
    }

    fn profile_names(&self) -> Vec<String> {
        let mut names = vec!["default".to_string()];
        for p in &self.config.profile {
            names.push(p.name.clone());
        }
        names
    }

    fn resolved_settings(&self, name: &str) -> ProfileSettings {
        let mut merged = self.config.default.clone();
        if let Some(p) = self
            .config
            .profile
            .iter()
            .find(|p| p.name.eq_ignore_ascii_case(name))
        {
            if p.settings.dpi.is_some() {
                merged.dpi = p.settings.dpi;
            }
            if p.settings.smartshift.is_some() {
                merged.smartshift = p.settings.smartshift.clone();
            }
            if p.settings.smartshift_threshold.is_some() {
                merged.smartshift_threshold = p.settings.smartshift_threshold;
            }
            if p.settings.smartshift_torque.is_some() {
                merged.smartshift_torque = p.settings.smartshift_torque;
            }
            if p.settings.scroll_invert.is_some() {
                merged.scroll_invert = p.settings.scroll_invert;
            }
            if p.settings.thumb_invert.is_some() {
                merged.thumb_invert = p.settings.thumb_invert;
            }
            if p.settings.haptic.is_some() {
                merged.haptic = p.settings.haptic;
            }
            for (k, v) in &p.settings.buttons {
                merged.buttons.insert(k.clone(), v.clone());
            }
        }
        merged
    }

    fn apply_profile_by_name(&mut self, name: &str) {
        self.active_profile = name.to_string();
        let settings = self.resolved_settings(name);

        let mut new_buttons: HashMap<u16, String> = HashMap::new();
        let mut new_button_names: HashMap<String, String> = HashMap::new();
        for (btn, combo) in &settings.buttons {
            if !combo.trim().is_empty() {
                if let Some(cid) = cid_from_slug(btn) {
                    new_buttons.insert(cid, combo.clone());
                    new_button_names.insert(btn.to_ascii_lowercase(), combo.clone());
                }
            }
        }

        if let Some(dev) = self.device.as_mut() {
            if let Some(dpi) = settings.dpi {
                if dev.features.contains_key(&hidpp::FEAT_ADJUSTABLE_DPI) {
                    let _ = dev.set_dpi(dpi);
                }
            }
            if let Some(mode) = settings.smartshift.as_deref() {
                let ratchet = !mode.eq_ignore_ascii_case("freespin");
                let _ = dev.set_smartshift(
                    ratchet,
                    settings.smartshift_threshold,
                    settings.smartshift_torque,
                );
            }
            if let Some(inv) = settings.scroll_invert {
                if dev.features.contains_key(&hidpp::FEAT_HIRES_WHEEL) {
                    let _ = dev.set_scroll_invert(inv);
                }
            }
            if let Some(inv) = settings.thumb_invert {
                if dev.features.contains_key(&hidpp::FEAT_THUMB_WHEEL) {
                    let _ = dev.set_thumb_invert(inv);
                }
            }
            if let Some(haptic) = settings.haptic {
                if dev.features.contains_key(&hidpp::FEAT_HAPTIC) {
                    let _ = dev.set_haptic(haptic);
                }
            }

            if dev.features.contains_key(&hidpp::FEAT_REPROG_V4) {
                let wanted_cids: HashSet<u16> = new_buttons.keys().copied().collect();
                for &old_cid in self.diverted_cids.difference(&wanted_cids) {
                    let _ = dev.set_cid_divert(old_cid, false);
                }
                // Always re-apply divert for all wanted CIDs so BLE idle-sleep never leaves them undiverted.
                for &cid in &wanted_cids {
                    let _ = dev.set_cid_divert(cid, true);
                }
                self.diverted_cids = wanted_cids;
            }
        }

        self.active_buttons = new_buttons;
        self.active_button_names = new_button_names;
        self.refresh_snapshot();
        self.broadcast();
    }

    fn on_window_changed(&mut self, class: &str, title: &str) {
        // Layer surfaces (menus, the bar popup, the launcher) report an empty class while they
        // hold focus. They are not an app, so the profile of the window underneath stays active.
        if class.is_empty() {
            return;
        }
        self.active_window_class = class.to_string();
        if self.manual_profile.is_some() {
            return;
        }
        let matched = self
            .config
            .profile
            .iter()
            .find(|p| p.matches(class, title))
            .map(|p| p.name.clone())
            .unwrap_or_else(|| "default".to_string());

        if matched != self.active_profile {
            eprintln!("Window '{class}' -> switching profile to '{matched}'");
            self.apply_profile_by_name(&matched);
        }
    }

    fn set_button_mapping(
        &mut self,
        profile: &str,
        button: &str,
        combo: &str,
    ) -> Result<(), String> {
        let btn_key = button.trim().to_ascii_lowercase();
        if cid_from_slug(&btn_key).is_none() {
            return Err(format!("Unknown button '{button}'"));
        }
        let clean_combo = combo.trim();
        let clear = clean_combo.is_empty()
            || clean_combo.eq_ignore_ascii_case("native")
            || clean_combo.eq_ignore_ascii_case("clear")
            || clean_combo.eq_ignore_ascii_case("none");

        let target_map = if profile.eq_ignore_ascii_case("default") {
            &mut self.config.default.buttons
        } else if let Some(p) = self
            .config
            .profile
            .iter_mut()
            .find(|p| p.name.eq_ignore_ascii_case(profile))
        {
            &mut p.settings.buttons
        } else {
            return Err(format!("Unknown profile '{profile}'"));
        };

        if clear {
            target_map.remove(&btn_key);
        } else {
            target_map.insert(btn_key, clean_combo.to_string());
        }

        config::save_config(&self.config)?;
        let prof = self.active_profile.clone();
        self.apply_profile_by_name(&prof);
        Ok(())
    }

    fn create_profile(&mut self, name: &str, class_regex: &str) -> Result<(), String> {
        let name = name.trim();
        let class_regex = class_regex.trim();
        if name.is_empty() || name.eq_ignore_ascii_case("default") {
            return Err("Invalid profile name".into());
        }
        if self
            .config
            .profile
            .iter()
            .any(|p| p.name.eq_ignore_ascii_case(name))
        {
            return Err(format!("Profile '{name}' already exists"));
        }
        self.config.profile.push(AppProfile {
            name: name.to_string(),
            class: if class_regex.is_empty() {
                None
            } else {
                Some(class_regex.to_string())
            },
            title: None,
            settings: ProfileSettings::default(),
        });
        config::save_config(&self.config)?;
        self.manual_profile = Some(name.to_string());
        self.apply_profile_by_name(name);
        Ok(())
    }

    fn rename_profile(&mut self, old_name: &str, new_name: &str) -> Result<(), String> {
        let new_name = new_name.trim();
        if old_name.eq_ignore_ascii_case("default") {
            return Err("Cannot rename the default profile".into());
        }
        if new_name.is_empty() || new_name.eq_ignore_ascii_case("default") {
            return Err("Invalid new profile name".into());
        }
        if self
            .config
            .profile
            .iter()
            .any(|p| p.name.eq_ignore_ascii_case(new_name))
        {
            return Err(format!("Profile '{new_name}' already exists"));
        }
        let Some(prof) = self
            .config
            .profile
            .iter_mut()
            .find(|p| p.name.eq_ignore_ascii_case(old_name))
        else {
            return Err(format!("Profile '{old_name}' not found"));
        };
        prof.name = new_name.to_string();
        config::save_config(&self.config)?;
        if self.active_profile.eq_ignore_ascii_case(old_name) {
            self.active_profile = new_name.to_string();
        }
        if self
            .manual_profile
            .as_deref()
            .is_some_and(|m| m.eq_ignore_ascii_case(old_name))
        {
            self.manual_profile = Some(new_name.to_string());
        }
        self.broadcast();
        Ok(())
    }

    fn delete_profile(&mut self, name: &str) -> Result<(), String> {
        if name.eq_ignore_ascii_case("default") {
            return Err("Cannot delete the default profile".into());
        }
        let before = self.config.profile.len();
        self.config
            .profile
            .retain(|p| !p.name.eq_ignore_ascii_case(name));
        if self.config.profile.len() == before {
            return Err(format!("Profile '{name}' not found"));
        }
        config::save_config(&self.config)?;
        if self
            .manual_profile
            .as_deref()
            .is_some_and(|m| m.eq_ignore_ascii_case(name))
        {
            self.manual_profile = None;
        }
        if self.active_profile.eq_ignore_ascii_case(name) {
            self.apply_profile_by_name("default");
        } else {
            self.broadcast();
        }
        Ok(())
    }

    fn focused_window() -> Option<(String, String)> {
        let out = std::process::Command::new("hyprctl")
            .args(["activewindow", "-j"])
            .output()
            .ok()?;
        let text = String::from_utf8(out.stdout).ok()?;
        let class = json::extract_all_strings(&text, "class").into_iter().next()?;
        let title = json::extract_all_strings(&text, "title")
            .into_iter()
            .next()
            .unwrap_or_default();
        if class.trim().is_empty() {
            return None;
        }
        Some((class, title))
    }

    fn list_open_windows() -> Vec<String> {
        let Ok(out) = std::process::Command::new("hyprctl")
            .args(["clients", "-j"])
            .output()
        else {
            return Vec::new();
        };
        let Ok(text) = String::from_utf8(out.stdout) else {
            return Vec::new();
        };
        let mut set: HashSet<String> = HashSet::new();
        for c in json::extract_all_strings(&text, "class") {
            let c = c.trim();
            if !c.is_empty() {
                set.insert(c.to_string());
            }
        }
        let mut list: Vec<String> = set.into_iter().collect();
        list.sort();
        list
    }

    fn status(&self) -> DaemonStatus {
        DaemonStatus {
            connected: self.device.is_some(),
            active_profile: self.active_profile.clone(),
            auto_switch: self.manual_profile.is_none(),
            active_window_class: self.active_window_class.clone(),
            profiles: self.profile_names(),
            open_windows: Self::list_open_windows(),
            buttons: self.active_button_names.clone(),
            device: self.snapshot.clone(),
        }
    }

    fn handle_request(&mut self, req: IpcRequest) -> IpcResponse {
        self.ensure_device();
        let mut changed = false;
        let res: Result<(), String> = match req {
            IpcRequest::Status | IpcRequest::Watch => {
                self.refresh_snapshot();
                Ok(())
            }
            IpcRequest::SetDpi { dpi } => match self.device.as_mut() {
                Some(dev) => {
                    changed = true;
                    dev.set_dpi(dpi).map_err(|e| e.to_string())
                }
                None => Err("No Logitech device connected".into()),
            },
            IpcRequest::StepDpi { delta } => match self.device.as_mut() {
                Some(dev) => {
                    changed = true;
                    let cur = dev.read_dpi().unwrap_or(1000) as i32;
                    let next = (cur + delta as i32).clamp(200, 8000) as u16;
                    dev.set_dpi(next).map_err(|e| e.to_string())
                }
                None => Err("No Logitech device connected".into()),
            },
            IpcRequest::SetSmartShift { ratchet } => match self.device.as_mut() {
                Some(dev) => {
                    changed = true;
                    dev.set_smartshift(ratchet, None, None)
                        .map_err(|e| e.to_string())
                }
                None => Err("No Logitech device connected".into()),
            },
            IpcRequest::ToggleSmartShift => match self.device.as_mut() {
                Some(dev) => {
                    changed = true;
                    let cur = dev.read_smartshift().map(|(r, _, _)| r).unwrap_or(true);
                    dev.set_smartshift(!cur, None, None)
                        .map_err(|e| e.to_string())
                }
                None => Err("No Logitech device connected".into()),
            },
            IpcRequest::ToggleScrollInvert => match self.device.as_mut() {
                Some(dev) => {
                    changed = true;
                    let cur = dev.read_scroll_invert().unwrap_or(false);
                    dev.set_scroll_invert(!cur).map_err(|e| e.to_string())
                }
                None => Err("No Logitech device connected".into()),
            },
            IpcRequest::ToggleThumbInvert => match self.device.as_mut() {
                Some(dev) => {
                    changed = true;
                    let cur = dev.read_thumb_invert().unwrap_or(false);
                    dev.set_thumb_invert(!cur).map_err(|e| e.to_string())
                }
                None => Err("No Logitech device connected".into()),
            },
            IpcRequest::SwitchHost { index } => match self.device.as_mut() {
                Some(dev) => dev.switch_host(index).map_err(|e| e.to_string()),
                None => Err("No Logitech device connected".into()),
            },
            IpcRequest::SetHaptic { level } => match self.device.as_mut() {
                Some(dev) => {
                    changed = true;
                    dev.set_haptic(level).map_err(|e| e.to_string())
                }
                None => Err("No Logitech device connected".into()),
            },
            IpcRequest::StepHaptic { delta } => match self.device.as_mut() {
                Some(dev) => {
                    changed = true;
                    let cur = dev.read_haptic().unwrap_or(50) as i32;
                    let next = (cur + delta as i32).clamp(0, 100) as u8;
                    dev.set_haptic(next).map_err(|e| e.to_string())
                }
                None => Err("No Logitech device connected".into()),
            },
            IpcRequest::SetProfile { ref name } => {
                if name.eq_ignore_ascii_case("auto") {
                    self.manual_profile = None;
                    let (cls, title) = Self::focused_window()
                        .unwrap_or_else(|| (self.active_window_class.clone(), String::new()));
                    self.on_window_changed(&cls, &title);
                    changed = true;
                } else {
                    self.manual_profile = Some(name.clone());
                    self.apply_profile_by_name(name);
                }
                Ok(())
            }
            IpcRequest::CreateProfile {
                ref name,
                ref class_regex,
            } => self.create_profile(name, class_regex),
            IpcRequest::RenameProfile {
                ref old_name,
                ref new_name,
            } => self.rename_profile(old_name, new_name),
            IpcRequest::DeleteProfile { ref name } => self.delete_profile(name),
            IpcRequest::SetButton {
                ref profile,
                ref button,
                ref combo,
            } => self.set_button_mapping(profile, button, combo),
            IpcRequest::Reload => {
                self.config = config::load_or_create_config();
                let prof = self.active_profile.clone();
                self.apply_profile_by_name(&prof);
                Ok(())
            }
        };

        if changed && res.is_ok() {
            self.refresh_snapshot();
            self.broadcast();
        }

        match res {
            Ok(()) => IpcResponse {
                ok: true,
                error: None,
                status: Some(self.status()),
            },
            Err(e) => IpcResponse {
                ok: false,
                error: Some(e),
                status: Some(self.status()),
            },
        }
    }

    fn poll_device_events(&mut self) {
        let Some(dev) = self.device.as_mut() else {
            return;
        };
        if let Some(ev) = dev.poll_event(40) {
            match ev {
                HidppEvent::DivertedCids(pressed_vec) => {
                    let pressed: HashSet<u16> = pressed_vec.into_iter().collect();
                    for &cid in pressed.difference(&self.prev_pressed_cids) {
                        if let Some(action) = self.active_buttons.get(&cid).cloned() {
                            eprintln!("Diverted button 0x{:04X} -> {}", cid, action);
                            if let Some(cmd) = action.strip_prefix("exec:") {
                                let cmd = cmd.trim().to_string();
                                if !cmd.is_empty() {
                                    let _ = std::process::Command::new("sh")
                                        .arg("-c")
                                        .arg(cmd)
                                        .spawn();
                                }
                            } else if let Some(vkbd) = self.vkbd.as_mut() {
                                let _ = vkbd.send_combo(&action);
                            }
                        }
                    }
                    self.prev_pressed_cids = pressed;
                }
                HidppEvent::HardwareStateChanged => {
                    // Mouse may have woken from BLE sleep (resetting temporary diverts); re-assert them.
                    let cids: Vec<u16> = self.diverted_cids.iter().copied().collect();
                    if let Some(dev) = self.device.as_mut() {
                        for cid in cids {
                            let _ = dev.set_cid_divert(cid, true);
                        }
                    }
                    self.refresh_snapshot();
                    self.broadcast();
                }
            }
        }
    }
}

fn run_daemon() {
    let cfg = config::load_or_create_config();
    let state = Arc::new(Mutex::new(DaemonState::new(cfg)));

    {
        let mut s = state.lock().unwrap();
        s.ensure_device();
    }

    // Hyprland activewindow listener thread
    let (win_tx, win_rx) = mpsc::channel();
    hyprland::spawn_window_listener(win_tx);
    {
        let state = Arc::clone(&state);
        thread::spawn(move || {
            for ev in win_rx {
                let mut s = state.lock().unwrap();
                s.on_window_changed(&ev.class, &ev.title);
            }
        });
    }

    // IPC Unix socket server thread
    let sock_path = socket_path();
    let _ = fs::remove_file(&sock_path);
    let listener = UnixListener::bind(&sock_path)
        .unwrap_or_else(|e| panic!("Failed to bind {}: {e}", sock_path.display()));
    {
        let state = Arc::clone(&state);
        thread::spawn(move || {
            for stream in listener.incoming().flatten() {
                let mut line = String::new();
                let read_ok = {
                    let mut reader = BufReader::new(&stream);
                    reader.read_line(&mut line).is_ok() && !line.trim().is_empty()
                };
                if !read_ok {
                    continue;
                }
                match IpcRequest::from_json(line.trim()) {
                    Ok(IpcRequest::Watch) => {
                        state.lock().unwrap().add_watcher(stream);
                    }
                    Ok(req) => {
                        let resp = state.lock().unwrap().handle_request(req);
                        let mut writer = &stream;
                        let _ = writeln!(writer, "{}", resp.to_json());
                    }
                    Err(e) => {
                        let resp = IpcResponse {
                            ok: false,
                            error: Some(format!("Invalid JSON request: {e}")),
                            status: None,
                        };
                        let mut writer = &stream;
                        let _ = writeln!(writer, "{}", resp.to_json());
                    }
                }
            }
        });
    }

    eprintln!("omarchy-logi daemon listening on {}", sock_path.display());

    loop {
        {
            let mut s = state.lock().unwrap();
            s.ensure_device();
            if s.device.is_some() && s.last_battery_poll.elapsed() > Duration::from_secs(120) {
                s.refresh_snapshot();
                s.broadcast();
            }
            s.poll_device_events();
        }
        thread::sleep(Duration::from_millis(15));
    }
}

fn print_usage() {
    eprintln!(
        "Usage: omarchy-logi <command> [args]\n\
         \n\
         Commands:\n\
           daemon                              Run the HID++ 2.0 + Hyprland IPC daemon\n\
           status                              Print current device & profile state as JSON\n\
           watch                               Stream real-time JSON status updates\n\
           set-dpi <200..8000>                 Set mouse DPI\n\
           step-dpi <+N|-N>                    Adjust DPI by delta\n\
           set-smartshift <ratchet|freespin>   Set SmartShift wheel mode\n\
           toggle-smartshift                   Toggle SmartShift ratchet / free-spin\n\
           toggle-scroll-invert                Toggle natural/inverted scroll wheel\n\
           toggle-thumb-invert                 Toggle inverted thumb wheel\n\
           switch-host <1..6>                  Switch Easy-Switch host slot\n\
           set-haptic <0..100>                 Set haptic feedback level (0 = off)\n\
           step-haptic <+N|-N>                 Adjust haptic level by delta\n\
           set-profile <name|auto>             Switch profile manually or return to auto\n\
           create-profile <name> [class_regex] Create a new per-app profile\n\
           rename-profile <old> <new>          Rename an existing profile\n\
           delete-profile <name>               Delete an existing profile\n\
           set-button <profile> <btn> <combo>  Map button (back|forward|gesture|haptic|middle) or 'native'\n\
           reload                              Reload ~/.config/omarchy-logi/config.toml"
    );
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.is_empty() {
        print_usage();
        std::process::exit(1);
    }

    let req = match args[0].as_str() {
        "daemon" => {
            run_daemon();
            return;
        }
        "watch" => {
            if let Err(e) = run_watch_client() {
                eprintln!("{e}");
                std::process::exit(1);
            }
            return;
        }
        "status" => IpcRequest::Status,
        "set-dpi" => {
            let dpi = args
                .get(1)
                .and_then(|s| s.parse::<u16>().ok())
                .unwrap_or_else(|| {
                    eprintln!("Error: expected numeric DPI");
                    std::process::exit(1);
                });
            IpcRequest::SetDpi { dpi }
        }
        "step-dpi" => {
            let delta = args
                .get(1)
                .and_then(|s| s.parse::<i16>().ok())
                .unwrap_or_else(|| {
                    eprintln!("Error: expected numeric delta");
                    std::process::exit(1);
                });
            IpcRequest::StepDpi { delta }
        }
        "set-smartshift" => {
            let mode = args.get(1).map(|s| s.as_str()).unwrap_or("");
            let ratchet = match mode {
                "ratchet" => true,
                "freespin" => false,
                _ => {
                    eprintln!("Error: expected 'ratchet' or 'freespin'");
                    std::process::exit(1);
                }
            };
            IpcRequest::SetSmartShift { ratchet }
        }
        "toggle-smartshift" => IpcRequest::ToggleSmartShift,
        "toggle-scroll-invert" => IpcRequest::ToggleScrollInvert,
        "toggle-thumb-invert" => IpcRequest::ToggleThumbInvert,
        "switch-host" => {
            let slot = args
                .get(1)
                .and_then(|s| s.parse::<u8>().ok())
                .filter(|&n| (1..=6).contains(&n))
                .unwrap_or_else(|| {
                    eprintln!("Error: expected host slot 1..6");
                    std::process::exit(1);
                });
            IpcRequest::SwitchHost { index: slot - 1 }
        }
        "set-haptic" => {
            let level = args
                .get(1)
                .and_then(|s| s.parse::<u8>().ok())
                .unwrap_or_else(|| {
                    eprintln!("Error: expected 0..100");
                    std::process::exit(1);
                });
            IpcRequest::SetHaptic { level }
        }
        "step-haptic" => {
            let delta = args
                .get(1)
                .and_then(|s| s.parse::<i16>().ok())
                .unwrap_or_else(|| {
                    eprintln!("Error: expected numeric delta");
                    std::process::exit(1);
                });
            IpcRequest::StepHaptic { delta }
        }
        "set-profile" => {
            let name = args.get(1).cloned().unwrap_or_else(|| {
                eprintln!("Error: expected profile name or 'auto'");
                std::process::exit(1);
            });
            IpcRequest::SetProfile { name }
        }
        "create-profile" => {
            let name = args.get(1).cloned().unwrap_or_else(|| {
                eprintln!("Error: expected create-profile <name> [class_regex]");
                std::process::exit(1);
            });
            let class_regex = args.get(2).cloned().unwrap_or_else(|| format!("(?i){name}"));
            IpcRequest::CreateProfile { name, class_regex }
        }
        "rename-profile" => {
            if args.len() < 3 {
                eprintln!("Error: expected rename-profile <old_name> <new_name>");
                std::process::exit(1);
            }
            IpcRequest::RenameProfile {
                old_name: args[1].clone(),
                new_name: args[2].clone(),
            }
        }
        "delete-profile" => {
            let name = args.get(1).cloned().unwrap_or_else(|| {
                eprintln!("Error: expected delete-profile <name>");
                std::process::exit(1);
            });
            IpcRequest::DeleteProfile { name }
        }
        "set-button" => {
            if args.len() < 4 {
                eprintln!("Error: expected set-button <profile> <button> <combo|native>");
                std::process::exit(1);
            }
            IpcRequest::SetButton {
                profile: args[1].clone(),
                button: args[2].clone(),
                combo: args[3..].join(" "),
            }
        }
        "reload" => IpcRequest::Reload,
        "-h" | "--help" | "help" => {
            print_usage();
            return;
        }
        other => {
            eprintln!("Unknown command: {other}");
            print_usage();
            std::process::exit(1);
        }
    };

    match send_request_raw(&req) {
        Ok((ok, raw)) => {
            println!("{raw}");
            if !ok {
                std::process::exit(1);
            }
        }
        Err(e) => {
            eprintln!("{e}");
            std::process::exit(1);
        }
    }
}
