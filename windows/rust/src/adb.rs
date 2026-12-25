use crate::ffi::{
    CloseHandle, CreateToolhelp32Snapshot, EnumWindows, GetExitCodeProcess, GetSystemMetrics,
    GetWindowThreadProcessId, IsWindowVisible, OpenProcess, Process32FirstW, Process32NextW,
    TerminateProcess, BOOL, DWORD, HWND, LPARAM, PROCESSENTRY32W,
    PROCESS_QUERY_LIMITED_INFORMATION, PROCESS_TERMINATE, SM_SHUTTINGDOWN, TH32CS_SNAPPROCESS,
};
use crate::settings::{audio_pid_path, resolve_scrcpy_dir};
use std::fs;
use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::os::windows::process::CommandExt;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::time::Duration;

pub const CREATE_NO_WINDOW: u32 = 0x0800_0000;
const STILL_ACTIVE: u32 = 259;

pub fn adb_exe() -> PathBuf {
    let p = resolve_scrcpy_dir().join("adb.exe");
    if p.exists() { p } else { PathBuf::from("adb.exe") }
}

pub fn scrcpy_exe() -> PathBuf {
    let p = resolve_scrcpy_dir().join("scrcpy.exe");
    if p.exists() { p } else { PathBuf::from("scrcpy.exe") }
}

pub fn is_system_shutting_down() -> bool {
    unsafe { GetSystemMetrics(SM_SHUTTINGDOWN) != 0 }
}

pub fn get_authorized_devices() -> Vec<String> {
    get_authorized_devices_with_state(true).0
}

