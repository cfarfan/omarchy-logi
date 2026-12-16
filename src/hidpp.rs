use std::collections::HashMap;
use std::ffi::{c_int, c_short, c_ulong};
use std::fs::{self, File, OpenOptions};
use std::io::{self, Read, Write};
use std::os::fd::AsRawFd;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use crate::cids::{cid_name, cid_slug};

const POLLIN: c_short = 0x0001;

#[repr(C)]
struct PollFd {
    fd: c_int,
    events: c_short,
    revents: c_short,
}

unsafe extern "C" {
    fn poll(fds: *mut PollFd, nfds: c_ulong, timeout: c_int) -> c_int;
}

pub const REPORT_LONG: u8 = 0x11;
pub const REPORT_SHORT: u8 = 0x10;
pub const LONG_LEN: usize = 20;
pub const SW_ID: u8 = 0x0A;

pub const FEAT_DEVICE_NAME: u16 = 0x0005;
pub const FEAT_BATTERY_STATUS: u16 = 0x1000;
pub const FEAT_UNIFIED_BATTERY: u16 = 0x1004;
pub const FEAT_CHANGE_HOST: u16 = 0x1814;
pub const FEAT_HOSTS_INFO: u16 = 0x1815;
pub const FEAT_HAPTIC: u16 = 0x19B0;
pub const FEAT_REPROG_V4: u16 = 0x1B04;
pub const FEAT_SMARTSHIFT: u16 = 0x2110;
pub const FEAT_SMARTSHIFT_ENHANCED: u16 = 0x2111;
pub const FEAT_HIRES_WHEEL: u16 = 0x2121;
pub const FEAT_THUMB_WHEEL: u16 = 0x2150;
pub const FEAT_ADJUSTABLE_DPI: u16 = 0x2201;

// 0x1B04 control flags (from Solaar hidpp20.py KeyFlag)
const KEY_FLAG_DIVERTABLE: u8 = 0x20;

#[derive(Debug, Clone)]
pub struct ControlInfo {
    pub cid: u16,
    pub slug: String,
    pub name: String,
}

#[derive(Debug, Clone)]
pub struct HostEntry {
    pub index: u8,
    pub name: String,
    pub active: bool,
}

#[derive(Debug, Clone)]
pub struct DeviceState {
    pub path: String,
    pub name: String,
    pub vid: u16,
    pub pid: u16,
    pub battery_pct: Option<u8>,
    pub battery_charging: bool,
    pub dpi: Option<u16>,
    pub smartshift_ratchet: Option<bool>,
    pub smartshift_threshold: Option<u8>,
    pub smartshift_torque: Option<u8>,
    pub scroll_invert: Option<bool>,
    pub thumb_invert: Option<bool>,
    pub haptic_level: Option<u8>,
    pub hosts: Vec<HostEntry>,
    pub controls: Vec<ControlInfo>,
    pub has_haptic: bool,
    pub has_smartshift: bool,
    pub has_dpi: bool,
    pub has_scroll_invert: bool,
    pub has_thumb_invert: bool,
    pub has_reprog: bool,
}

#[derive(Debug, Clone)]
pub struct DiscoveredHidraw {
    pub path: PathBuf,
    pub vid: u16,
    pub pid: u16,
    pub bustype: u16,
    pub hid_name: String,
}

pub fn discover_logitech_hidraw() -> Vec<DiscoveredHidraw> {
    let mut out = Vec::new();
    let Ok(entries) = fs::read_dir("/sys/class/hidraw") else {
        return out;
    };

    for entry in entries.flatten() {
        let name = entry.file_name();
        let uevent_path = entry.path().join("device/uevent");
        let Ok(uevent) = fs::read_to_string(&uevent_path) else {
            continue;
        };

        let mut vid = 0u16;
        let mut pid = 0u16;
        let mut bustype = 0u16;
        let mut hid_name = String::new();

        for line in uevent.lines() {
            if let Some(val) = line.strip_prefix("HID_ID=") {
                let parts: Vec<&str> = val.split(':').collect();
                if parts.len() == 3 {
                    bustype = u16::from_str_radix(parts[0], 16).unwrap_or(0);
                    vid = u16::from_str_radix(parts[1], 16).unwrap_or(0);
                    pid = u16::from_str_radix(parts[2], 16).unwrap_or(0);
                }
            } else if let Some(val) = line.strip_prefix("HID_NAME=") {
                hid_name = val.to_string();
            }
        }

        if vid == 0x046D {
            out.push(DiscoveredHidraw {
                path: Path::new("/dev").join(name),
                vid,
                pid,
                bustype,
                hid_name,
            });
        }
    }

    out.sort_by(|a, b| a.path.cmp(&b.path));
    out
}

