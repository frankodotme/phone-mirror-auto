use crate::adb::{
    find_active_video_scrcpy, find_any_connected, get_authorized_devices_with_state,
    is_system_shutting_down, kill_running_audio_only,
};
use crate::ffi::{
    copy_wide_fixed, is_startup_enabled, set_startup_enabled, wide, AppendMenuW, CloseHandle,
    CreateMutexW, CreatePopupMenu, CreateWindowExW, DefWindowProcW, DestroyMenu, DispatchMessageW,
    FindWindowExW, GetAsyncKeyState, GetCursorPos, GetLastError, GetMessageW, GetModuleHandleW,
    IsIconic, KillTimer, LoadIconW, MessageBoxW, OpenMutexW, PostMessageW, PostQuitMessage,
    RegisterClassExW, RegisterHotKey, SetForegroundWindow, SetTimer, ShellExecuteW,
    Shell_NotifyIconW, ShowWindow, TrackPopupMenu, TranslateMessage, UnregisterHotKey,
    ERROR_ALREADY_EXISTS, HWND, LPARAM, LRESULT, MF_CHECKED, MF_SEPARATOR, MF_STRING, MOD_NOREPEAT,
    MSG, NIIF_INFO, NIF_ICON, NIF_INFO, NIF_MESSAGE, NIF_TIP, NIM_ADD, NIM_DELETE,
    NOTIFYICONDATAW, POINT, SW_RESTORE, SW_SHOWNORMAL, TPM_NONOTIFY, TPM_RETURNCMD,
    TPM_RIGHTBUTTON, UINT, VK_RMENU, WM_APP, WM_DESTROY, WM_ENDSESSION, WM_HOTKEY,
    WM_QUERYENDSESSION, WM_TIMER, WNDCLASSEXW, WPARAM, WS_EX_TOOLWINDOW, WS_POPUP,
};
use crate::ios;
use crate::launcher::{spawn_controls, spawn_popup};
use crate::settings::{
    app_data_dir, ensure_settings_file_exists, parse_hotkey, read_allowed_devices_raw,
    read_hotkey_raw, settings_path, DEFAULT_HOTKEY,
};
use std::collections::HashSet;
use std::fs;
use std::time::SystemTime;

const HOTKEY_ID: i32 = 1;
const TIMER_POLL: usize = 1;
const POLL_MS: u32 = 2000;
const TRAY_ICON_ID: u32 = 1;
pub const WM_HOTKEY_PAUSE: UINT = WM_APP + 1;
const WM_TRAY_ICON: UINT = WM_APP + 2;
const WM_OPEN_LAUNCHER: UINT = WM_APP + 3;

const IDM_OPEN: usize = 1001;
const IDM_STARTUP: usize = 1002;
const IDM_SETTINGS_DIR: usize = 1003;
const IDM_EXIT: usize = 1004;

const TRAY_WM_LBUTTONUP: isize = 0x0202;
const TRAY_WM_RBUTTONUP: isize = 0x0205;
const TRAY_WM_CONTEXTMENU: isize = 0x007B;

struct WatcherState {
    hwnd: HWND,
    seen: HashSet<String>,
    active_hotkey: String,
    hotkey_ok: bool,
    hotkey_paused: bool,
    shutting_down: bool,
    settings_mtime: Option<SystemTime>,
}

static mut STATE: Option<WatcherState> = None;

fn current_settings_mtime() -> Option<SystemTime> {
    fs::metadata(settings_path()).ok()?.modified().ok()
}

fn reload_hotkey_if_changed(st: &mut WatcherState, force: bool) {
    if st.hotkey_paused {
        return;
    }
    let mtime = current_settings_mtime();
    if !force && mtime == st.settings_mtime {
        return;
    }
    st.settings_mtime = mtime;

    let mut desired = read_hotkey_raw();
    if !force && desired.eq_ignore_ascii_case(&st.active_hotkey) {
        return;
    }

    let (mods, vk) = match parse_hotkey(&desired) {
        Some(pair) => pair,
        None => {
            desired = DEFAULT_HOTKEY.to_string();
            parse_hotkey(&desired).unwrap()
        }
    };

    unsafe {
        if st.hotkey_ok {
            UnregisterHotKey(st.hwnd, HOTKEY_ID);
            st.hotkey_ok = false;
        }
        st.hotkey_ok = RegisterHotKey(st.hwnd, HOTKEY_ID, mods | MOD_NOREPEAT, vk) != 0;
    }
    st.active_hotkey = desired;
}

