//! Standard Logitech HID++ 2.0 Control IDs (CIDs) for mice and keyboards.

pub fn cid_name(cid: u16) -> Option<&'static str> {
    match cid {
        0x0050 => Some("Left Button"),
        0x0051 => Some("Right Button"),
        0x0052 => Some("Middle Button"),
        0x0053 => Some("Back Button"),
        0x0056 => Some("Forward Button"),
        0x005B => Some("Left Tilt"),
        0x005D => Some("Right Tilt"),
        0x00C3 => Some("Mouse Gesture Button"),
        0x00C4 => Some("Smart Shift"),
        0x00D7 => Some("Virtual Gesture Button"),
        0x00FD => Some("DPI Switch"),
        0x01A0 => Some("Haptic"),
        0x00E0 => Some("Brightness Down"),
        0x00E1 => Some("Brightness Up"),
        0x00E2 => Some("Mission Control"),
        0x00E3 => Some("App Launcher"),
        0x00E4 => Some("Backlight Down"),
        0x00E5 => Some("Backlight Up"),
        0x00E6 => Some("Previous Track"),
        0x00E7 => Some("Play / Pause"),
        0x00E8 => Some("Next Track"),
        0x00E9 => Some("Mute"),
        0x00EA => Some("Volume Down"),
        0x00EB => Some("Volume Up"),
        0x00F0 => Some("Dictation"),
        0x00F1 => Some("Emoji Picker"),
        0x00F2 => Some("Screen Snip"),
        0x00F3 => Some("Mute Microphone"),
        _ => None,
    }
}

pub fn cid_slug(cid: u16) -> String {
    match cid {
        0x0052 => "middle".to_string(),
        0x0053 => "back".to_string(),
        0x0056 => "forward".to_string(),
        0x005B => "left_tilt".to_string(),
        0x005D => "right_tilt".to_string(),
        0x00C3 => "gesture".to_string(),
        0x00C4 => "smartshift".to_string(),
        0x00D7 => "virtual_gesture_button".to_string(),
        0x00FD => "dpi_switch".to_string(),
        0x01A0 => "haptic".to_string(),
        other => format!("0x{other:04x}"),
    }
}

pub fn cid_from_slug(slug: &str) -> Option<u16> {
    let norm = slug.trim().to_ascii_lowercase();
    match norm.as_str() {
        "middle" => Some(0x0052),
        "back" => Some(0x0053),
        "forward" => Some(0x0056),
        "left_tilt" => Some(0x005B),
        "right_tilt" => Some(0x005D),
        "gesture" | "thumb" => Some(0x00C3),
        "smartshift" | "mode" => Some(0x00C4),
        "virtual_gesture_button" => Some(0x00D7),
        "dpi_switch" => Some(0x00FD),
        "haptic" | "actions" => Some(0x01A0),
        other => {
            if let Some(hex) = other.strip_prefix("0x") {
                u16::from_str_radix(hex, 16).ok()
            } else {
                other.parse::<u16>().ok()
            }
        }
    }
}