pub struct HidppDevice {
    file: File,
    pub info: DiscoveredHidraw,
    pub dev_idx: u8,
    pub name: String,
    pub features: HashMap<u16, u8>,
    pub controls: Vec<ControlInfo>,
    pub hosts: Vec<HostEntry>,
}

#[derive(Debug)]
pub enum HidppEvent {
    DivertedCids(Vec<u16>),
    HardwareStateChanged,
}

impl HidppDevice {
    pub fn open(info: DiscoveredHidraw) -> io::Result<Self> {
        let file = OpenOptions::new().read(true).write(true).open(&info.path)?;

        let candidate_indices: &[u8] = if info.bustype == 0x0005 {
            &[0xFF]
        } else {
            &[0xFF, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06]
        };

        let mut dev = Self {
            file,
            info,
            dev_idx: 0xFF,
            name: String::new(),
            features: HashMap::new(),
            controls: Vec::new(),
            hosts: Vec::new(),
        };

        let mut found = false;
        for &idx in candidate_indices {
            dev.dev_idx = idx;
            dev.features.clear();
            if dev.probe_features().is_ok() {
                found = true;
                break;
            }
        }
        if !found {
            return Err(io::Error::new(
                io::ErrorKind::TimedOut,
                "Device did not respond to HID++ 2.0 IRoot",
            ));
        }

        dev.name = dev
            .read_device_name()
            .unwrap_or_else(|| dev.info.hid_name.clone());
        dev.controls = dev.discover_controls();
        dev.hosts = dev.read_hosts();

        Ok(dev)
    }

    fn probe_features(&mut self) -> io::Result<()> {
        let wanted = [
            FEAT_DEVICE_NAME,
            FEAT_BATTERY_STATUS,
            FEAT_UNIFIED_BATTERY,
            FEAT_CHANGE_HOST,
            FEAT_HOSTS_INFO,
            FEAT_HAPTIC,
            FEAT_REPROG_V4,
            FEAT_SMARTSHIFT,
            FEAT_SMARTSHIFT_ENHANCED,
            FEAT_HIRES_WHEEL,
            FEAT_THUMB_WHEEL,
            FEAT_ADJUSTABLE_DPI,
        ];

        // Quick ping on first feature to avoid waiting 800ms x 12 on dead receiver slots
        let first = wanted[0];
        let first_resp = self.request(0x00, 0x00, &[(first >> 8) as u8, (first & 0xFF) as u8])?;
        if first_resp[0] != 0 {
            self.features.insert(first, first_resp[0]);
        }

        for &feat in &wanted[1..] {
            if let Ok(resp) = self.request(0x00, 0x00, &[(feat >> 8) as u8, (feat & 0xFF) as u8]) {
                if resp[0] != 0 {
                    self.features.insert(feat, resp[0]);
                }
            }
        }

        Ok(())
    }

    pub fn request(&mut self, feat_idx: u8, fn_id: u8, params: &[u8]) -> io::Result<[u8; 16]> {
        let mut pkt = [0u8; LONG_LEN];
        pkt[0] = REPORT_LONG;
        pkt[1] = self.dev_idx;
        pkt[2] = feat_idx;
        pkt[3] = ((fn_id & 0x0F) << 4) | (SW_ID & 0x0F);
        let copy_len = params.len().min(16);
        pkt[4..4 + copy_len].copy_from_slice(&params[..copy_len]);

        self.file.write_all(&pkt)?;

        let deadline = Instant::now() + Duration::from_millis(600);
        let mut buf = [0u8; 64];

        while Instant::now() < deadline {
            let remaining = deadline
                .saturating_duration_since(Instant::now())
                .as_millis()
                .max(1) as i32;

            let mut pfd = PollFd {
                fd: self.file.as_raw_fd(),
                events: POLLIN,
                revents: 0,
            };
            let rc = unsafe { poll(&mut pfd, 1, remaining) };
            if rc <= 0 {
                break;
            }

            let n = self.file.read(&mut buf)?;
            if n < 7 {
                continue;
            }
            if buf[0] != REPORT_LONG && buf[0] != REPORT_SHORT {
                continue;
            }
            if buf[1] != self.dev_idx {
                continue;
            }
            if buf[2] == 0xFF && buf[3] == feat_idx && (buf[4] & 0x0F) == SW_ID {
                return Err(io::Error::new(
                    io::ErrorKind::Other,
                    format!("HID++ error 0x{:02X} on feature 0x{:02X}", buf[5], feat_idx),
                ));
            }
            if buf[2] == feat_idx && buf[3] == pkt[3] {
                let mut payload = [0u8; 16];
                let plen = (n - 4).min(16);
                payload[..plen].copy_from_slice(&buf[4..4 + plen]);
                return Ok(payload);
            }
        }

        Err(io::Error::new(
            io::ErrorKind::TimedOut,
            format!("HID++ timeout on feat 0x{:02X} fn 0x{:02X}", feat_idx, fn_id),
        ))
    }

