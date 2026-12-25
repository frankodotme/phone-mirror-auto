use crate::adb::{adb_keyevent, adb_send_clipboard_text, adb_toggle_rotate, find_active_video_scrcpy, find_window_for_pid, is_pid_alive, terminate_pid};
use crate::ffi::{
    draw_rounded_box, draw_text_line, get_dpi_scale, get_system_accent_palette, is_left_mouse_down, make_font, pt_in_rect,
    rgb, send_alt_key, set_topmost_instant, set_window_dark_round, wide, BeginPaint, BitBlt,
    CloseHandle, CreateCompatibleBitmap, CreateCompatibleDC, CreateMutexW, CreatePen,
    CreateSolidBrush, CreateWindowExW, DefWindowProcW, DeleteDC, DeleteObject, DestroyWindow,
    DispatchMessageW, DwmGetWindowAttribute, EndPaint, FillRect, GetClientRect,
    GetForegroundWindow, GetLastError, GetMessageW, GetModuleHandleW, GetMonitorInfoW,
    GetWindowRect, InvalidateRect, IsIconic, IsWindow, KillTimer, LoadCursorW, LoadIconW, MonitorFromWindow,
    PostMessageW, PostQuitMessage, RegisterClassExW, ReleaseCapture, SelectObject, SendMessageW,
    SetCursor, SetLayeredWindowAttributes, SetTimer, SetWindowPos, ShowWindow, TranslateMessage,
    COLORREF, CS_HREDRAW, CS_VREDRAW, DT_CENTER, DT_LEFT, DWMWA_EXTENDED_FRAME_BOUNDS,
    ERROR_ALREADY_EXISTS, FW_BOLD, FW_NORMAL, HFONT, HGDIOBJ, HTCAPTION, HWND, IDC_ARROW, IDC_HAND,
    IDC_SIZEALL, LPARAM, LRESULT, LWA_ALPHA, MONITORINFO, MONITOR_DEFAULTTONEAREST, MSG,
    PAINTSTRUCT, PS_SOLID, RECT, SRCCOPY, SWP_NOACTIVATE, SWP_NOSIZE, SW_SHOW, UINT, WM_CLOSE,
    WM_DESTROY, WM_ERASEBKGND, WM_LBUTTONDOWN, WM_LBUTTONUP, WM_MOUSEMOVE, WM_NCLBUTTONDOWN,
    WM_PAINT, WM_SETCURSOR, WM_TIMER, WNDCLASSEXW, WPARAM, WS_EX_LAYERED, WS_EX_TOOLWINDOW,
    WS_POPUP,
};
use crate::launcher::spawn_popup;
use std::ffi::c_void;
use std::time::Instant;

const BG: COLORREF = rgb(30, 30, 32);
const BORDER: COLORREF = rgb(56, 56, 64);
const DIVIDER: COLORREF = rgb(46, 46, 51);
const TEXT_MAIN: COLORREF = rgb(230, 230, 236);
const TEXT_MUTED: COLORREF = rgb(142, 142, 154);

const BTN_BG: COLORREF = rgb(42, 42, 47);
const BTN_HOVER: COLORREF = rgb(53, 53, 60);
const BTN_PRESS: COLORREF = rgb(35, 35, 40);
const BTN_BORDER: COLORREF = rgb(56, 56, 64);

const DNG_BG: COLORREF = rgb(30, 30, 32);
const DNG_HOVER: COLORREF = rgb(52, 36, 39);
const DNG_PRESS: COLORREF = rgb(40, 28, 30);
const DNG_BORDER: COLORREF = rgb(59, 43, 46);
const DNG_TEXT: COLORREF = rgb(212, 136, 142);

const PIN_OFF: COLORREF = rgb(104, 104, 117);

const TIMER_TRACK: usize = 1;
const TIMER_EXIT: usize = 2;

#[derive(Copy, Clone, PartialEq, Eq)]
enum BtnKind {
    Normal,
    Accent,
    Danger,
    Icon,
}

#[derive(Copy, Clone, PartialEq, Eq)]
enum BtnId {
    Pin,
    Hide,
    ScreenOff,
    ScreenOn,
    Rotate,
    Full,
    OneToOne,
    VolDown,
    VolUp,
    Mute,
    Back,
    Home,
    Recents,
    Notif,
    PasteText,
    Power,
    SwitchMode,
    Disconnect,
}

