use std::collections::HashMap;
use std::env;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;

use crate::hidpp::DeviceState;
use crate::json;

pub fn socket_path() -> PathBuf {
    let runtime = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(runtime).join("omarchy-logi.sock")
}

#[derive(Debug)]
pub enum IpcRequest {
    Status,
    Watch,
    SetDpi { dpi: u16 },
    StepDpi { delta: i16 },
    SetSmartShift { ratchet: bool },
    ToggleSmartShift,
    ToggleScrollInvert,
    ToggleThumbInvert,
    SetHaptic { level: u8 },
    StepHaptic { delta: i16 },
    SwitchHost { index: u8 },
    SetProfile { name: String },
    CreateProfile { name: String, class_regex: String },
    RenameProfile { old_name: String, new_name: String },
    DeleteProfile { name: String },
    SetButton { profile: String, button: String, combo: String },
    Reload,
}

impl IpcRequest {
    pub fn to_json(&self) -> String {
        match self {
            Self::Status => r#"{"cmd":"status"}"#.to_string(),
            Self::Watch => r#"{"cmd":"watch"}"#.to_string(),
            Self::SetDpi { dpi } => format!(r#"{{"cmd":"set_dpi","dpi":{dpi}}}"#),
            Self::StepDpi { delta } => format!(r#"{{"cmd":"step_dpi","delta":{delta}}}"#),
            Self::SetSmartShift { ratchet } => {
                format!(r#"{{"cmd":"set_smart_shift","ratchet":{ratchet}}}"#)
            }
            Self::ToggleSmartShift => r#"{"cmd":"toggle_smart_shift"}"#.to_string(),
            Self::ToggleScrollInvert => r#"{"cmd":"toggle_scroll_invert"}"#.to_string(),
            Self::ToggleThumbInvert => r#"{"cmd":"toggle_thumb_invert"}"#.to_string(),
            Self::SetHaptic { level } => format!(r#"{{"cmd":"set_haptic","level":{level}}}"#),
            Self::StepHaptic { delta } => format!(r#"{{"cmd":"step_haptic","delta":{delta}}}"#),
            Self::SwitchHost { index } => format!(r#"{{"cmd":"switch_host","index":{index}}}"#),
            Self::SetProfile { name } => {
                format!(r#"{{"cmd":"set_profile","name":{}}}"#, json::escape_str(name))
            }
            Self::CreateProfile { name, class_regex } => format!(
                r#"{{"cmd":"create_profile","name":{},"class_regex":{}}}"#,
                json::escape_str(name),
                json::escape_str(class_regex)
            ),
            Self::RenameProfile { old_name, new_name } => format!(
                r#"{{"cmd":"rename_profile","old_name":{},"new_name":{}}}"#,
                json::escape_str(old_name),
                json::escape_str(new_name)
            ),
            Self::DeleteProfile { name } => format!(
                r#"{{"cmd":"delete_profile","name":{}}}"#,
                json::escape_str(name)
            ),
            Self::SetButton {
                profile,
                button,
                combo,
            } => format!(
                r#"{{"cmd":"set_button","profile":{},"button":{},"combo":{}}}"#,
                json::escape_str(profile),
                json::escape_str(button),
                json::escape_str(combo)
            ),
            Self::Reload => r#"{"cmd":"reload"}"#.to_string(),
        }
    }

    pub fn from_json(s: &str) -> Result<Self, String> {
        let cmd = json::get_str(s, "cmd").ok_or_else(|| "Missing cmd".to_string())?;
        match cmd.as_str() {
            "status" => Ok(Self::Status),
            "watch" => Ok(Self::Watch),
            "set_dpi" => Ok(Self::SetDpi {
                dpi: json::get_i64(s, "dpi").ok_or("Missing dpi")? as u16,
            }),
            "step_dpi" => Ok(Self::StepDpi {
                delta: json::get_i64(s, "delta").ok_or("Missing delta")? as i16,
            }),
            "set_smart_shift" => Ok(Self::SetSmartShift {
                ratchet: json::get_bool(s, "ratchet").ok_or("Missing ratchet")?,
            }),
            "toggle_smart_shift" => Ok(Self::ToggleSmartShift),
            "toggle_scroll_invert" => Ok(Self::ToggleScrollInvert),
            "toggle_thumb_invert" => Ok(Self::ToggleThumbInvert),
            "set_haptic" => Ok(Self::SetHaptic {
                level: json::get_i64(s, "level").ok_or("Missing level")? as u8,
            }),
            "step_haptic" => Ok(Self::StepHaptic {
                delta: json::get_i64(s, "delta").ok_or("Missing delta")? as i16,
            }),
            "switch_host" => Ok(Self::SwitchHost {
                index: json::get_i64(s, "index").ok_or("Missing index")? as u8,
            }),
            "set_profile" => Ok(Self::SetProfile {
                name: json::get_str(s, "name").ok_or("Missing name")?,
            }),
            "create_profile" => Ok(Self::CreateProfile {
                name: json::get_str(s, "name").ok_or("Missing name")?,
                class_regex: json::get_str(s, "class_regex").unwrap_or_default(),
            }),
            "rename_profile" => Ok(Self::RenameProfile {
                old_name: json::get_str(s, "old_name").ok_or("Missing old_name")?,
                new_name: json::get_str(s, "new_name").ok_or("Missing new_name")?,
            }),
            "delete_profile" => Ok(Self::DeleteProfile {
                name: json::get_str(s, "name").ok_or("Missing name")?,
            }),
            "set_button" => Ok(Self::SetButton {
                profile: json::get_str(s, "profile").ok_or("Missing profile")?,
                button: json::get_str(s, "button").ok_or("Missing button")?,
                combo: json::get_str(s, "combo").unwrap_or_default(),
            }),
            "reload" => Ok(Self::Reload),
            other => Err(format!("Unknown cmd '{other}'")),
        }
    }
}

#[derive(Debug, Clone)]
pub struct DaemonStatus {
    pub connected: bool,
    pub active_profile: String,
    pub auto_switch: bool,
    pub active_window_class: String,
    pub profiles: Vec<String>,
    pub open_windows: Vec<String>,
    pub buttons: HashMap<String, String>,
    pub device: Option<DeviceState>,
}

impl DaemonStatus {
    pub fn to_json(&self) -> String {
        let profiles_json: Vec<String> = self.profiles.iter().map(|s| json::escape_str(s)).collect();
        let windows_json: Vec<String> = self
            .open_windows
            .iter()
            .map(|s| json::escape_str(s))
            .collect();
        let mut btn_pairs: Vec<String> = self
            .buttons
            .iter()
            .map(|(k, v)| format!("{}:{}", json::escape_str(k), json::escape_str(v)))
            .collect();
        btn_pairs.sort();

        let dev_json = match &self.device {
            None => "null".to_string(),
            Some(d) => {
                let hosts: Vec<String> = d
                    .hosts
                    .iter()
                    .map(|h| {
                        format!(
                            r#"{{"index":{},"name":{},"active":{}}}"#,
                            h.index,
                            json::escape_str(&h.name),
                            h.active
                        )
                    })
                    .collect();
                let controls: Vec<String> = d
                    .controls
                    .iter()
                    .map(|c| {
                        format!(
                            r#"{{"cid":{},"slug":{},"name":{}}}"#,
                            c.cid,
                            json::escape_str(&c.slug),
                            json::escape_str(&c.name)
                        )
                    })
                    .collect();
                format!(
                    r#"{{"path":{},"name":{},"vid":{},"pid":{},"battery_pct":{},"battery_charging":{},"dpi":{},"smartshift_ratchet":{},"smartshift_threshold":{},"smartshift_torque":{},"scroll_invert":{},"thumb_invert":{},"haptic_level":{},"hosts":[{}],"controls":[{}],"has_haptic":{},"has_smartshift":{},"has_dpi":{},"has_scroll_invert":{},"has_thumb_invert":{},"has_reprog":{}}}"#,
                    json::escape_str(&d.path),
                    json::escape_str(&d.name),
                    d.vid,
                    d.pid,
                    json::opt_u8(d.battery_pct),
                    d.battery_charging,
                    json::opt_u16(d.dpi),
                    json::opt_bool(d.smartshift_ratchet),
                    json::opt_u8(d.smartshift_threshold),
                    json::opt_u8(d.smartshift_torque),
                    json::opt_bool(d.scroll_invert),
                    json::opt_bool(d.thumb_invert),
                    json::opt_u8(d.haptic_level),
                    hosts.join(","),
                    controls.join(","),
                    d.has_haptic,
                    d.has_smartshift,
                    d.has_dpi,
                    d.has_scroll_invert,
                    d.has_thumb_invert,
                    d.has_reprog,
                )
            }
        };

        format!(
            r#"{{"connected":{},"active_profile":{},"auto_switch":{},"active_window_class":{},"profiles":[{}],"open_windows":[{}],"buttons":{{{}}},"device":{}}}"#,
            self.connected,
            json::escape_str(&self.active_profile),
            self.auto_switch,
            json::escape_str(&self.active_window_class),
            profiles_json.join(","),
            windows_json.join(","),
            btn_pairs.join(","),
            dev_json
        )
    }
}

#[derive(Debug)]
pub struct IpcResponse {
    pub ok: bool,
    pub error: Option<String>,
    pub status: Option<DaemonStatus>,
}

impl IpcResponse {
    pub fn to_json(&self) -> String {
        let err = match &self.error {
            Some(e) => json::escape_str(e),
            None => "null".to_string(),
        };
        let st = match &self.status {
            Some(s) => s.to_json(),
            None => "null".to_string(),
        };
        format!(r#"{{"ok":{},"error":{},"status":{}}}"#, self.ok, err, st)
    }
}

pub fn send_request_raw(req: &IpcRequest) -> Result<(bool, String), String> {
    let path = socket_path();
    let mut stream = UnixStream::connect(&path)
        .map_err(|e| format!("Failed to connect to {} (is daemon running?): {e}", path.display()))?;
    writeln!(stream, "{}", req.to_json()).map_err(|e| e.to_string())?;
    stream.flush().map_err(|e| e.to_string())?;

    let mut reader = BufReader::new(stream);
    let mut resp_line = String::new();
    reader.read_line(&mut resp_line).map_err(|e| e.to_string())?;
    let trimmed = resp_line.trim().to_string();
    let ok = json::get_bool(&trimmed, "ok").unwrap_or(false);
    Ok((ok, trimmed))
}

pub fn run_watch_client() -> Result<(), String> {
    let path = socket_path();
    let mut stream = UnixStream::connect(&path)
        .map_err(|e| format!("Failed to connect to {}: {e}", path.display()))?;
    writeln!(stream, "{}", IpcRequest::Watch.to_json()).map_err(|e| e.to_string())?;
    stream.flush().map_err(|e| e.to_string())?;

    let reader = BufReader::new(stream);
    let mut stdout = std::io::stdout().lock();
    for line in reader.lines().map_while(Result::ok) {
        if writeln!(stdout, "{line}").is_err() || stdout.flush().is_err() {
            break;
        }
    }
    Ok(())
}
