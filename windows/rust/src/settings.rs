use crate::ffi::{MOD_ALT, MOD_CONTROL, MOD_SHIFT, MOD_WIN};
use std::fs;
use std::path::PathBuf;

pub const DEFAULT_HOTKEY: &str = "Ctrl+Alt+P";

pub fn exe_dir() -> PathBuf {
    std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.to_path_buf()))
        .unwrap_or_else(|| PathBuf::from("."))
}

pub fn app_data_dir() -> PathBuf {
    let dir = std::env::var("APPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(|_| exe_dir())
        .join("PhoneMirrorAuto");
    let _ = fs::create_dir_all(&dir);

    // One-time migration from legacy settings.json next to the exe
    let new_settings = dir.join("settings.json");
    if !new_settings.exists() {
        let old_settings = exe_dir().join("settings.json");
        if old_settings.exists() {
            let _ = fs::copy(&old_settings, &new_settings);
        }
    }
    dir
}

pub fn settings_path() -> PathBuf {
    app_data_dir().join("settings.json")
}

pub fn audio_pid_path() -> PathBuf {
    app_data_dir().join("audio.pid")
}

pub fn ensure_settings_file_exists() -> bool {
    let p = settings_path();
    if p.exists() {
        return false; // already existed
    }
    Settings::default().save();
    true // first run
}

#[derive(Clone)]
pub struct Settings {
    pub remember_settings: bool,
    pub video_codec: String,
    pub bit_rate: String,
    pub max_size: String,
    pub max_fps: String,
    pub orientation: String,
    pub audio_source: String,
    pub audio_buffer_video: String,
    pub audio_buffer_only: String,
    pub audio_bit_rate: String,
    pub video_buffer: String,
    pub show_touches: bool,
    pub turn_screen_off: bool,
    pub stay_awake: bool,
    pub always_on_top: bool,
    pub fullscreen: bool,
    pub no_control: bool,
    pub show_control_bar: bool,
    pub record_mp4: bool,
    pub hotkey: String,
    pub allowed_devices: Vec<String>, // empty = auto-open for any connected device
    pub scrcpy_dir: String,           // "" = auto-detect
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            remember_settings: true,
            video_codec: "h264".into(),
            bit_rate: "20M".into(),
            max_size: "Default".into(),
            max_fps: "60".into(),
            orientation: "0".into(),
            audio_source: "output".into(),
            audio_buffer_video: "40".into(),
            audio_buffer_only: "40".into(),
            audio_bit_rate: "192K".into(),
            video_buffer: "33".into(),
            show_touches: false,
            turn_screen_off: true,
            stay_awake: true,
            always_on_top: false,
            fullscreen: false,
            no_control: false,
            show_control_bar: true,
            record_mp4: false,
            hotkey: DEFAULT_HOTKEY.into(),
            allowed_devices: Vec::new(),
            scrcpy_dir: String::new(),
        }
    }
}

fn json_get_str(json: &str, key: &str) -> Option<String> {
    let needle = format!("\"{}\"", key);
    let idx = json.find(&needle)?;
    let rest = &json[idx + needle.len()..];
    let colon = rest.find(':')?;
    let val = rest[colon + 1..].trim_start();
    if !val.starts_with('"') {
        return None;
    }
    let mut out = String::new();
    let mut chars = val[1..].chars();
    while let Some(ch) = chars.next() {
        if ch == '\\' {
            if let Some(esc) = chars.next() {
                match esc {
                    '\\' => out.push('\\'),
                    '"' => out.push('"'),
                    'n' => out.push('\n'),
                    'r' => out.push('\r'),
                    't' => out.push('\t'),
                    other => out.push(other),
                }
            }
        } else if ch == '"' {
            return Some(out);
        } else {
            out.push(ch);
        }
    }
    None
}

fn json_escape(s: &str) -> String {
    s.replace('\\', "\\\\").replace('"', "\\\"")
}