struct Btn {
    id: BtnId,
    label: &'static str,
    rect: RECT,
    kind: BtnKind,
    font_idx: usize,
}

struct CtrlState {
    hwnd: HWND,
    scale: f32,
    w: i32,
    fonts: [HFONT; 4], // 0: normal, 1: bold small, 2: icon, 3: big symbol
    drag_rect: RECT,
    dividers: [i32; 2],
    pad: i32,
    btns: Vec<Btn>,
    hover: Option<usize>,
    pressed: Option<usize>,
    target_pid: u32,
    target_hwnd: HWND,
    serial: String,
    is_docked: bool,
    is_moving: bool,
    last_rect_key: [i32; 4],
    has_rect: bool,
    last_move: Instant,
    last_top: Option<bool>,
    visible_alpha: bool,
    ever_had_window: bool,
    missing_ticks: u32,
}

static mut CSTATE: Option<CtrlState> = None;

fn sc(scale: f32, v: i32) -> i32 {
    (v as f32 * scale).round() as i32
}

fn build_layout(scale: f32) -> (i32, i32, RECT, [i32; 2], i32, Vec<Btn>) {
    let pad = sc(scale, 9);
    let inner_w = sc(scale, 130);
    let form_w = inner_w + pad * 2;
    let gap = sc(scale, 5);
    let btn_h = sc(scale, 28);
    let mut y = sc(scale, 8);
    let mut btns = Vec::new();

    let drag_rect = RECT { left: pad, top: y - sc(scale, 2), right: form_w - pad - sc(scale, 46), bottom: y + sc(scale, 20) };
    let icon_s = sc(scale, 20);
    btns.push(Btn {
        id: BtnId::Pin,
        label: "●",
        rect: RECT { left: form_w - pad - icon_s * 2 - sc(scale, 2), top: y - sc(scale, 1), right: form_w - pad - icon_s - sc(scale, 2), bottom: y - sc(scale, 1) + icon_s },
        kind: BtnKind::Icon,
        font_idx: 2,
    });
    btns.push(Btn {
        id: BtnId::Hide,
        label: "×",
        rect: RECT { left: form_w - pad - icon_s, top: y - sc(scale, 1), right: form_w - pad, bottom: y - sc(scale, 1) + icon_s },
        kind: BtnKind::Icon,
        font_idx: 3,
    });
    y += sc(scale, 25);

    let add_full = |btns: &mut Vec<Btn>, id: BtnId, label: &'static str, kind: BtnKind, yy: i32| {
        btns.push(Btn { id, label, rect: RECT { left: pad, top: yy, right: pad + inner_w, bottom: yy + btn_h }, kind, font_idx: 0 });
    };

    add_full(&mut btns, BtnId::ScreenOff, "Screen off", BtnKind::Accent, y); y += btn_h + gap;
    add_full(&mut btns, BtnId::ScreenOn, "Screen on", BtnKind::Normal, y); y += btn_h + gap;
    add_full(&mut btns, BtnId::Rotate, "Rotate", BtnKind::Normal, y); y += btn_h + gap;

    let half_w = (inner_w - gap) / 2;
    btns.push(Btn { id: BtnId::Full, label: "Full", rect: RECT { left: pad, top: y, right: pad + half_w, bottom: y + btn_h }, kind: BtnKind::Normal, font_idx: 0 });
    btns.push(Btn { id: BtnId::OneToOne, label: "1:1", rect: RECT { left: pad + half_w + gap, top: y, right: pad + inner_w, bottom: y + btn_h }, kind: BtnKind::Normal, font_idx: 0 });
    y += btn_h + sc(scale, 8);

    let div1 = y;
    y += sc(scale, 8);

    let third_w = (inner_w - gap * 2) / 3;
    let x1 = pad;
    let x2 = pad + third_w + gap;
    let x3 = pad + (third_w + gap) * 2;
    btns.push(Btn { id: BtnId::VolDown, label: "−", rect: RECT { left: x1, top: y, right: x1 + third_w, bottom: y + btn_h }, kind: BtnKind::Normal, font_idx: 3 });
    btns.push(Btn { id: BtnId::VolUp, label: "+", rect: RECT { left: x2, top: y, right: x2 + third_w, bottom: y + btn_h }, kind: BtnKind::Normal, font_idx: 3 });
    btns.push(Btn { id: BtnId::Mute, label: "M", rect: RECT { left: x3, top: y, right: pad + inner_w, bottom: y + btn_h }, kind: BtnKind::Normal, font_idx: 0 });
    y += btn_h + gap;

    btns.push(Btn { id: BtnId::Back, label: "‹", rect: RECT { left: x1, top: y, right: x1 + third_w, bottom: y + btn_h }, kind: BtnKind::Normal, font_idx: 3 });
    btns.push(Btn { id: BtnId::Home, label: "○", rect: RECT { left: x2, top: y, right: x2 + third_w, bottom: y + btn_h }, kind: BtnKind::Normal, font_idx: 0 });
    btns.push(Btn { id: BtnId::Recents, label: "□", rect: RECT { left: x3, top: y, right: pad + inner_w, bottom: y + btn_h }, kind: BtnKind::Normal, font_idx: 0 });
    y += btn_h + gap;

    add_full(&mut btns, BtnId::Notif, "Notifications", BtnKind::Normal, y); y += btn_h + gap;
    add_full(&mut btns, BtnId::PasteText, "Paste text", BtnKind::Normal, y); y += btn_h + gap;
    add_full(&mut btns, BtnId::Power, "Power / Lock", BtnKind::Normal, y); y += btn_h + sc(scale, 8);

    let div2 = y;
    y += sc(scale, 8);

    add_full(&mut btns, BtnId::SwitchMode, "Switch mode", BtnKind::Normal, y); y += btn_h + gap;
    add_full(&mut btns, BtnId::Disconnect, "Disconnect", BtnKind::Danger, y); y += btn_h + pad;

    (form_w, y, drag_rect, [div1, div2], pad, btns)
}