fn is_controls_running() -> bool {
    let name = wide("Local\\ScrcpyControlsBar");
    unsafe {
        let h = OpenMutexW(0x0010_0000, 0, name.as_ptr()); // SYNCHRONIZE
        if !h.is_null() {
            CloseHandle(h);
            true
        } else {
            false
        }
    }
}

fn is_popup_open() -> bool {
    let name = wide("Local\\ScrcpyPopupOpen");
    unsafe {
        let h = OpenMutexW(0x0010_0000, 0, name.as_ptr()); // SYNCHRONIZE
        if !h.is_null() {
            CloseHandle(h);
            true
        } else {
            false
        }
    }
}

fn focus_window_by_class(class_name: &str) -> bool {
    let cls = wide(class_name);
    unsafe {
        let h = FindWindowExW(std::ptr::null_mut(), std::ptr::null_mut(), cls.as_ptr(), std::ptr::null());
        if !h.is_null() {
            if IsIconic(h) != 0 {
                ShowWindow(h, SW_RESTORE);
            }
            SetForegroundWindow(h);
            return true;
        }
    }
    false
}

fn on_hotkey() {
    // If the popup is already open, just bring it forward (never open a duplicate)
    if is_popup_open() {
        focus_window_by_class("ScrcpyRsPopupClass");
        return;
    }

    // 1. Audio-only mode: stop it and reopen main menu (no controls bar)
    if kill_running_audio_only() {
        let serial = find_any_connected().unwrap_or_default();
        spawn_popup(&serial);
        return;
    }

    // 2. Video scrcpy window running: reopen (or focus) single docked controls bar
    if let Some((pid, _hwnd)) = find_active_video_scrcpy() {
        if is_controls_running() {
            focus_window_by_class("ScrcpyRsControlsClass");
        } else {
            let serial = find_any_connected().unwrap_or_default();
            spawn_controls(pid, &serial);
        }
        return;
    }

    // 3. Nothing running: hotkey ALWAYS opens for ANY connected Android device
    if let Some(serial) = find_any_connected() {
        spawn_popup(&serial);
        return;
    }

    // 4. If only an iPhone/iPad is connected via USB (requires Apple Devices / iTunes usbmuxd)
    if let Some(udid) = ios::get_usb_iphones().into_iter().next() {
        let short = ios::short_udid(&udid);
        let msg = wide(&format!(
            "iPhone detected over USB ({}).\n\nWindows does not provide Apple's native USB screen-capture API (it is macOS-only). For live iPhone mirroring on Windows, use an AirPlay receiver (such as UxPlay or Let'sView), or run Phone Mirror Auto on macOS.",
            short
        ));
        let title = wide("Phone Mirror Auto");
        unsafe {
            MessageBoxW(std::ptr::null_mut(), msg.as_ptr(), title.as_ptr(), 0x40); // MB_ICONINFORMATION
        }
    }
}

fn on_poll(st: &mut WatcherState) {
    if st.shutting_down || is_system_shutting_down() {
        return;
    }
    reload_hotkey_if_changed(st, false);

    let allowed = read_allowed_devices_raw();
    let (devices, _daemon_alive) = get_authorized_devices_with_state(false);
    let current: HashSet<String> = devices.into_iter().collect();
    st.seen.retain(|s| current.contains(s));

    for dev in current {
        if st.seen.contains(&dev) {
            continue;
        }
        st.seen.insert(dev.clone());
        // Only auto-open for devices explicitly on the whitelist (default empty = manual keybind only)
        if allowed.iter().any(|a| a == &dev) {
            spawn_popup(&dev);
        }
    }
}

fn add_tray_icon(hwnd: HWND, hinst: crate::ffi::HINSTANCE, show_welcome: bool, hotkey: &str) {
    unsafe {
        let mut nid: NOTIFYICONDATAW = std::mem::zeroed();
        nid.cbSize = std::mem::size_of::<NOTIFYICONDATAW>() as u32;
        nid.hWnd = hwnd;
        nid.uID = TRAY_ICON_ID;
        nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
        nid.uCallbackMessage = WM_TRAY_ICON;
        nid.hIcon = LoadIconW(hinst, 1usize as *const u16);
        copy_wide_fixed(&mut nid.szTip, "Phone Mirror Auto");
        if show_welcome {
            nid.uFlags |= NIF_INFO;
            nid.dwInfoFlags = NIIF_INFO;
            copy_wide_fixed(&mut nid.szInfoTitle, "Phone Mirror Auto is running");
            let info = format!(
                "Running in the system tray. Press {} or click the tray icon anytime. Right-click to enable Start at Login.",
                hotkey
            );
            copy_wide_fixed(&mut nid.szInfo, &info);
        }
        Shell_NotifyIconW(NIM_ADD, &mut nid);
    }
}