fn json_get_str_array(json: &str, key: &str) -> Option<Vec<String>> {
    let needle = format!("\"{}\"", key);
    let idx = json.find(&needle)?;
    let rest = &json[idx + needle.len()..];
    let colon = rest.find(':')?;
    let val = rest[colon + 1..].trim_start();
    if !val.starts_with('[') {
        return None;
    }
    let end = val.find(']')?;
    let inner = &val[1..end];
    let mut out = Vec::new();
    let mut chars = inner.chars();
    while let Some(ch) = chars.next() {
        if ch == '"' {
            let mut s = String::new();
            while let Some(c) = chars.next() {
                if c == '\\' {
                    if let Some(esc) = chars.next() {
                        s.push(esc);
                    }
                } else if c == '"' {
                    break;
                } else {
                    s.push(c);
                }
            }
            let trimmed = s.trim().to_string();
            if !trimmed.is_empty() && !out.contains(&trimmed) {
                out.push(trimmed);
            }
        }
    }
    Some(out)
}

fn json_format_str_array(items: &[String]) -> String {
    let inner: Vec<String> = items.iter().map(|s| format!("\"{}\"", json_escape(s))).collect();
    format!("[{}]", inner.join(", "))
}

fn json_get_bool(json: &str, key: &str) -> Option<bool> {
    let needle = format!("\"{}\"", key);
    let idx = json.find(&needle)?;
    let rest = &json[idx + needle.len()..];
    let colon = rest.find(':')?;
    let val = rest[colon + 1..].trim_start();
    if val.starts_with("true") {
        Some(true)
    } else if val.starts_with("false") {
        Some(false)
    } else {
        None
    }
}

impl Settings {
    pub fn load() -> Self {
        let mut s = Self::default();
        let Ok(raw) = fs::read_to_string(settings_path()) else {
            return s;
        };
        if let Some(v) = json_get_str(&raw, "Hotkey") {
            if !v.trim().is_empty() { s.hotkey = v; }
        }
        if let Some(v) = json_get_str_array(&raw, "AllowedDevices") {
            s.allowed_devices = v;
        } else if let Some(v) = json_get_str(&raw, "AllowedSerial") {
            let t = v.trim().to_string();
            if !t.is_empty() {
                s.allowed_devices = vec![t];
            }
        }
        if let Some(v) = json_get_str(&raw, "ScrcpyDir") { s.scrcpy_dir = v.trim().to_string(); }

        if let Some(v) = json_get_bool(&raw, "RememberSettings") { s.remember_settings = v; }
        if !s.remember_settings {
            return s;
        }
        if let Some(v) = json_get_str(&raw, "VideoCodec") { s.video_codec = v; }
        if let Some(v) = json_get_str(&raw, "BitRate") { s.bit_rate = v; }
        if let Some(v) = json_get_str(&raw, "MaxSize") { s.max_size = v; }
        if let Some(v) = json_get_str(&raw, "MaxFps") { s.max_fps = v; }
        if let Some(v) = json_get_str(&raw, "Orientation") { s.orientation = v; }
        if let Some(v) = json_get_str(&raw, "AudioSource") { s.audio_source = v; }
        if let Some(v) = json_get_str(&raw, "AudioBufferVideo") { s.audio_buffer_video = v; }
        if let Some(v) = json_get_str(&raw, "AudioBufferOnly") { s.audio_buffer_only = v; }
        if let Some(v) = json_get_str(&raw, "AudioBitRate") { s.audio_bit_rate = v; }
        if let Some(v) = json_get_str(&raw, "VideoBuffer") { s.video_buffer = v; }
        if let Some(v) = json_get_bool(&raw, "ShowTouches") { s.show_touches = v; }
        if let Some(v) = json_get_bool(&raw, "TurnScreenOff") { s.turn_screen_off = v; }
        if let Some(v) = json_get_bool(&raw, "StayAwake") { s.stay_awake = v; }
        if let Some(v) = json_get_bool(&raw, "AlwaysOnTop") { s.always_on_top = v; }
        if let Some(v) = json_get_bool(&raw, "Fullscreen") { s.fullscreen = v; }
        if let Some(v) = json_get_bool(&raw, "NoControl") { s.no_control = v; }
        if let Some(v) = json_get_bool(&raw, "ShowControlBar") { s.show_control_bar = v; }
        if let Some(v) = json_get_bool(&raw, "RecordMp4") { s.record_mp4 = v; }
        s
    }