fn ensure_target_hwnd(st: &mut CtrlState) -> HWND {
    if !st.target_hwnd.is_null() && unsafe { IsWindow(st.target_hwnd) != 0 } {
        return st.target_hwnd;
    }
    if st.target_pid != 0 {
        let h = find_window_for_pid(st.target_pid);
        if !h.is_null() {
            st.target_hwnd = h;
            return h;
        }
        if !is_pid_alive(st.target_pid) {
            st.target_hwnd = std::ptr::null_mut();
            return std::ptr::null_mut();
        }
    } else if let Some((pid, h)) = find_active_video_scrcpy() {
        st.target_pid = pid;
        st.target_hwnd = h;
        return h;
    }
    std::ptr::null_mut()
}

fn set_alpha_visible(st: &mut CtrlState, vis: bool) {
    if st.visible_alpha == vis {
        return;
    }
    st.visible_alpha = vis;
    unsafe {
        SetLayeredWindowAttributes(st.hwnd, 0, if vis { 255 } else { 0 }, LWA_ALPHA);
    }
}

fn update_docked_position(st: &mut CtrlState, force_snap: bool) {
    let target = ensure_target_hwnd(st);
    if target.is_null() {
        return;
    }

    unsafe {
        if IsIconic(target) != 0 {
            set_alpha_visible(st, false);
            st.is_moving = false;
            return;
        }

        if !st.is_docked {
            set_alpha_visible(st, true);
            return;
        }

        let mut rect = RECT::default();
        if DwmGetWindowAttribute(
            target,
            DWMWA_EXTENDED_FRAME_BOUNDS,
            &mut rect as *mut RECT as *mut c_void,
            std::mem::size_of::<RECT>() as u32,
        ) != 0
        {
            if GetWindowRect(target, &mut rect) == 0 {
                return;
            }
        }

        let key = [rect.left, rect.top, rect.right, rect.bottom];
        let now = Instant::now();

        if !force_snap {
            if !st.has_rect {
                st.last_rect_key = key;
                st.has_rect = true;
            } else if key != st.last_rect_key {
                st.last_rect_key = key;
                st.last_move = now;
                st.is_moving = true;
                set_alpha_visible(st, false);
                return;
            } else if st.is_moving {
                if is_left_mouse_down() {
                    st.last_move = now;
                    return;
                }
                if now.duration_since(st.last_move).as_millis() < 60 {
                    return;
                }
                st.is_moving = false;
            }
        } else {
            st.last_rect_key = key;
            st.has_rect = true;
            st.is_moving = false;
        }

        let gap = sc(st.scale, 6);
        let mut tx = rect.right + gap;
        let ty = rect.top;

        let mon = MonitorFromWindow(target, MONITOR_DEFAULTTONEAREST);
        let mut mi = MONITORINFO {
            cbSize: std::mem::size_of::<MONITORINFO>() as u32,
            rcMonitor: RECT::default(),
            rcWork: RECT::default(),
            dwFlags: 0,
        };
        if GetMonitorInfoW(mon, &mut mi) != 0 && tx + st.w > mi.rcWork.right {
            let left_opt = rect.left - st.w - gap;
            tx = if left_opt >= mi.rcWork.left {
                left_opt
            } else {
                mi.rcWork.right - st.w - sc(st.scale, 4)
            };
        }

        let mut my_rect = RECT::default();
        GetWindowRect(st.hwnd, &mut my_rect);
        if my_rect.left != tx || my_rect.top != ty {
            SetWindowPos(st.hwnd, std::ptr::null_mut(), tx, ty, 0, 0, SWP_NOSIZE | SWP_NOACTIVATE);
        }

        set_alpha_visible(st, true);

        let fg = GetForegroundWindow();
        let should_top = fg == target || fg == st.hwnd;
        if st.last_top != Some(should_top) {
            st.last_top = Some(should_top);
            set_topmost_instant(st.hwnd, fg, should_top);
        }
    }
}

