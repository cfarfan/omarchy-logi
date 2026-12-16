use std::collections::HashMap;
use std::env;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;

use serde::{Deserialize, Serialize};

use crate::hidpp::DeviceState;

pub fn socket_path() -> PathBuf {
    let runtime = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".into());
    PathBuf::from(runtime).join("omarchy-logi.sock")
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(tag = "cmd", rename_all = "snake_case")]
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
    CreateProfile {
        name: String,
        class_regex: String,
    },
    RenameProfile {
        old_name: String,
        new_name: String,
    },
    DeleteProfile { name: String },
    SetButton {
        profile: String,
        button: String,
        combo: String,
    },
    Reload,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DaemonStatus {
    pub connected: bool,
    pub active_profile: String,
    pub active_window_class: String,
    pub profiles: Vec<String>,
    pub open_windows: Vec<String>,
    pub buttons: HashMap<String, String>,
    pub device: Option<DeviceState>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct IpcResponse {
    pub ok: bool,
    pub error: Option<String>,
    pub status: Option<DaemonStatus>,
}

pub fn send_request(req: &IpcRequest) -> Result<IpcResponse, String> {
    let path = socket_path();
    let mut stream = UnixStream::connect(&path)
        .map_err(|e| format!("Failed to connect to {} (is daemon running?): {e}", path.display()))?;
    let line = serde_json::to_string(req).map_err(|e| e.to_string())?;
    writeln!(stream, "{line}").map_err(|e| e.to_string())?;
    stream.flush().map_err(|e| e.to_string())?;

    let mut reader = BufReader::new(stream);
    let mut resp_line = String::new();
    reader.read_line(&mut resp_line).map_err(|e| e.to_string())?;
    serde_json::from_str(&resp_line).map_err(|e| format!("Invalid daemon response: {e}"))
}

pub fn run_watch_client() -> Result<(), String> {
    let path = socket_path();
    let mut stream = UnixStream::connect(&path)
        .map_err(|e| format!("Failed to connect to {}: {e}", path.display()))?;
    let line = serde_json::to_string(&IpcRequest::Watch).map_err(|e| e.to_string())?;
    writeln!(stream, "{line}").map_err(|e| e.to_string())?;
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