    pub fn feature_request(&mut self, feat: u16, fn_id: u8, params: &[u8]) -> io::Result<[u8; 16]> {
        let Some(&idx) = self.features.get(&feat) else {
            return Err(io::Error::new(
                io::ErrorKind::Unsupported,
                format!("Feature 0x{:04X} not supported", feat),
            ));
        };
        self.request(idx, fn_id, params)
    }

    pub fn poll_event(&mut self, timeout_ms: i32) -> Option<HidppEvent> {
        let mut pfd = PollFd {
            fd: self.file.as_raw_fd(),
            events: POLLIN,
            revents: 0,
        };
        let rc = unsafe { poll(&mut pfd, 1, timeout_ms) };
        if rc <= 0 || (pfd.revents & POLLIN) == 0 {
            return None;
        }
        let mut buf = [0u8; 64];
        let Ok(n) = self.file.read(&mut buf) else {
            return None;
        };
        if n >= 7 && (buf[0] == REPORT_LONG || buf[0] == REPORT_SHORT) && buf[1] == self.dev_idx {
            let feat_idx = buf[2];
            let fn_id = buf[3] >> 4;
            if let Some(&reprog_idx) = self.features.get(&FEAT_REPROG_V4) {
                if feat_idx == reprog_idx && fn_id == 0 {
                    let mut cids = Vec::new();
                    for chunk in buf[4..n.min(12)].chunks_exact(2) {
                        let cid = u16::from_be_bytes([chunk[0], chunk[1]]);
                        if cid != 0 {
                            cids.push(cid);
                        }
                    }
                    return Some(HidppEvent::DivertedCids(cids));
                }
            }
            if (buf[3] & 0x0F) == 0 {
                return Some(HidppEvent::HardwareStateChanged);
            }
        }
        None
    }

    /// Dynamically enumerate every divertable control via 0x1B04 (skipping Left/Right click for safety).
    fn discover_controls(&mut self) -> Vec<ControlInfo> {
        let mut list = Vec::new();
        let Ok(cnt_resp) = self.feature_request(FEAT_REPROG_V4, 0x00, &[]) else {
            return list;
        };
        let count = cnt_resp[0].min(32);
        for i in 0..count {
            let Ok(info) = self.feature_request(FEAT_REPROG_V4, 0x01, &[i]) else {
                continue;
            };
            let cid = u16::from_be_bytes([info[0], info[1]]);
            let flags = info[4];
            if cid == 0x0050 || cid == 0x0051 {
                continue; // never expose primary Left / Right click for diversion
            }
            if (flags & KEY_FLAG_DIVERTABLE) == 0 {
                continue;
            }
            let slug = cid_slug(cid);
            let name = cid_name(cid)
                .map(|s| s.to_string())
                .unwrap_or_else(|| format!("Button 0x{cid:04X}"));
            list.push(ControlInfo { cid, slug, name });
        }
        list
    }

    pub fn read_device_name(&mut self) -> Option<String> {
        let len_resp = self.feature_request(FEAT_DEVICE_NAME, 0x00, &[]).ok()?;
        let total = len_resp[0] as usize;
        if total == 0 || total > 64 {
            return None;
        }
        let mut bytes = Vec::with_capacity(total);
        while bytes.len() < total {
            let chunk = self
                .feature_request(FEAT_DEVICE_NAME, 0x01, &[bytes.len() as u8])
                .ok()?;
            let take = (total - bytes.len()).min(16);
            bytes.extend_from_slice(&chunk[..take]);
        }
        String::from_utf8(bytes)
            .ok()
            .map(|s| s.trim_end_matches('\0').to_string())
    }