fn handle_click(st: &mut CtrlState, id: BtnId) {
    match id {
        BtnId::Pin => {
            st.is_docked = !st.is_docked;
            st.last_top = None;
            if st.is_docked {
                update_docked_position(st, true);
            } else {
                set_topmost_instant(st.hwnd, std::ptr::null_mut(), true);
            }
            unsafe { InvalidateRect(st.hwnd, std::ptr::null(), 0); }
        }
        BtnId::Hide => unsafe { DestroyWindow(st.hwnd); },
        BtnId::ScreenOff => { let h = ensure_target_hwnd(st); send_alt_key(h, 0x4F, false); }
        BtnId::ScreenOn => { let h = ensure_target_hwnd(st); send_alt_key(h, 0x4F, true); }
        BtnId::Rotate => adb_toggle_rotate(&st.serial),
        BtnId::Full => { let h = ensure_target_hwnd(st); send_alt_key(h, 0x46, false); }
        BtnId::OneToOne => { let h = ensure_target_hwnd(st); send_alt_key(h, 0x47, false); }
        BtnId::VolDown => adb_keyevent(&st.serial, 25),
        BtnId::VolUp => adb_keyevent(&st.serial, 24),
        BtnId::Mute => adb_keyevent(&st.serial, 164),
        BtnId::Back => adb_keyevent(&st.serial, 4),
        BtnId::Home => adb_keyevent(&st.serial, 3),
        BtnId::Recents => adb_keyevent(&st.serial, 187),
        BtnId::Notif => { let h = ensure_target_hwnd(st); send_alt_key(h, 0x4E, false); }
        BtnId::PasteText => adb_send_clipboard_text(&st.serial),
        BtnId::Power => adb_keyevent(&st.serial, 26),
        BtnId::SwitchMode => {
            let h = ensure_target_hwnd(st);
            if !h.is_null() {
                unsafe { PostMessageW(h, WM_CLOSE, 0, 0); }
            }
            let pid = st.target_pid;
            let serial = st.serial.clone();
            unsafe { crate::ffi::Sleep(150); }
            if pid != 0 && is_pid_alive(pid) {
                terminate_pid(pid);
            }
            spawn_popup(&serial);
            unsafe { DestroyWindow(st.hwnd); }
        }
        BtnId::Disconnect => {
            let h = ensure_target_hwnd(st);
            if !h.is_null() {
                unsafe { PostMessageW(h, WM_CLOSE, 0, 0); }
            }
            let pid = st.target_pid;
            unsafe { crate::ffi::Sleep(150); }
            if pid != 0 && is_pid_alive(pid) {
                terminate_pid(pid);
            }
            unsafe { DestroyWindow(st.hwnd); }
        }
    }
}

