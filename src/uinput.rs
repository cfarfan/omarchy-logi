use std::fs::{File, OpenOptions};
use std::io::{self, Write};
use std::mem;
use std::os::fd::AsRawFd;
use std::thread;
use std::time::Duration;

const EV_SYN: u16 = 0x00;
const EV_KEY: u16 = 0x01;
const SYN_REPORT: u16 = 0x00;

const UI_SET_EVBIT: libc::c_ulong = 0x40045564;
const UI_SET_KEYBIT: libc::c_ulong = 0x40045565;
const UI_DEV_SETUP: libc::c_ulong = 0x405c5503;
const UI_DEV_CREATE: libc::c_ulong = 0x5501;
const UI_DEV_DESTROY: libc::c_ulong = 0x5502;

#[repr(C)]
struct InputId {
    bustype: u16,
    vendor: u16,
    product: u16,
    version: u16,
}

#[repr(C)]
struct UinputSetup {
    id: InputId,
    name: [libc::c_char; 80],
    ff_effects_max: u32,
}

#[repr(C)]
struct InputEvent {
    tv_sec: libc::time_t,
    tv_usec: libc::suseconds_t,
    type_: u16,
    code: u16,
    value: i32,
}

pub struct VirtualKeyboard {
    file: File,
}

impl VirtualKeyboard {
    pub fn new() -> io::Result<Self> {
        let file = OpenOptions::new().write(true).open("/dev/uinput")?;
        let fd = file.as_raw_fd();

        unsafe {
            if libc::ioctl(fd, UI_SET_EVBIT, EV_KEY as libc::c_int) < 0 {
                return Err(io::Error::last_os_error());
            }
            for code in 1..256 {
                libc::ioctl(fd, UI_SET_KEYBIT, code as libc::c_int);
            }

            let mut setup: UinputSetup = mem::zeroed();
            setup.id = InputId {
                bustype: 0x03, // BUS_USB
                vendor: 0x046D,
                product: 0xFFFF,
                version: 1,
            };
            let label = b"omarchy-logi virtual keyboard";
            for (i, &b) in label.iter().enumerate() {
                setup.name[i] = b as libc::c_char;
            }

            if libc::ioctl(fd, UI_DEV_SETUP, &setup) < 0 {
                return Err(io::Error::last_os_error());
            }
            if libc::ioctl(fd, UI_DEV_CREATE) < 0 {
                return Err(io::Error::last_os_error());
            }
        }

        // Brief settle time for Hyprland/libinput to attach the virtual device.
        thread::sleep(Duration::from_millis(120));
        Ok(Self { file })
    }

    fn emit(&mut self, type_: u16, code: u16, value: i32) -> io::Result<()> {
        let ev = InputEvent {
            tv_sec: 0,
            tv_usec: 0,
            type_,
            code,
            value,
        };
        let bytes = unsafe {
            std::slice::from_raw_parts(
                (&ev as *const InputEvent) as *const u8,
                mem::size_of::<InputEvent>(),
            )
        };
        self.file.write_all(bytes)
    }

    pub fn send_combo(&mut self, combo: &str) -> io::Result<()> {
        let keys: Vec<u16> = combo
            .split('+')
            .filter_map(|t| keycode_from_name(t.trim()))
            .collect();
        if keys.is_empty() {
            return Ok(());
        }
        for &k in &keys {
            self.emit(EV_KEY, k, 1)?;
        }
        self.emit(EV_SYN, SYN_REPORT, 0)?;
        thread::sleep(Duration::from_millis(12));
        for &k in keys.iter().rev() {
            self.emit(EV_KEY, k, 0)?;
        }
        self.emit(EV_SYN, SYN_REPORT, 0)?;
        Ok(())
    }
}

impl Drop for VirtualKeyboard {
    fn drop(&mut self) {
        unsafe {
            libc::ioctl(self.file.as_raw_fd(), UI_DEV_DESTROY);
        }
    }
}

pub fn keycode_from_name(name: &str) -> Option<u16> {
    match name.to_ascii_uppercase().as_str() {
        "ESC" | "ESCAPE" => Some(1),
        "1" => Some(2),
        "2" => Some(3),
        "3" => Some(4),
        "4" => Some(5),
        "5" => Some(6),
        "6" => Some(7),
        "7" => Some(8),
        "8" => Some(9),
        "9" => Some(10),
        "0" => Some(11),
        "MINUS" | "-" => Some(12),
        "EQUAL" | "=" => Some(13),
        "BACKSPACE" => Some(14),
        "TAB" => Some(15),
        "Q" => Some(16),
        "W" => Some(17),
        "E" => Some(18),
        "R" => Some(19),
        "T" => Some(20),
        "Y" => Some(21),
        "U" => Some(22),
        "I" => Some(23),
        "O" => Some(24),
        "P" => Some(25),
        "LEFTBRACE" | "[" => Some(26),
        "RIGHTBRACE" | "]" => Some(27),
        "ENTER" | "RETURN" => Some(28),
        "CTRL" | "LCTRL" | "CONTROL" => Some(29),
        "A" => Some(30),
        "S" => Some(31),
        "D" => Some(32),
        "F" => Some(33),
        "G" => Some(34),
        "H" => Some(35),
        "J" => Some(36),
        "K" => Some(37),
        "L" => Some(38),
        "SEMICOLON" | ";" => Some(39),
        "APOSTROPHE" | "'" => Some(40),
        "GRAVE" | "`" => Some(41),
        "SHIFT" | "LSHIFT" => Some(42),
        "BACKSLASH" | "\\" => Some(43),
        "Z" => Some(44),
        "X" => Some(45),
        "C" => Some(46),
        "V" => Some(47),
        "B" => Some(48),
        "N" => Some(49),
        "M" => Some(50),
        "COMMA" | "," => Some(51),
        "DOT" | "PERIOD" | "." => Some(52),
        "SLASH" | "/" => Some(53),
        "RSHIFT" => Some(54),
        "ALT" | "LALT" => Some(56),
        "SPACE" => Some(57),
        "F1" => Some(59),
        "F2" => Some(60),
        "F3" => Some(61),
        "F4" => Some(62),
        "F5" => Some(63),
        "F6" => Some(64),
        "F7" => Some(65),
        "F8" => Some(66),
        "F9" => Some(67),
        "F10" => Some(68),
        "F11" => Some(87),
        "F12" => Some(88),
        "HOME" => Some(102),
        "UP" => Some(103),
        "PAGEUP" | "PGUP" => Some(104),
        "LEFT" => Some(105),
        "RIGHT" => Some(106),
        "END" => Some(107),
        "DOWN" => Some(108),
        "PAGEDOWN" | "PGDN" => Some(109),
        "INSERT" => Some(110),
        "DELETE" | "DEL" => Some(111),
        "MUTE" => Some(113),
        "VOLUMEDOWN" => Some(114),
        "VOLUMEUP" => Some(115),
        "SUPER" | "META" | "LMETA" => Some(125),
        "PLAYPAUSE" => Some(164),
        "NEXTSONG" => Some(163),
        "PREVIOUSSONG" => Some(165),
        _ => None,
    }
}