    pub fn read_battery(&mut self) -> Option<(u8, bool)> {
        if self.features.contains_key(&FEAT_UNIFIED_BATTERY) {
            let resp = self.feature_request(FEAT_UNIFIED_BATTERY, 0x01, &[]).ok()?;
            return Some((resp[0], matches!(resp[2], 1 | 2 | 3)));
        }
        if self.features.contains_key(&FEAT_BATTERY_STATUS) {
            let resp = self.feature_request(FEAT_BATTERY_STATUS, 0x00, &[]).ok()?;
            return Some((resp[0], matches!(resp[2], 1 | 2 | 3)));
        }
        None
    }

    pub fn read_dpi(&mut self) -> Option<u16> {
        let resp = self.feature_request(FEAT_ADJUSTABLE_DPI, 0x02, &[0x00]).ok()?;
        let mut dpi = u16::from_be_bytes([resp[1], resp[2]]);
        if dpi == 0 {
            dpi = u16::from_be_bytes([resp[3], resp[4]]);
        }
        Some(dpi)
    }

    pub fn set_dpi(&mut self, dpi: u16) -> io::Result<()> {
        let dpi = dpi.clamp(200, 8000);
        self.feature_request(
            FEAT_ADJUSTABLE_DPI,
            0x03,
            &[0x00, (dpi >> 8) as u8, (dpi & 0xFF) as u8],
        )?;
        Ok(())
    }

    pub fn read_smartshift(&mut self) -> Option<(bool, u8, Option<u8>)> {
        if self.features.contains_key(&FEAT_SMARTSHIFT_ENHANCED) {
            let resp = self
                .feature_request(FEAT_SMARTSHIFT_ENHANCED, 0x01, &[])
                .ok()?;
            Some((resp[0] == 2, resp[1], Some(resp[2])))
        } else if self.features.contains_key(&FEAT_SMARTSHIFT) {
            let resp = self.feature_request(FEAT_SMARTSHIFT, 0x00, &[]).ok()?;
            Some((resp[0] == 2, resp[1], None))
        } else {
            None
        }
    }

    pub fn set_smartshift(
        &mut self,
        ratchet: bool,
        threshold: Option<u8>,
        torque: Option<u8>,
    ) -> io::Result<()> {
        let current = self.read_smartshift().unwrap_or((true, 12, Some(75)));
        let mode_byte = if ratchet { 2u8 } else { 1u8 };
        let thresh_byte = threshold.unwrap_or(current.1);
        let torque_byte = torque.or(current.2).unwrap_or(75).clamp(1, 100);

        if self.features.contains_key(&FEAT_SMARTSHIFT_ENHANCED) {
            self.feature_request(
                FEAT_SMARTSHIFT_ENHANCED,
                0x02,
                &[mode_byte, thresh_byte, torque_byte],
            )?;
            Ok(())
        } else {
            self.feature_request(FEAT_SMARTSHIFT, 0x01, &[mode_byte, thresh_byte, thresh_byte])?;
            Ok(())
        }
    }

    pub fn read_scroll_invert(&mut self) -> Option<bool> {
        let resp = self.feature_request(FEAT_HIRES_WHEEL, 0x01, &[]).ok()?;
        Some((resp[0] & 0x04) != 0)
    }

    pub fn set_scroll_invert(&mut self, invert: bool) -> io::Result<()> {
        let cur = self
            .feature_request(FEAT_HIRES_WHEEL, 0x01, &[])
            .map(|r| r[0])
            .unwrap_or(0x02);
        let next = if invert { cur | 0x04 } else { cur & !0x04 };
        self.feature_request(FEAT_HIRES_WHEEL, 0x02, &[next])?;
        Ok(())
    }

    pub fn read_thumb_invert(&mut self) -> Option<bool> {
        let resp = self.feature_request(FEAT_THUMB_WHEEL, 0x01, &[]).ok()?;
        Some((resp[1] & 0x01) != 0)
    }

    pub fn set_thumb_invert(&mut self, invert: bool) -> io::Result<()> {
        let cur = self
            .feature_request(FEAT_THUMB_WHEEL, 0x01, &[])
            .unwrap_or([0u8; 16]);
        let next_b1 = if invert { cur[1] | 0x01 } else { cur[1] & !0x01 };
        self.feature_request(FEAT_THUMB_WHEEL, 0x02, &[cur[0], next_b1])?;
        Ok(())
    }

    pub fn read_haptic(&mut self) -> Option<u8> {
        let resp = self.feature_request(FEAT_HAPTIC, 0x01, &[]).ok()?;
        if (resp[0] & 0x01) == 0 {
            Some(0)
        } else {
            Some(resp[1])
        }
    }