fn draw_speaker_icon(hdc: crate::ffi::HDC, cx: i32, cy: i32, s: f32, color: COLORREF) {
    unsafe {
        let br = CreateSolidBrush(color);
        let pen = CreatePen(PS_SOLID, (1.0 * s).round().max(1.0) as i32, color);
        let old_p = SelectObject(hdc, pen as HGDIOBJ);
        let old_b = SelectObject(hdc, br as HGDIOBJ);
        // Speaker body box
        let bx1 = cx - sc(s, 5);
        let bx2 = cx - sc(s, 2);
        let by1 = cy - sc(s, 2);
        let by2 = cy + sc(s, 2);
        crate::ffi::Rectangle(hdc, bx1, by1, bx2, by2);
        // Speaker cone (simple filled lines for crisp small-size rendering)
        for dx in 0..=sc(s, 3) {
            let expand = dx;
            let x = bx2 + dx;
            crate::ffi::MoveToEx(hdc, x, by1 - expand, std::ptr::null_mut());
            crate::ffi::LineTo(hdc, x, by2 + expand + 1);
        }
        SelectObject(hdc, old_b);
        SelectObject(hdc, old_p);
        DeleteObject(pen as HGDIOBJ);
        DeleteObject(br as HGDIOBJ);
    }
}

fn draw_ctrl_icon(hdc: crate::ffi::HDC, id: BtnId, r: RECT, s: f32, color: COLORREF, filled: bool) {
    let cx = (r.left + r.right) / 2;
    let cy = (r.top + r.bottom) / 2;
    let pw = (1.4 * s).round().max(1.0) as i32;
    unsafe {
        let pen = CreatePen(PS_SOLID, pw, color);
        let old_p = SelectObject(hdc, pen as HGDIOBJ);
        let old_b = SelectObject(hdc, crate::ffi::GetStockObject(crate::ffi::NULL_BRUSH));
        match id {
            BtnId::Pin => {
                let rad = sc(s, 3);
                if filled {
                    let br = CreateSolidBrush(color);
                    let prev_b = SelectObject(hdc, br as HGDIOBJ);
                    crate::ffi::Ellipse(hdc, cx - rad, cy - sc(s, 5), cx + rad + 1, cy - sc(s, 5) + rad * 2 + 1);
                    SelectObject(hdc, prev_b);
                    DeleteObject(br as HGDIOBJ);
                } else {
                    crate::ffi::Ellipse(hdc, cx - rad, cy - sc(s, 5), cx + rad + 1, cy - sc(s, 5) + rad * 2 + 1);
                }
                crate::ffi::MoveToEx(hdc, cx, cy + sc(s, 2), std::ptr::null_mut());
                crate::ffi::LineTo(hdc, cx, cy + sc(s, 6));
            }
            BtnId::Hide => {
                let d = sc(s, 4);
                crate::ffi::MoveToEx(hdc, cx - d, cy - d, std::ptr::null_mut());
                crate::ffi::LineTo(hdc, cx + d + 1, cy + d + 1);
                crate::ffi::MoveToEx(hdc, cx + d, cy - d, std::ptr::null_mut());
                crate::ffi::LineTo(hdc, cx - d - 1, cy + d + 1);
            }
            BtnId::VolDown => {
                draw_speaker_icon(hdc, cx - sc(s, 1), cy, s, color);
                crate::ffi::MoveToEx(hdc, cx + sc(s, 3), cy, std::ptr::null_mut());
                crate::ffi::LineTo(hdc, cx + sc(s, 7), cy);
            }
            BtnId::VolUp => {
                draw_speaker_icon(hdc, cx - sc(s, 2), cy, s, color);
                crate::ffi::MoveToEx(hdc, cx + sc(s, 3), cy - sc(s, 3), std::ptr::null_mut());
                crate::ffi::LineTo(hdc, cx + sc(s, 4), cy);
                crate::ffi::LineTo(hdc, cx + sc(s, 3), cy + sc(s, 3));
                crate::ffi::MoveToEx(hdc, cx + sc(s, 5), cy - sc(s, 5), std::ptr::null_mut());
                crate::ffi::LineTo(hdc, cx + sc(s, 7), cy);
                crate::ffi::LineTo(hdc, cx + sc(s, 5), cy + sc(s, 5));
            }
            BtnId::Mute => {
                draw_speaker_icon(hdc, cx - sc(s, 2), cy, s, color);
                crate::ffi::MoveToEx(hdc, cx + sc(s, 2), cy - sc(s, 3), std::ptr::null_mut());
                crate::ffi::LineTo(hdc, cx + sc(s, 7), cy + sc(s, 3));
                crate::ffi::MoveToEx(hdc, cx + sc(s, 7), cy - sc(s, 3), std::ptr::null_mut());
                crate::ffi::LineTo(hdc, cx + sc(s, 2), cy + sc(s, 3));
            }
            BtnId::Back => {
                crate::ffi::MoveToEx(hdc, cx + sc(s, 3), cy - sc(s, 5), std::ptr::null_mut());
                crate::ffi::LineTo(hdc, cx - sc(s, 4), cy);
                crate::ffi::LineTo(hdc, cx + sc(s, 3), cy + sc(s, 5));
                crate::ffi::LineTo(hdc, cx + sc(s, 3), cy - sc(s, 5));
            }
            BtnId::Home => {
                let rad = sc(s, 5);
                crate::ffi::Ellipse(hdc, cx - rad, cy - rad, cx + rad, cy + rad);
            }
            BtnId::Recents => {
                let rad = sc(s, 4);
                let cr = sc(s, 3);
                crate::ffi::RoundRect(hdc, cx - rad, cy - rad, cx + rad + 1, cy + rad + 1, cr, cr);
            }
            _ => {}
        }
        SelectObject(hdc, old_b);
        SelectObject(hdc, old_p);
        DeleteObject(pen as HGDIOBJ);
    }
}