    pub fn save(&self) {
        let json = format!(
            "{{\n  \"RememberSettings\": {},\n  \"VideoCodec\": \"{}\",\n  \"BitRate\": \"{}\",\n  \"MaxSize\": \"{}\",\n  \"MaxFps\": \"{}\",\n  \"Orientation\": \"{}\",\n  \"AudioSource\": \"{}\",\n  \"AudioBufferVideo\": \"{}\",\n  \"AudioBufferOnly\": \"{}\",\n  \"AudioBitRate\": \"{}\",\n  \"VideoBuffer\": \"{}\",\n  \"ShowTouches\": {},\n  \"TurnScreenOff\": {},\n  \"StayAwake\": {},\n  \"AlwaysOnTop\": {},\n  \"Fullscreen\": {},\n  \"NoControl\": {},\n  \"ShowControlBar\": {},\n  \"RecordMp4\": {},\n  \"Hotkey\": \"{}\",\n  \"AllowedDevices\": {},\n  \"ScrcpyDir\": \"{}\"\n}}\n",
            self.remember_settings,
            json_escape(&self.video_codec),
            json_escape(&self.bit_rate),
            json_escape(&self.max_size),
            json_escape(&self.max_fps),
            json_escape(&self.orientation),
            json_escape(&self.audio_source),
            json_escape(&self.audio_buffer_video),
            json_escape(&self.audio_buffer_only),
            json_escape(&self.audio_bit_rate),
            json_escape(&self.video_buffer),
            self.show_touches,
            self.turn_screen_off,
            self.stay_awake,
            self.always_on_top,
            self.fullscreen,
            self.no_control,
            self.show_control_bar,
            self.record_mp4,
            json_escape(&self.hotkey),
            json_format_str_array(&self.allowed_devices),
            json_escape(&self.scrcpy_dir),
        );
        let _ = fs::write(settings_path(), json);
    }

    pub fn save_live_fields(&self) {
        let mut loaded = Self::load();
        loaded.hotkey = self.hotkey.clone();
        loaded.allowed_devices = self.allowed_devices.clone();
        loaded.scrcpy_dir = self.scrcpy_dir.clone();
        loaded.save();
    }
}

pub fn resolve_scrcpy_dir() -> PathBuf {
    let s = Settings::load();
    if !s.scrcpy_dir.is_empty() {
        let p = PathBuf::from(&s.scrcpy_dir);
        if p.join("scrcpy.exe").exists() {
            return p;
        }
    }
    let here = exe_dir();
    if here.join("scrcpy.exe").exists() {
        return here;
    }
    let sub = here.join("scrcpy");
    if sub.join("scrcpy.exe").exists() {
        return sub;
    }
    if let Ok(home) = std::env::var("USERPROFILE") {
        let desktop = PathBuf::from(home).join("Desktop").join("scrcpy");
        if desktop.join("scrcpy.exe").exists() {
            return desktop;
        }
    }
    here
}

pub fn read_hotkey_raw() -> String {
    let Ok(raw) = fs::read_to_string(settings_path()) else {
        return DEFAULT_HOTKEY.to_string();
    };
    json_get_str(&raw, "Hotkey")
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| DEFAULT_HOTKEY.to_string())
}

pub fn read_allowed_devices_raw() -> Vec<String> {
    let Ok(raw) = fs::read_to_string(settings_path()) else {
        return Vec::new();
    };
    if let Some(arr) = json_get_str_array(&raw, "AllowedDevices") {
        return arr;
    }
    if let Some(single) = json_get_str(&raw, "AllowedSerial") {
        let t = single.trim().to_string();
        if !t.is_empty() {
            return vec![t];
        }
    }
    Vec::new()
}

pub fn parse_hotkey(text: &str) -> Option<(u32, u32)> {
    let mut mods = 0u32;
    let mut vk = 0u32;
    for raw in text.split('+') {
        let tok = raw.trim().to_ascii_uppercase();
        match tok.as_str() {
            "CTRL" | "CONTROL" => mods |= MOD_CONTROL,
            "ALT" => mods |= MOD_ALT,
            "SHIFT" => mods |= MOD_SHIFT,
            "WIN" | "WINDOWS" => mods |= MOD_WIN,
            s if s.len() == 1 => {
                let b = s.as_bytes()[0];
                if b.is_ascii_uppercase() || b.is_ascii_digit() {
                    vk = b as u32;
                } else {
                    return None;
                }
            }
            s if s.starts_with('F') && s.len() <= 3 => {
                let n: u32 = s[1..].parse().ok()?;
                if (1..=12).contains(&n) {
                    vk = 0x70 + (n - 1);
                } else {
                    return None;
                }
            }
            _ => return None,
        }
    }
    if vk == 0 { None } else { Some((mods, vk)) }
}
