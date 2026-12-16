use std::collections::HashMap;
use std::env;
use std::fs;
use std::path::PathBuf;

#[derive(Debug, Clone)]
pub struct AppConfig {
    pub default: ProfileSettings,
    pub profile: Vec<AppProfile>,
}

#[derive(Debug, Clone, Default)]
pub struct ProfileSettings {
    pub dpi: Option<u16>,
    pub smartshift: Option<String>,
    pub smartshift_threshold: Option<u8>,
    pub smartshift_torque: Option<u8>,
    pub scroll_invert: Option<bool>,
    pub thumb_invert: Option<bool>,
    pub haptic: Option<u8>,
    pub buttons: HashMap<String, String>,
}

#[derive(Debug, Clone)]
pub struct AppProfile {
    pub name: String,
    pub class: Option<String>,
    pub title: Option<String>,
    pub settings: ProfileSettings,
}

/// Lightweight matcher supporting `(?i)` prefix, outer `(...)`, `|` alternatives, and `*` wildcards.
fn pattern_matches(pattern: &str, text: &str) -> bool {
    let (ci, rest) = if let Some(r) = pattern.strip_prefix("(?i)") {
        (true, r)
    } else {
        (false, pattern)
    };
    let rest = rest
        .strip_prefix('(')
        .and_then(|s| s.strip_suffix(')'))
        .unwrap_or(rest);

    let hay = if ci {
        text.to_ascii_lowercase()
    } else {
        text.to_string()
    };

    for alt in rest.split('|') {
        let alt = alt.trim();
        if alt.is_empty() {
            continue;
        }
        let pat = if ci {
            alt.to_ascii_lowercase()
        } else {
            alt.to_string()
        };
        if pat.contains('*') {
            if wildcard_match(&pat, &hay) {
                return true;
            }
        } else if hay.contains(&pat) {
            return true;
        }
    }
    false
}

fn wildcard_match(pat: &str, text: &str) -> bool {
    let parts: Vec<&str> = pat.split('*').collect();
    let mut idx = 0;
    for part in parts {
        if part.is_empty() {
            continue;
        }
        if let Some(found) = text[idx..].find(part) {
            idx += found + part.len();
        } else {
            return false;
        }
    }
    true
}

impl AppProfile {
    pub fn matches(&self, win_class: &str, win_title: &str) -> bool {
        let class_ok = match &self.class {
            Some(pat) => pattern_matches(pat, win_class),
            None => true,
        };
        let title_ok = match &self.title {
            Some(pat) => pattern_matches(pat, win_title),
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
# Profiles are matched top-to-bottom against Hyprland's active window (class / title).

[default]
dpi = 1200
smartshift = "ratchet"
smartshift_threshold = 12
smartshift_torque = 75
haptic = 60

[[profile]]
name = "AoE2"
class = "(?i)(steam_app_813780|AoE2DE)"
dpi = 1600
smartshift = "ratchet"
haptic = 40

[[profile]]
name = "Browser"
class = "(?i)(google-chrome|chromium|firefox|brave)"
dpi = 1200
smartshift = "freespin"
haptic = 60
"#
}

fn toml_quote(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            other => out.push(other),
        }
    }
    out.push('"');
    out
}

fn unquote(raw: &str) -> String {
    let s = raw.trim();
    if let Some(inner) = s.strip_prefix('"').and_then(|x| x.strip_suffix('"')) {
        let mut out = String::with_capacity(inner.len());
        let mut chars = inner.chars();
        while let Some(c) = chars.next() {
            if c == '\\' {
                if let Some(next) = chars.next() {
                    out.push(next);
                }
            } else {
                out.push(c);
            }
        }
        return out;
    }
    if let Some(inner) = s.strip_prefix('\'').and_then(|x| x.strip_suffix('\'')) {
        return inner.to_string();
    }
    s.to_string()
}

fn strip_comment(line: &str) -> &str {
    let mut in_quotes = false;
    let mut escaped = false;
    for (i, c) in line.char_indices() {
        if escaped {
            escaped = false;
            continue;
        }
        match c {
            '\\' if in_quotes => escaped = true,
            '"' => in_quotes = !in_quotes,
            '#' if !in_quotes => return &line[..i],
            _ => {}
        }
    }
    line
}

fn apply_setting(settings: &mut ProfileSettings, key: &str, val: &str) {
    match key {
        "dpi" => settings.dpi = val.parse().ok(),
        "smartshift" => settings.smartshift = Some(unquote(val)),
        "smartshift_threshold" => settings.smartshift_threshold = val.parse().ok(),
        "smartshift_torque" => settings.smartshift_torque = val.parse().ok(),
        "scroll_invert" => settings.scroll_invert = val.parse().ok(),
        "thumb_invert" => settings.thumb_invert = val.parse().ok(),
        "haptic" => settings.haptic = val.parse().ok(),
        _ => {}
    }
}