fn is_icon_only(id: BtnId) -> bool {
    matches!(
        id,
        BtnId::Pin | BtnId::Hide | BtnId::VolDown | BtnId::VolUp | BtnId::Mute | BtnId::Back | BtnId::Home | BtnId::Recents
    )
}

fn paint(st: &CtrlState, hwnd: HWND) {
    let acc = get_system_accent_palette(BG);
    unsafe {
        let mut ps: PAINTSTRUCT = std::mem::zeroed();
        let hdc_screen = BeginPaint(hwnd, &mut ps);
        let mut rc = RECT::default();
        GetClientRect(hwnd, &mut rc);
        let w = rc.right - rc.left;
        let h = rc.bottom - rc.top;

        let hdc = CreateCompatibleDC(hdc_screen);
        let bmp = CreateCompatibleBitmap(hdc_screen, w, h);
        let old_bmp = SelectObject(hdc, bmp as HGDIOBJ);

        let bg_br = CreateSolidBrush(BG);
        FillRect(hdc, &rc, bg_br);
        DeleteObject(bg_br as HGDIOBJ);

        // Outer hairline border
        let pen = CreatePen(PS_SOLID, 1, BORDER);
        let old_p = SelectObject(hdc, pen as HGDIOBJ);
        let old_b = SelectObject(hdc, crate::ffi::GetStockObject(crate::ffi::NULL_BRUSH));
        crate::ffi::Rectangle(hdc, 0, 0, w, h);
        SelectObject(hdc, old_b);
        SelectObject(hdc, old_p);
        DeleteObject(pen as HGDIOBJ);

        // Title
        draw_text_line(hdc, "controls", st.drag_rect, st.fonts[1], TEXT_MUTED, DT_LEFT);

        // Dividers
        let div_br = CreateSolidBrush(DIVIDER);
        for dy in st.dividers {
            let dr = RECT { left: st.pad, top: dy, right: w - st.pad, bottom: dy + 1 };
            FillRect(hdc, &dr, div_br);
        }
        DeleteObject(div_br as HGDIOBJ);

        // Buttons
        let rad = sc(st.scale, 5);
        for (i, b) in st.btns.iter().enumerate() {
            let is_hov = st.hover == Some(i);
            let is_pre = st.pressed == Some(i);
            match b.kind {
                BtnKind::Icon => {
                    if is_hov || is_pre {
                        draw_rounded_box(hdc, b.rect, sc(st.scale, 3), Some(BTN_HOVER), None);
                    }
                    let fg = if b.id == BtnId::Pin {
                        if st.is_docked { acc.pin_on } else { PIN_OFF }
                    } else if is_hov {
                        rgb(255, 255, 255)
                    } else {
                        TEXT_MUTED
                    };
                    draw_ctrl_icon(hdc, b.id, b.rect, st.scale, fg, b.id == BtnId::Pin && st.is_docked);
                }
                BtnKind::Accent => {
                    let bg = if is_pre { acc.press } else if is_hov { acc.hover } else { acc.base };
                    draw_rounded_box(hdc, b.rect, rad, Some(bg), Some(acc.border));
                    draw_text_line(hdc, b.label, b.rect, st.fonts[b.font_idx], acc.fg, DT_CENTER);
                }
                BtnKind::Danger => {
                    let bg = if is_pre { DNG_PRESS } else if is_hov { DNG_HOVER } else { DNG_BG };
                    draw_rounded_box(hdc, b.rect, rad, Some(bg), Some(DNG_BORDER));
                    draw_text_line(hdc, b.label, b.rect, st.fonts[b.font_idx], DNG_TEXT, DT_CENTER);
                }
                BtnKind::Normal => {
                    let bg = if is_pre { BTN_PRESS } else if is_hov { BTN_HOVER } else { BTN_BG };
                    draw_rounded_box(hdc, b.rect, rad, Some(bg), Some(BTN_BORDER));
                    if is_icon_only(b.id) {
                        draw_ctrl_icon(hdc, b.id, b.rect, st.scale, if is_hov { rgb(255, 255, 255) } else { TEXT_MAIN }, false);
                    } else {
                        draw_text_line(hdc, b.label, b.rect, st.fonts[b.font_idx], TEXT_MAIN, DT_CENTER);
                    }
                }
            }
        }

        BitBlt(hdc_screen, 0, 0, w, h, hdc, 0, 0, SRCCOPY);
        SelectObject(hdc, old_bmp);
        DeleteObject(bmp as HGDIOBJ);
        DeleteDC(hdc);
        EndPaint(hwnd, &ps);
    }
}