/// Returns (devices, adb_daemon_alive). When allow_start_daemon is false, avoids spawning adb.exe during idle polling.
pub fn get_authorized_devices_with_state(allow_start_daemon: bool) -> (Vec<String>, bool) {
    if is_system_shutting_down() {
        return (Vec::new(), false);
    }

    // Fast path: direct TCP smartsocket query to ADB daemon (zero process spawns)
    let addr: SocketAddr = "127.0.0.1:5037".parse().unwrap();
    if let Ok(mut stream) = TcpStream::connect_timeout(&addr, Duration::from_millis(200)) {
        let _ = stream.set_read_timeout(Some(Duration::from_millis(400)));
        let _ = stream.set_write_timeout(Some(Duration::from_millis(400)));
        if stream.write_all(b"000Chost:devices").is_ok() {
            let mut status = [0u8; 4];
            if stream.read_exact(&mut status).is_ok() && &status == b"OKAY" {
                let mut len_buf = [0u8; 4];
                if stream.read_exact(&mut len_buf).is_ok() {
                    if let Ok(hex) = std::str::from_utf8(&len_buf) {
                        if let Ok(len) = usize::from_str_radix(hex, 16) {
                            let mut payload = vec![0u8; len];
                            if stream.read_exact(&mut payload).is_ok() {
                                if let Ok(text) = String::from_utf8(payload) {
                                    return (parse_devices(&text), true);
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Never spawn adb.exe while Windows is shutting down or logging off, or during idle backoff
    if is_system_shutting_down() || !allow_start_daemon {
        return (Vec::new(), false);
    }

    // Fallback: adb.exe if daemon isn't started yet
    let Ok(out) = Command::new(adb_exe())
        .arg("devices")
        .creation_flags(CREATE_NO_WINDOW)
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .output()
    else {
        return (Vec::new(), false);
    };
    (parse_devices(&String::from_utf8_lossy(&out.stdout)), true)
}

fn parse_devices(output: &str) -> Vec<String> {
    let mut list = Vec::new();
    for line in output.lines() {
        let mut parts = line.split_whitespace();
        let Some(serial) = parts.next() else { continue };
        let Some(state) = parts.next() else { continue };
        if state == "device" && !serial.contains(':') && !serial.contains("._adb-tls-connect._tcp") {
            list.push(serial.to_string());
        }
    }
    list
}

pub fn find_any_connected() -> Option<String> {
    get_authorized_devices().into_iter().next()
}

pub fn get_device_model(serial: &str) -> String {
    if serial.is_empty() {
        return "No device".into();
    }
    // Check friendly marketing name first (Xiaomi/Redmi put internal codes like 23073RPBFG in ro.product.model)
    for prop in [
        "ro.product.marketname",
        "ro.product.vendor.marketname",
        "ro.product.odm.marketname",
        "ro.product.model",
        "ro.product.device",
    ] {
        let out = Command::new(adb_exe())
            .args(["-s", serial, "shell", "getprop", prop])
            .creation_flags(CREATE_NO_WINDOW)
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .output();
        if let Ok(o) = out {
            let m = String::from_utf8_lossy(&o.stdout).trim().to_string();
            if !m.is_empty() {
                return m;
            }
        }
    }
    serial.to_string()
}

pub fn get_device_max_size(serial: &str) -> Option<u32> {
    if serial.is_empty() {
        return None;
    }
    let out = Command::new(adb_exe())
        .args(["-s", serial, "shell", "wm", "size"])
        .creation_flags(CREATE_NO_WINDOW)
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    let text = String::from_utf8_lossy(&out.stdout);
    let mut physical: Option<u32> = None;
    let mut overridden: Option<u32> = None;
    for line in text.lines() {
        let Some(pos) = line.rfind(':') else { continue };
        let dims = line[pos + 1..].trim();
        let Some((ws, hs)) = dims.split_once('x') else { continue };
        let (Ok(w), Ok(h)) = (ws.trim().parse::<u32>(), hs.trim().parse::<u32>()) else { continue };
        let mx = w.max(h);
        if mx == 0 { continue; }
        if line.to_ascii_lowercase().contains("override") {
            overridden = Some(mx);
        } else if line.to_ascii_lowercase().contains("physical") {
            physical = Some(mx);
        }
    }
    overridden.or(physical)
}

pub fn adb_keyevent(serial: &str, keycode: u32) {
    let mut cmd = Command::new(adb_exe());
    if !serial.is_empty() {
        cmd.args(["-s", serial]);
    }
    let _ = cmd
        .args(["shell", "input", "keyevent", &keycode.to_string()])
        .creation_flags(CREATE_NO_WINDOW)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

pub fn read_clipboard_text() -> Option<String> {
    const CF_UNICODETEXT: u32 = 13;
    unsafe {
        if crate::ffi::OpenClipboard(std::ptr::null_mut()) == 0 {
            return None;
        }
        let h = crate::ffi::GetClipboardData(CF_UNICODETEXT);
        let result = if !h.is_null() {
            let ptr = crate::ffi::GlobalLock(h) as *const u16;
            if !ptr.is_null() {
                let mut len = 0usize;
                while *ptr.add(len) != 0 {
                    len += 1;
                }
                let slice = std::slice::from_raw_parts(ptr, len);
                let text = String::from_utf16_lossy(slice);
                crate::ffi::GlobalUnlock(h);
                Some(text)
            } else {
                None
            }
        } else {
            None
        };
        crate::ffi::CloseClipboard();
        result
    }
}

pub fn adb_send_clipboard_text(serial: &str) {
    let Some(raw) = read_clipboard_text() else {
        return;
    };
    if raw.is_empty() {
        return;
    }
    let serial_owned = serial.to_string();
    std::thread::spawn(move || {
        let normalized = raw.replace("\r\n", "\n").replace('\r', "\n");
        let lines: Vec<&str> = normalized.split('\n').collect();
        for (idx, line) in lines.iter().enumerate() {
            if !line.is_empty() {
                let ascii: String = line.chars().filter(|c| (' '..='~').contains(c)).collect();
                if !ascii.is_empty() {
                    let encoded = ascii.replace(' ', "%s");
                    let quoted = format!("'{}'", encoded.replace('\'', "'\\''"));
                    let mut cmd = Command::new(adb_exe());
                    if !serial_owned.is_empty() {
                        cmd.args(["-s", &serial_owned]);
                    }
                    let _ = cmd
                        .args(["shell", "input", "text", &quoted])
                        .creation_flags(CREATE_NO_WINDOW)
                        .stdout(Stdio::null())
                        .stderr(Stdio::null())
                        .status();
                }
            }
            if idx + 1 < lines.len() {
                let mut cmd = Command::new(adb_exe());
                if !serial_owned.is_empty() {
                    cmd.args(["-s", &serial_owned]);
                }
                let _ = cmd
                    .args(["shell", "input", "keyevent", "66"])
                    .creation_flags(CREATE_NO_WINDOW)
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .status();
            }
        }
    });
}

pub fn adb_toggle_rotate(serial: &str) {
    let mut q = Command::new(adb_exe());
    if !serial.is_empty() {
        q.args(["-s", serial]);
    }
    let cur = q
        .args(["shell", "settings", "get", "system", "user_rotation"])
        .creation_flags(CREATE_NO_WINDOW)
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .unwrap_or_default();

    let next = if cur == "1" { "0" } else { "1" };

    let mut c1 = Command::new(adb_exe());
    if !serial.is_empty() { c1.args(["-s", serial]); }
    let _ = c1
        .args(["shell", "settings", "put", "system", "accelerometer_rotation", "0"])
        .creation_flags(CREATE_NO_WINDOW)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();

    let mut c2 = Command::new(adb_exe());
    if !serial.is_empty() { c2.args(["-s", serial]); }
    let _ = c2
        .args(["shell", "settings", "put", "system", "user_rotation", next])
        .creation_flags(CREATE_NO_WINDOW)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

pub fn save_audio_pid(pid: u32) {
    let _ = fs::write(audio_pid_path(), pid.to_string());
}

pub fn clear_audio_pid() {
    let _ = fs::remove_file(audio_pid_path());
}

pub fn read_audio_pid() -> Option<u32> {
    let raw = fs::read_to_string(audio_pid_path()).ok()?;
    raw.trim().parse::<u32>().ok()
}

pub fn is_pid_alive(pid: u32) -> bool {
    if pid == 0 {
        return false;
    }
    unsafe {
        let h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
        if h.is_null() {
            return false;
        }
        let mut code: DWORD = 0;
        let ok = GetExitCodeProcess(h, &mut code);
        CloseHandle(h);
        ok != 0 && code == STILL_ACTIVE
    }
}

pub fn terminate_pid(pid: u32) {
    if pid == 0 {
        return;
    }
    unsafe {
        let h = OpenProcess(PROCESS_TERMINATE, 0, pid);
        if !h.is_null() {
            TerminateProcess(h, 0);
            CloseHandle(h);
        }
    }
}

pub fn list_scrcpy_pids() -> Vec<u32> {
    let mut pids = Vec::new();
    unsafe {
        let snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
        if snap.is_null() || snap == (-1isize) as *mut _ {
            return pids;
        }
        let mut pe: PROCESSENTRY32W = std::mem::zeroed();
        pe.dwSize = std::mem::size_of::<PROCESSENTRY32W>() as DWORD;
        if Process32FirstW(snap, &mut pe) != 0 {
            loop {
                let len = pe.szExeFile.iter().position(|&c| c == 0).unwrap_or(pe.szExeFile.len());
                let name = String::from_utf16_lossy(&pe.szExeFile[..len]);
                if name.eq_ignore_ascii_case("scrcpy.exe") {
                    pids.push(pe.th32ProcessID);
                }
                if Process32NextW(snap, &mut pe) == 0 {
                    break;
                }
            }
        }
        CloseHandle(snap);
    }
    pids
}

struct FindCtx {
    target_pid: u32,
    found: HWND,
}

unsafe extern "system" fn enum_cb(hwnd: HWND, lparam: LPARAM) -> BOOL {
    let ctx = &mut *(lparam as *mut FindCtx);
    let mut pid: DWORD = 0;
    GetWindowThreadProcessId(hwnd, &mut pid);
    if pid == ctx.target_pid && IsWindowVisible(hwnd) != 0 {
        ctx.found = hwnd;
        return 0; // stop
    }
    1
}

pub fn find_window_for_pid(pid: u32) -> HWND {
    let mut ctx = FindCtx {
        target_pid: pid,
        found: std::ptr::null_mut(),
    };
    unsafe {
        EnumWindows(Some(enum_cb), &mut ctx as *mut FindCtx as LPARAM);
    }
    ctx.found
}

pub fn find_active_video_scrcpy() -> Option<(u32, HWND)> {
    let audio_pid = read_audio_pid();
    for pid in list_scrcpy_pids().into_iter().rev() {
        if Some(pid) == audio_pid {
            continue;
        }
        let hwnd = find_window_for_pid(pid);
        if !hwnd.is_null() {
            return Some((pid, hwnd));
        }
    }
    None
}

pub fn kill_running_audio_only() -> bool {
    if let Some(pid) = read_audio_pid() {
        if is_pid_alive(pid) && list_scrcpy_pids().contains(&pid) {
            terminate_pid(pid);
            clear_audio_pid();
            return true;
        }
        clear_audio_pid();
    }
    false
}