fn remove_tray_icon(hwnd: HWND) {
    unsafe {
        let mut nid: NOTIFYICONDATAW = std::mem::zeroed();
        nid.cbSize = std::mem::size_of::<NOTIFYICONDATAW>() as u32;
        nid.hWnd = hwnd;
        nid.uID = TRAY_ICON_ID;
        Shell_NotifyIconW(NIM_DELETE, &mut nid);
    }
}

fn show_tray_menu(hwnd: HWND) {
    unsafe {
        let menu = CreatePopupMenu();
        if menu.is_null() {
            return;
        }
        let hk = read_hotkey_raw();
        let open_txt = wide(&format!("Open Phone Mirror Auto ({})", hk));
        let startup_txt = wide("Start at Login");
        let dir_txt = wide("Open settings folder");
        let exit_txt = wide("Exit");

        let startup_flags = if is_startup_enabled() {
            MF_STRING | MF_CHECKED
        } else {
            MF_STRING
        };

        AppendMenuW(menu, MF_STRING, IDM_OPEN, open_txt.as_ptr());
        AppendMenuW(menu, MF_SEPARATOR, 0, std::ptr::null());
        AppendMenuW(menu, startup_flags, IDM_STARTUP, startup_txt.as_ptr());
        AppendMenuW(menu, MF_STRING, IDM_SETTINGS_DIR, dir_txt.as_ptr());
        AppendMenuW(menu, MF_SEPARATOR, 0, std::ptr::null());
        AppendMenuW(menu, MF_STRING, IDM_EXIT, exit_txt.as_ptr());

        let mut pt = POINT { x: 0, y: 0 };
        GetCursorPos(&mut pt);
        SetForegroundWindow(hwnd);
        let cmd = TrackPopupMenu(
            menu,
            TPM_RIGHTBUTTON | TPM_RETURNCMD | TPM_NONOTIFY,
            pt.x,
            pt.y,
            0,
            hwnd,
            std::ptr::null(),
        ) as usize;
        DestroyMenu(menu);

        match cmd {
            IDM_OPEN => on_hotkey(),
            IDM_STARTUP => set_startup_enabled(!is_startup_enabled()),
            IDM_SETTINGS_DIR => {
                let dir = app_data_dir();
                let op = wide("open");
                let path = wide(&dir.to_string_lossy());
                ShellExecuteW(
                    std::ptr::null_mut(),
                    op.as_ptr(),
                    path.as_ptr(),
                    std::ptr::null(),
                    std::ptr::null(),
                    SW_SHOWNORMAL,
                );
            }
            IDM_EXIT => {
                remove_tray_icon(hwnd);
                PostQuitMessage(0);
            }
            _ => {}
        }
    }
}