unsafe extern "system" fn wnd_proc(hwnd: HWND, msg: UINT, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    let x = (lparam as i16) as i32;
    let y = ((lparam >> 16) as i16) as i32;

    match msg {
        WM_ERASEBKGND => 1,
        WM_PAINT => {
            if let Some(ref st) = CSTATE {
                paint(st, hwnd);
            }
            0
        }
        WM_SETCURSOR => {
            if let Some(ref st) = CSTATE {
                if st.hover.is_some() {
                    SetCursor(LoadCursorW(std::ptr::null_mut(), IDC_HAND as *const u16));
                    return 1;
                }
            }
            SetCursor(LoadCursorW(std::ptr::null_mut(), IDC_ARROW as *const u16));
            1
        }
        WM_MOUSEMOVE => {
            if let Some(ref mut st) = CSTATE {
                let new_hov = st.btns.iter().position(|b| pt_in_rect(&b.rect, x, y));
                if new_hov != st.hover {
                    st.hover = new_hov;
                    InvalidateRect(hwnd, std::ptr::null(), 0);
                }
                if pt_in_rect(&st.drag_rect, x, y) && new_hov.is_none() {
                    SetCursor(LoadCursorW(std::ptr::null_mut(), IDC_SIZEALL as *const u16));
                }
            }
            0
        }
        WM_LBUTTONDOWN => {
            if let Some(ref mut st) = CSTATE {
                if let Some(idx) = st.btns.iter().position(|b| pt_in_rect(&b.rect, x, y)) {
                    st.pressed = Some(idx);
                    InvalidateRect(hwnd, std::ptr::null(), 0);
                } else {
                    if st.is_docked {
                        st.is_docked = false;
                        st.last_top = None;
                        set_topmost_instant(hwnd, std::ptr::null_mut(), true);
                        InvalidateRect(hwnd, std::ptr::null(), 0);
                    }
                    ReleaseCapture();
                    SendMessageW(hwnd, WM_NCLBUTTONDOWN, HTCAPTION as usize, 0);
                }
            }
            0
        }
        WM_LBUTTONUP => {
            let clicked = if let Some(ref mut st) = CSTATE {
                let prev = st.pressed.take();
                let hit = st.btns.iter().position(|b| pt_in_rect(&b.rect, x, y));
                InvalidateRect(hwnd, std::ptr::null(), 0);
                if prev.is_some() && prev == hit {
                    Some(st.btns[prev.unwrap()].id)
                } else {
                    None
                }
            } else {
                None
            };
            if let Some(id) = clicked {
                if let Some(ref mut st) = CSTATE {
                    handle_click(st, id);
                }
            }
            0
        }
        WM_TIMER => {
            if let Some(ref mut st) = CSTATE {
                if wparam == TIMER_TRACK {
                    update_docked_position(st, false);
                } else if wparam == TIMER_EXIT {
                    let h = ensure_target_hwnd(st);
                    if !h.is_null() {
                        st.ever_had_window = true;
                        st.missing_ticks = 0;
                    } else {
                        st.missing_ticks += 1;
                        let limit = if st.ever_had_window { 2 } else { 10 };
                        if st.missing_ticks >= limit {
                            DestroyWindow(hwnd);
                        }
                    }
                }
            }
            0
        }
        WM_DESTROY => {
            KillTimer(hwnd, TIMER_TRACK);
            KillTimer(hwnd, TIMER_EXIT);
            if let Some(ref st) = CSTATE {
                for f in st.fonts {
                    DeleteObject(f as HGDIOBJ);
                }
            }
            PostQuitMessage(0);
            0
        }
        _ => DefWindowProcW(hwnd, msg, wparam, lparam),
    }
}

