use std::collections::HashMap;
use std::env;
use std::fs;
use std::path::PathBuf;

use regex::Regex;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AppConfig {
    #[serde(default)]
    pub default: ProfileSettings,
    #[serde(default)]
    pub profile: Vec<AppProfile>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct ProfileSettings {
    pub dpi: Option<u16>,
    /// "ratchet" or "freespin"
    pub smartshift: Option<String>,
    pub smartshift_threshold: Option<u8>,
    pub smartshift_torque: Option<u8>,
    pub scroll_invert: Option<bool>,
    pub thumb_invert: Option<bool>,
    pub haptic: Option<u8>,
    /// Map of Logitech button name (back, forward, gesture, haptic, middle) -> key combo (e.g. "Ctrl+Tab")
    #[serde(default)]
    pub buttons: HashMap<String, String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AppProfile {
    pub name: String,
    /// Optional regex matching Hyprland window class
    pub class: Option<String>,
    /// Optional regex matching Hyprland window title
    pub title: Option<String>,
    #[serde(flatten)]
    pub settings: ProfileSettings,
}

impl AppProfile {
    pub fn matches(&self, win_class: &str, win_title: &str) -> bool {
        let class_ok = match &self.class {
            Some(pat) => Regex::new(pat).map(|r| r.is_match(win_class)).unwrap_or(false),
            None => true,
        };
        let title_ok = match &self.title {
            Some(pat) => Regex::new(pat).map(|r| r.is_match(win_title)).unwrap_or(false),
            None => true,
        };
        (self.class.is_some() || self.title.is_some()) && class_ok && title_ok
    }
}

pub fn config_path() -> PathBuf {
    let base = env::var("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| {
            let home = env::var("HOME").unwrap_or_else(|_| "/tmp".into());
            PathBuf::from(home).join(".config")
        });
    base.join("omarchy-logi").join("config.toml")
}

pub fn default_config_toml() -> &'static str {
    r#"# omarchy-logi configuration
# Profiles are matched top-to-bottom against Hyprland's active window (class / title regex).

[default]
dpi = 1200
smartshift = "ratchet"
smartshift_threshold = 12
smartshift_torque = 75
haptic = 60

[default.buttons]
# Available buttons: middle, back, forward, gesture, smartshift, haptic
# Values are key combos emitted via /dev/uinput (e.g. "Super+Space", "Ctrl+Tab").
# Leave commented out to keep the button's native hardware action.
# gesture = "Super+Space"

[[profile]]
name = "AoE2"
class = "(?i)(steam_app_813780|AoE2DE)"
dpi = 1600
smartshift = "ratchet"
haptic = 40
# [profile.buttons]
# back = "H"
# forward = "Period"

[[profile]]
name = "Browser"
class = "(?i)(google-chrome|chromium|firefox|brave)"
dpi = 1200
smartshift = "freespin"
haptic = 60
"#
}

pub fn save_config(cfg: &AppConfig) -> Result<(), String> {
    let path = config_path();
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let content = toml::to_string_pretty(cfg).map_err(|e| e.to_string())?;
    fs::write(&path, content).map_err(|e| e.to_string())
}

pub fn load_or_create_config() -> AppConfig {
    let path = config_path();
    if !path.exists() {
        if let Some(parent) = path.parent() {
            let _ = fs::create_dir_all(parent);
        }
        let _ = fs::write(&path, default_config_toml());
    }

    match fs::read_to_string(&path) {
        Ok(content) => toml::from_str(&content).unwrap_or_else(|e| {
            eprintln!("Warning: failed to parse {}: {e}; using defaults", path.display());
            AppConfig {
                default: ProfileSettings::default(),
                profile: Vec::new(),
            }
        }),
        Err(_) => AppConfig {
            default: ProfileSettings::default(),
            profile: Vec::new(),
        },
    }
}
