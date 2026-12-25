use crate::adb::{
    clear_audio_pid, find_window_for_pid, save_audio_pid, scrcpy_exe, CREATE_NO_WINDOW,
};
use crate::ffi::{wide, MessageBoxW};
use crate::settings::{resolve_scrcpy_dir, Settings};
use std::fs;
use std::os::windows::process::CommandExt;
use std::path::PathBuf;
use std::process::Command;
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const CREATE_NEW_CONSOLE: u32 = 0x0000_0010;

pub fn spawn_self(args: &[&str]) {
    let Ok(exe) = std::env::current_exe() else {
        return;
    };
    let _ = Command::new(exe)
        .args(args)
        .creation_flags(CREATE_NO_WINDOW)
        .spawn();
}

pub fn spawn_popup(serial: &str) {
    if serial.is_empty() {
        spawn_self(&["--popup"]);
    } else {
        spawn_self(&["--popup", "--serial", serial]);
    }
}

pub fn spawn_controls(pid: u32, serial: &str) {
    let pid_str = pid.to_string();
    if serial.is_empty() {
        spawn_self(&["--controls", "--pid", &pid_str]);
    } else {
        spawn_self(&["--controls", "--pid", &pid_str, "--serial", serial]);
    }
}

fn record_file_path() -> Option<PathBuf> {
    let home = std::env::var("USERPROFILE").ok()?;
    let dir = PathBuf::from(home).join("Videos").join("scrcpy");
    let _ = fs::create_dir_all(&dir);
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    Some(dir.join(format!("scrcpy_{}.mp4", secs)))
}

#[derive(Copy, Clone, PartialEq, Eq)]
pub enum Mode {
    Both,
    Video,
    Audio,
}

pub fn launch_scrcpy(mode: Mode, serial: &str, s: &Settings) {
    let mut args: Vec<String> = Vec::new();
    if !serial.is_empty() {
        args.push("-s".into());
        args.push(serial.into());
    }

    if mode == Mode::Audio {
        args.push("--no-window".into());
        args.push("--audio-codec=raw".into());
        args.push(format!("--audio-buffer={}", s.audio_buffer_only));
        if s.audio_source != "output" && s.audio_source != "device" {
            args.push(format!("--audio-source={}", s.audio_source));
        }
    } else {
        args.push(format!("--video-codec={}", s.video_codec));
        if s.bit_rate != "Default" {
            args.push("-b".into());
            args.push(s.bit_rate.clone());
        }
        if s.max_size != "Default" {
            args.push(format!("--max-size={}", s.max_size));
        }
        if s.max_fps != "Default" {
            args.push(format!("--max-fps={}", s.max_fps));
        }
        args.push(format!("--video-buffer={}", s.video_buffer));

        if mode == Mode::Video {
            args.push("--no-audio".into());
        } else {
            args.push(format!("--audio-bit-rate={}", s.audio_bit_rate));
            args.push(format!("--audio-buffer={}", s.audio_buffer_video));
            if s.audio_source != "output" && s.audio_source != "device" {
                args.push(format!("--audio-source={}", s.audio_source));
            }
        }

        if s.orientation != "Default" {
            args.push(format!("--orientation={}", s.orientation));
        }
        if s.show_touches { args.push("--show-touches".into()); }
        if s.turn_screen_off { args.push("--turn-screen-off".into()); }
        if s.stay_awake { args.push("--stay-awake".into()); }
        if s.always_on_top { args.push("--always-on-top".into()); }
        if s.fullscreen { args.push("--fullscreen".into()); }
        if s.no_control { args.push("--no-control".into()); }
    }

    if s.record_mp4 {
        if let Some(path) = record_file_path() {
            args.push(format!("--record={}", path.to_string_lossy()));
        }
    }

    let flags = if mode == Mode::Audio {
        CREATE_NEW_CONSOLE
    } else {
        CREATE_NO_WINDOW
    };

    let scrcpy_dir = resolve_scrcpy_dir();
    let exe_path = scrcpy_exe();
    if !exe_path.exists() {
        let msg = wide("scrcpy.exe not found.\n\nPhone Mirror Auto doesn't bundle scrcpy so you can choose and update your own version.\n\nInstall scrcpy (e.g. winget install Genymobile.scrcpy), then select its folder in Phone Mirror Auto.");
        let title = wide("Phone Mirror Auto");
        unsafe {
            MessageBoxW(std::ptr::null_mut(), msg.as_ptr(), title.as_ptr(), 0x30); // MB_ICONWARNING
        }
        return;
    }

    let Ok(child) = Command::new(exe_path)
        .args(&args)
        .current_dir(&scrcpy_dir)
        .creation_flags(flags)
        .spawn()
    else {
        return;
    };

    let pid = child.id();

    if mode == Mode::Audio {
        save_audio_pid(pid);
        return;
    }

    clear_audio_pid();

    if s.show_control_bar {
        for _ in 0..20 {
            if !find_window_for_pid(pid).is_null() {
                break;
            }
            thread::sleep(Duration::from_millis(120));
        }
        spawn_controls(pid, serial);
    }
}