pub fn run(target_pid: u32, serial: String) {
    let mutex_name = wide("Local\\ScrcpyControlsBar");
    unsafe {
        let mutex = CreateMutexW(std::ptr::null_mut(), 1, mutex_name.as_ptr());
        if mutex.is_null() || GetLastError() == ERROR_ALREADY_EXISTS {
            if !mutex.is_null() {
                CloseHandle(mutex);
            }
            return;
        }

        let hinst = GetModuleHandleW(std::ptr::null());
        let icon = LoadIconW(hinst, 1usize as *const u16);
        let cls = wide("ScrcpyRsControlsClass");
        let wc = WNDCLASSEXW {
            cbSize: std::mem::size_of::<WNDCLASSEXW>() as UINT,
            style: CS_HREDRAW | CS_VREDRAW,
            lpfnWndProc: Some(wnd_proc),
            cbClsExtra: 0,
            cbWndExtra: 0,
            hInstance: hinst,
            hIcon: icon,
            hCursor: LoadCursorW(std::ptr::null_mut(), IDC_ARROW as *const u16),
            hbrBackground: std::ptr::null_mut(),
            lpszMenuName: std::ptr::null(),
            lpszClassName: cls.as_ptr(),
            hIconSm: icon,
        };
        RegisterClassExW(&wc);

        let scale = get_dpi_scale(std::ptr::null_mut());
        let (w, h, drag_rect, dividers, pad, btns) = build_layout(scale);
        let title = wide("scrcpy controls");

        let hwnd = CreateWindowExW(
            WS_EX_TOOLWINDOW | WS_EX_LAYERED,
            cls.as_ptr(),
            title.as_ptr(),
            WS_POPUP,
            -2000, -2000, w, h,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            hinst,
            std::ptr::null_mut(),
        );
        if hwnd.is_null() {
            CloseHandle(mutex);
            return;
        }

        set_window_dark_round(hwnd);
        SetLayeredWindowAttributes(hwnd, 0, 255, LWA_ALPHA);

        let fonts = [
            make_font(scale, 8.5, FW_NORMAL),
            make_font(scale, 8.25, FW_BOLD),
            make_font(scale, 7.5, FW_NORMAL),
            make_font(scale, 10.5, FW_NORMAL),
        ];

        let mut st = CtrlState {
            hwnd,
            scale,
            w,
            fonts,
            drag_rect,
            dividers,
            pad,
            btns,
            hover: None,
            pressed: None,
            target_pid,
            target_hwnd: std::ptr::null_mut(),
            serial,
            is_docked: true,
            is_moving: false,
            last_rect_key: [0; 4],
            has_rect: false,
            last_move: Instant::now(),
            last_top: None,
            visible_alpha: true,
            ever_had_window: false,
            missing_ticks: 0,
        };
        update_docked_position(&mut st, true);
        CSTATE = Some(st);

        ShowWindow(hwnd, SW_SHOW);
        SetTimer(hwnd, TIMER_TRACK, 45, std::ptr::null_mut());
        SetTimer(hwnd, TIMER_EXIT, 300, std::ptr::null_mut());

        let mut msg: MSG = std::mem::zeroed();
        while GetMessageW(&mut msg, std::ptr::null_mut(), 0, 0) > 0 {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }

        CSTATE = None;
        CloseHandle(mutex);
    }
}