    pub fn set_haptic(&mut self, level: u8) -> io::Result<()> {
        let level = level.min(100);
        let payload = if level == 0 {
            [0x00, 0x32]
        } else {
            [0x01, level]
        };
        self.feature_request(FEAT_HAPTIC, 0x02, &payload)?;
        Ok(())
    }

    pub fn read_hosts(&mut self) -> Vec<HostEntry> {
        let mut out = Vec::new();
        let Ok(info) = self.feature_request(FEAT_CHANGE_HOST, 0x00, &[]) else {
            return out;
        };
        let num_hosts = info[0].min(6);
        let cur_host = info[1];

        for h in 0..num_hosts {
            let mut name = format!("Host {}", h + 1);
            if self.features.contains_key(&FEAT_HOSTS_INFO) {
                if let Ok(desc) = self.feature_request(FEAT_HOSTS_INFO, 0x01, &[h]) {
                    let name_len = desc[3] as usize;
                    if name_len > 0 && name_len <= 48 {
                        let mut bytes = Vec::with_capacity(name_len);
                        while bytes.len() < name_len {
                            let Ok(chunk) = self.feature_request(
                                FEAT_HOSTS_INFO,
                                0x03,
                                &[h, bytes.len() as u8],
                            ) else {
                                break;
                            };
                            let take = (name_len - bytes.len()).min(14);
                            bytes.extend_from_slice(&chunk[2..2 + take]);
                        }
                        if let Ok(s) = String::from_utf8(bytes) {
                            let trimmed = s.trim_end_matches('\0').trim();
                            if !trimmed.is_empty() {
                                name = trimmed.to_string();
                            }
                        }
                    }
                }
            }
            out.push(HostEntry {
                index: h,
                name,
                active: h == cur_host,
            });
        }
        out
    }

    pub fn switch_host(&mut self, host_idx: u8) -> io::Result<()> {
        // 0x1814 fn 0x01 switches immediately and disconnects from this host (no reply expected)
        let Some(&idx) = self.features.get(&FEAT_CHANGE_HOST) else {
            return Err(io::Error::new(
                io::ErrorKind::Unsupported,
                "ChangeHost not supported",
            ));
        };
        let mut pkt = [0u8; LONG_LEN];
        pkt[0] = REPORT_LONG;
        pkt[1] = self.dev_idx;
        pkt[2] = idx;
        pkt[3] = (0x01 << 4) | (SW_ID & 0x0F);
        pkt[4] = host_idx;
        self.file.write_all(&pkt)
    }

    pub fn set_cid_divert(&mut self, cid: u16, divert: bool) -> io::Result<()> {
        let flags = if divert { 0x03 } else { 0x02 };
        self.feature_request(
            FEAT_REPROG_V4,
            0x03,
            &[(cid >> 8) as u8, (cid & 0xFF) as u8, flags],
        )?;
        Ok(())
    }

    pub fn snapshot(&mut self) -> DeviceState {
        let (battery_pct, battery_charging) = match self.read_battery() {
            Some((p, c)) => (Some(p), c),
            None => (None, false),
        };
        let dpi = self.read_dpi();
        let (smartshift_ratchet, smartshift_threshold, smartshift_torque) =
            match self.read_smartshift() {
                Some((r, th, tq)) => (Some(r), Some(th), tq),
                None => (None, None, None),
            };
        let scroll_invert = self.read_scroll_invert();
        let thumb_invert = self.read_thumb_invert();
        let haptic_level = self.read_haptic();

        DeviceState {
            path: self.info.path.display().to_string(),
            name: self.name.clone(),
            vid: self.info.vid,
            pid: self.info.pid,
            battery_pct,
            battery_charging,
            dpi,
            smartshift_ratchet,
            smartshift_threshold,
            smartshift_torque,
            scroll_invert,
            thumb_invert,
            haptic_level,
            hosts: self.hosts.clone(),
            controls: self.controls.clone(),
            has_haptic: self.features.contains_key(&FEAT_HAPTIC),
            has_smartshift: self.features.contains_key(&FEAT_SMARTSHIFT_ENHANCED)
                || self.features.contains_key(&FEAT_SMARTSHIFT),
            has_dpi: self.features.contains_key(&FEAT_ADJUSTABLE_DPI),
            has_scroll_invert: self.features.contains_key(&FEAT_HIRES_WHEEL),
            has_thumb_invert: self.features.contains_key(&FEAT_THUMB_WHEEL),
            has_reprog: self.features.contains_key(&FEAT_REPROG_V4),
        }
    }
}