unsafe extern "system" fn wnd_proc(hwnd: HWND, msg: UINT, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    match msg {
        WM_HOTKEY_PAUSE => {
            if let Some(ref mut st) = STATE {
                if wparam != 0 {
                    st.hotkey_paused = true;
                    if st.hotkey_ok {
                        UnregisterHotKey(hwnd, HOTKEY_ID);
                        st.hotkey_ok = false;
                    }
                } else {
                    st.hotkey_paused = false;
                    reload_hotkey_if_changed(st, true);
                }
            }
            0
        }
        WM_HOTKEY if wparam as i32 == HOTKEY_ID => {
            // Ignore AltGr (which Windows sends as Left Ctrl + Right Alt / VK_RMENU)
            let altgr_down = (GetAsyncKeyState(VK_RMENU) as u16 & 0x8000) != 0;
            if altgr_down {
                if let Some(ref st) = STATE {
                    let hk = st.active_hotkey.to_ascii_uppercase();
                    if hk.contains("CTRL") && hk.contains("ALT") {
                        return 0;
                    }
                }
            }
            on_hotkey();
            0
        }
        WM_TIMER if wparam == TIMER_POLL => {
            if let Some(ref mut st) = STATE {
                on_poll(st);
            }
            0
        }
        WM_TRAY_ICON => {
            if lparam == TRAY_WM_LBUTTONUP {
                on_hotkey();
            } else if lparam == TRAY_WM_RBUTTONUP || lparam == TRAY_WM_CONTEXTMENU {
                show_tray_menu(hwnd);
            }
            0
        }
        WM_OPEN_LAUNCHER => {
            on_hotkey();
            0
        }
        WM_QUERYENDSESSION => {
            // Stop polling immediately so we never spawn adb.exe during Windows shutdown
            if let Some(ref mut st) = STATE {
                st.shutting_down = true;
                KillTimer(hwnd, TIMER_POLL);
                if st.hotkey_ok {
                    UnregisterHotKey(hwnd, HOTKEY_ID);
                    st.hotkey_ok = false;
                }
            }
            1
        }
        WM_ENDSESSION => {
            if wparam != 0 {
                if let Some(ref mut st) = STATE {
                    st.shutting_down = true;
                    KillTimer(hwnd, TIMER_POLL);
                    if st.hotkey_ok {
                        UnregisterHotKey(hwnd, HOTKEY_ID);
                        st.hotkey_ok = false;
                    }
                }
                PostQuitMessage(0);
            }
            0
        }
        WM_DESTROY => {
            remove_tray_icon(hwnd);
            KillTimer(hwnd, TIMER_POLL);
            if let Some(ref mut st) = STATE {
                if st.hotkey_ok {
                    UnregisterHotKey(hwnd, HOTKEY_ID);
                    st.hotkey_ok = false;
                }
            }
            PostQuitMessage(0);
            0
        }
        _ => DefWindowProcW(hwnd, msg, wparam, lparam),
    }
}

pub fn run() {
    let mutex_name = wide("Local\\ScrcpyAutoPopupWatcher");
    unsafe {
        let mutex = CreateMutexW(std::ptr::null_mut(), 1, mutex_name.as_ptr());
        if mutex.is_null() || GetLastError() == ERROR_ALREADY_EXISTS {
            if !mutex.is_null() {
                CloseHandle(mutex);
            }
            // If user double-clicks the exe while it's already running in the tray, open the launcher
            let cls = wide("ScrcpyRsWatcherClass");
            let existing = FindWindowExW(std::ptr::null_mut(), std::ptr::null_mut(), cls.as_ptr(), std::ptr::null());
            if !existing.is_null() {
                PostMessageW(existing, WM_OPEN_LAUNCHER, 0, 0);
            }
            return;
        }

        let first_run = ensure_settings_file_exists();

        let hinst = GetModuleHandleW(std::ptr::null());
        let cls_name = wide("ScrcpyRsWatcherClass");
        let wc = WNDCLASSEXW {
            cbSize: std::mem::size_of::<WNDCLASSEXW>() as UINT,
            style: 0,
            lpfnWndProc: Some(wnd_proc),
            cbClsExtra: 0,
            cbWndExtra: 0,
            hInstance: hinst,
            hIcon: std::ptr::null_mut(),
            hCursor: std::ptr::null_mut(),
            hbrBackground: std::ptr::null_mut(),
            lpszMenuName: std::ptr::null(),
            lpszClassName: cls_name.as_ptr(),
            hIconSm: std::ptr::null_mut(),
        };
        RegisterClassExW(&wc);

        // Use a hidden top-level tool window (instead of HWND_MESSAGE) so Windows delivers WM_QUERYENDSESSION / WM_ENDSESSION
        let hwnd = CreateWindowExW(
            WS_EX_TOOLWINDOW,
            cls_name.as_ptr(),
            cls_name.as_ptr(),
            WS_POPUP,
            0, 0, 0, 0,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            hinst,
            std::ptr::null_mut(),
        );
        if hwnd.is_null() {
            CloseHandle(mutex);
            return;
        }

        let mut seen = HashSet::new();
        for d in get_authorized_devices_with_state(false).0 {
            seen.insert(d);
        }

        let mut st = WatcherState {
            hwnd,
            seen,
            active_hotkey: String::new(),
            hotkey_ok: false,
            hotkey_paused: false,
            shutting_down: false,
            settings_mtime: None,
        };
        reload_hotkey_if_changed(&mut st, true);
        let active_hk = st.active_hotkey.clone();
        STATE = Some(st);

        add_tray_icon(hwnd, hinst, first_run, &active_hk);
        SetTimer(hwnd, TIMER_POLL, POLL_MS, std::ptr::null_mut());

        let mut msg: MSG = std::mem::zeroed();
        while GetMessageW(&mut msg, std::ptr::null_mut(), 0, 0) > 0 {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }

        STATE = None;
        CloseHandle(mutex);
    }
}