fn parse_config(content: &str) -> AppConfig {
    enum Section {
        None,
        Default,
        DefaultButtons,
        Profile,
        ProfileButtons,
    }

    let mut cfg = AppConfig {
        default: ProfileSettings::default(),
        profile: Vec::new(),
    };
    let mut sec = Section::None;

    for raw_line in content.lines() {
        let line = strip_comment(raw_line).trim();
        if line.is_empty() {
            continue;
        }
        match line {
            "[default]" => {
                sec = Section::Default;
                continue;
            }
            "[default.buttons]" => {
                sec = Section::DefaultButtons;
                continue;
            }
            "[[profile]]" => {
                cfg.profile.push(AppProfile {
                    name: String::new(),
                    class: None,
                    title: None,
                    settings: ProfileSettings::default(),
                });
                sec = Section::Profile;
                continue;
            }
            "[profile.buttons]" => {
                sec = Section::ProfileButtons;
                continue;
            }
            _ => {}
        }

        let Some((k, v)) = line.split_once('=') else {
            continue;
        };
        let key = k.trim();
        let val = v.trim();

        match sec {
            Section::None => {}
            Section::Default => apply_setting(&mut cfg.default, key, val),
            Section::DefaultButtons => {
                let s = unquote(val);
                if !s.is_empty() {
                    cfg.default.buttons.insert(key.to_string(), s);
                }
            }
            Section::Profile => {
                if let Some(p) = cfg.profile.last_mut() {
                    match key {
                        "name" => p.name = unquote(val),
                        "class" => p.class = Some(unquote(val)),
                        "title" => p.title = Some(unquote(val)),
                        _ => apply_setting(&mut p.settings, key, val),
                    }
                }
            }
            Section::ProfileButtons => {
                if let Some(p) = cfg.profile.last_mut() {
                    let s = unquote(val);
                    if !s.is_empty() {
                        p.settings.buttons.insert(key.to_string(), s);
                    }
                }
            }
        }
    }

    cfg.profile.retain(|p| !p.name.is_empty());
    cfg
}

fn write_settings(out: &mut String, s: &ProfileSettings) {
    if let Some(v) = s.dpi {
        out.push_str(&format!("dpi = {v}\n"));
    }
    if let Some(ref v) = s.smartshift {
        out.push_str(&format!("smartshift = {}\n", toml_quote(v)));
    }
    if let Some(v) = s.smartshift_threshold {
        out.push_str(&format!("smartshift_threshold = {v}\n"));
    }
    if let Some(v) = s.smartshift_torque {
        out.push_str(&format!("smartshift_torque = {v}\n"));
    }
    if let Some(v) = s.scroll_invert {
        out.push_str(&format!("scroll_invert = {v}\n"));
    }
    if let Some(v) = s.thumb_invert {
        out.push_str(&format!("thumb_invert = {v}\n"));
    }
    if let Some(v) = s.haptic {
        out.push_str(&format!("haptic = {v}\n"));
    }
}

pub fn save_config(cfg: &AppConfig) -> Result<(), String> {
    let path = config_path();
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }

    let mut out = String::from("# omarchy-logi configuration\n\n[default]\n");
    write_settings(&mut out, &cfg.default);
    if !cfg.default.buttons.is_empty() {
        out.push_str("\n[default.buttons]\n");
        let mut keys: Vec<&String> = cfg.default.buttons.keys().collect();
        keys.sort();
        for k in keys {
            out.push_str(&format!("{k} = {}\n", toml_quote(&cfg.default.buttons[k])));
        }
    }

    for p in &cfg.profile {
        out.push_str("\n[[profile]]\n");
        out.push_str(&format!("name = {}\n", toml_quote(&p.name)));
        if let Some(ref c) = p.class {
            out.push_str(&format!("class = {}\n", toml_quote(c)));
        }
        if let Some(ref t) = p.title {
            out.push_str(&format!("title = {}\n", toml_quote(t)));
        }
        write_settings(&mut out, &p.settings);
        if !p.settings.buttons.is_empty() {
            out.push_str("\n[profile.buttons]\n");
            let mut keys: Vec<&String> = p.settings.buttons.keys().collect();
            keys.sort();
            for k in keys {
                out.push_str(&format!("{k} = {}\n", toml_quote(&p.settings.buttons[k])));
            }
        }
    }

    fs::write(&path, out).map_err(|e| e.to_string())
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
        Ok(content) => parse_config(&content),
        Err(_) => AppConfig {
            default: ProfileSettings::default(),
            profile: Vec::new(),
        },
    }
}
