use crate::adb::{get_authorized_devices, get_device_max_size, get_device_model};
use crate::ffi::{
    draw_checkmark, draw_chevron_down, draw_dot, draw_rounded_box, draw_text_line, force_foreground,
    get_dpi_scale, make_font, pick_folder, pt_in_rect, rgb, set_window_dark_round, wide,
    AdjustWindowRectEx, BeginPaint, BitBlt, CloseHandle, CreateCompatibleBitmap,
    CreateCompatibleDC, CreateMutexW, CreateSolidBrush, CreateWindowExW, DefWindowProcW, DeleteDC,
    DeleteObject, DestroyWindow, DispatchMessageW, EndPaint, FillRect, FindWindowExW,
    GetClientRect, GetKeyState, GetLastError, GetMessageW, GetModuleHandleW, GetSystemMetrics,
    InvalidateRect, KillTimer, LoadCursorW, LoadIconW, PostMessageW, PostQuitMessage,
    RegisterClassExW, SelectObject, SetCursor, SetTimer, ShowWindow, TranslateMessage, COLORREF,
    CS_HREDRAW, CS_VREDRAW, DT_CENTER, DT_LEFT, DT_RIGHT, ERROR_ALREADY_EXISTS, FW_MEDIUM,
    FW_NORMAL, FW_SEMIBOLD, HFONT, HGDIOBJ, HWND, IDC_ARROW, IDC_HAND, LPARAM, LRESULT, MSG,
    PAINTSTRUCT, RECT, SM_CXSCREEN, SM_CYSCREEN, SRCCOPY, SW_SHOW, UINT, VK_CONTROL, VK_ESCAPE,
    VK_LWIN, VK_MENU, VK_RETURN, VK_RWIN, VK_SHIFT, WM_APP, WM_DESTROY, WM_ERASEBKGND, WM_KEYDOWN,
    WM_LBUTTONDOWN, WM_LBUTTONUP, WM_MOUSEMOVE, WM_PAINT, WM_RBUTTONUP, WM_SETCURSOR,
    WM_SYSKEYDOWN, WM_TIMER, WNDCLASSEXW, WPARAM, WS_CAPTION, WS_SYSMENU,
};
use crate::launcher::{launch_scrcpy, Mode};
use crate::settings::Settings;

// Calm matte dark palette (no glow, no gradients)
const BG_WIN: COLORREF = rgb(22, 22, 25);
const BG_CARD: COLORREF = rgb(30, 30, 34);
const BORDER_CARD: COLORREF = rgb(44, 44, 50);

const TEXT_MAIN: COLORREF = rgb(240, 240, 244);
const TEXT_SUB: COLORREF = rgb(146, 146, 158);
const TEXT_MUTED: COLORREF = rgb(110, 110, 122);
const TEXT_CHECK: COLORREF = rgb(218, 218, 226);
const TEXT_ACCENT: COLORREF = rgb(134, 182, 255);
const TEXT_DANGER: COLORREF = rgb(232, 134, 140);

const DOT_ONLINE: COLORREF = rgb(68, 198, 126);
const DOT_OFFLINE: COLORREF = rgb(110, 110, 122);

const PRI_BG: COLORREF = rgb(46, 108, 224);
const PRI_HOVER: COLORREF = rgb(60, 124, 242);
const PRI_PRESS: COLORREF = rgb(38, 92, 196);
const PRI_BORDER: COLORREF = rgb(70, 132, 245);

const BTN_BG: COLORREF = rgb(38, 38, 44);
const BTN_HOVER: COLORREF = rgb(49, 49, 57);
const BTN_PRESS: COLORREF = rgb(32, 32, 37);
const BTN_BORDER: COLORREF = rgb(54, 54, 62);

const INPUT_BG: COLORREF = rgb(36, 36, 42);
const INPUT_HOVER: COLORREF = rgb(45, 45, 53);
const INPUT_BORDER: COLORREF = rgb(52, 52, 60);

const CHK_BG: COLORREF = rgb(36, 36, 42);
const CHK_BORDER: COLORREF = rgb(72, 72, 82);
const CHK_BORDER_HOV: COLORREF = rgb(104, 104, 118);

const POP_BG: COLORREF = rgb(36, 36, 42);
const POP_BORDER: COLORREF = rgb(68, 68, 78);
const POP_ROW_HOVER: COLORREF = rgb(52, 38, 42);

const ACC_SOFT_BG: COLORREF = rgb(32, 48, 76);
const DNG_SOFT_BG: COLORREF = rgb(50, 34, 38);
const DNG_SOFT_HOV: COLORREF = rgb(68, 42, 48);
const DNG_BORDER: COLORREF = rgb(112, 64, 70);

const WM_HOTKEY_PAUSE: UINT = WM_APP + 1;
const TIMER_DEVICE: usize = 1;

const OPTS_FPS: &[&str] = &["60", "90", "120", "30", "Default"];
const OPTS_BR: &[&str] = &["20M", "24M", "16M", "12M", "8M", "4M", "Default"];
const OPTS_CODEC: &[&str] = &["h264", "h265", "av1"];
const OPTS_ORIENT: &[&str] = &["0", "90", "180", "270", "Default"];
const OPTS_AUDIO: &[&str] = &["device", "mic"];

#[derive(Copy, Clone, PartialEq, Eq)]
enum ItemId {
    BtnBoth,
    BtnVideo,
    BtnAudio,
    BtnNone,
    OptSize,
    OptFps,
    OptBr,
    OptCodec,
    OptOrient,
    OptAudio,
    ChkScreenOff,
    ChkStayAwake,
    ChkTouches,
    ChkTop,
    ChkFull,
    ChkNoCtrl,
    ChkCtrlBar,
    BtnWlSelect,
    BtnWlToggle,
    BtnHotkey,
    BtnScrcpyDir,
    ChkRecord,
    ChkRemember,
}

struct HitItem {
    id: ItemId,
    rect: RECT,
}

struct PopupState {
    hwnd: HWND,
    scale: f32,
    fonts: [HFONT; 4], // 0: normal, 1: title bold, 2: btn semibold, 3: small label
    serial: String,
    model: String,
    size_choices: Vec<String>,
    settings: Settings,
    items: Vec<HitItem>,
    label_rects: Vec<(&'static str, RECT)>,
    card_stream: RECT,
    card_auto: RECT,
    header_dot_cx: i32,
    header_dot_cy: i32,
    header_model: RECT,
    header_serial: RECT,
    wl_label_rect: RECT,
    hk_label_rect: RECT,
    dir_label_rect: RECT,
    wl_btn_rect: RECT,
    hover: Option<usize>,
    pressed: Option<usize>,
    wl_menu_open: bool,
    wl_menu_hover: Option<usize>,
    opt_menu: Option<ItemId>,
    opt_menu_hover: Option<usize>,
    recording_hotkey: bool,
    had_device: bool,
    chosen: Option<Mode>,
}

static mut PSTATE: Option<PopupState> = None;

fn sc(scale: f32, v: i32) -> i32 {
    (v as f32 * scale).round() as i32
}

fn cycle_opt(current: &mut String, opts: &[&str], forward: bool) {
    let idx = opts.iter().position(|&o| o == current.as_str()).unwrap_or(0);
    let next = if forward {
        (idx + 1) % opts.len()
    } else {
        (idx + opts.len() - 1) % opts.len()
    };
    *current = opts[next].to_string();
}

fn cycle_opt_owned(current: &mut String, opts: &[String], forward: bool) {
    let idx = opts.iter().position(|o| o == current).unwrap_or(0);
    let next = if forward {
        (idx + 1) % opts.len()
    } else {
        (idx + opts.len() - 1) % opts.len()
    };
    *current = opts[next].clone();
}

fn set_watcher_hotkey_paused(paused: bool) {
    let cls = wide("ScrcpyRsWatcherClass");
    unsafe {
        let watcher = FindWindowExW(std::ptr::null_mut(), std::ptr::null_mut(), cls.as_ptr(), std::ptr::null());
        if !watcher.is_null() {
            PostMessageW(watcher, WM_HOTKEY_PAUSE, if paused { 1 } else { 0 }, 0);
        }
    }
}

struct Layout {
    w: i32,
    h: i32,
    dot_cx: i32,
    dot_cy: i32,
    header_model: RECT,
    header_serial: RECT,
    card_stream: RECT,
    card_auto: RECT,
    wl_label: RECT,
    hk_label: RECT,
    dir_label: RECT,
    wl_btn: RECT,
    labels: Vec<(&'static str, RECT)>,
    items: Vec<HitItem>,
}

fn build_layout(scale: f32) -> Layout {
    let pad = sc(scale, 18);
    let inner_w = sc(scale, 392);
    let w = inner_w + pad * 2;
    let mut y = sc(scale, 15);

    // Header
    let dot_r = sc(scale, 4);
    let dot_cx = pad + dot_r;
    let dot_cy = y + sc(scale, 12);
    let header_model = RECT { left: pad + sc(scale, 14), top: y, right: pad + sc(scale, 230), bottom: y + sc(scale, 24) };
    let header_serial = RECT { left: pad + sc(scale, 230), top: y, right: pad + inner_w, bottom: y + sc(scale, 24) };
    y += sc(scale, 34);

    let mut items = Vec::new();
    let btn_gap = sc(scale, 8);
    let btn_w = (inner_w - btn_gap) / 2;
    let btn_h = sc(scale, 40);
    items.push(HitItem { id: ItemId::BtnBoth, rect: RECT { left: pad, top: y, right: pad + btn_w, bottom: y + btn_h } });
    items.push(HitItem { id: ItemId::BtnVideo, rect: RECT { left: pad + btn_w + btn_gap, top: y, right: pad + inner_w, bottom: y + btn_h } });
    y += btn_h + btn_gap;
    items.push(HitItem { id: ItemId::BtnAudio, rect: RECT { left: pad, top: y, right: pad + btn_w, bottom: y + btn_h } });
    items.push(HitItem { id: ItemId::BtnNone, rect: RECT { left: pad + btn_w + btn_gap, top: y, right: pad + inner_w, bottom: y + btn_h } });
    y += btn_h + sc(scale, 14);

    // Card 1: Stream settings + toggles
    let card_pad = sc(scale, 14);
    let c_left = pad + card_pad;
    let c_w = inner_w - card_pad * 2;
    let stream_top = y;
    y += card_pad;

    let mut labels = Vec::new();
    let col_gap = sc(scale, 10);
    let col_w = (c_w - col_gap * 2) / 3;
    let lbl_h = sc(scale, 15);
    let cmb_h = sc(scale, 28);

    let row1: [(&str, ItemId); 3] = [("Resolution", ItemId::OptSize), ("FPS", ItemId::OptFps), ("Bitrate", ItemId::OptBr)];
    for (ci, (lbl, id)) in row1.iter().enumerate() {
        let cx = c_left + ci as i32 * (col_w + col_gap);
        labels.push((*lbl, RECT { left: cx, top: y, right: cx + col_w, bottom: y + lbl_h }));
        items.push(HitItem { id: *id, rect: RECT { left: cx, top: y + lbl_h + sc(scale, 3), right: cx + col_w, bottom: y + lbl_h + sc(scale, 3) + cmb_h } });
    }
    y += lbl_h + sc(scale, 3) + cmb_h + sc(scale, 10);

    let row2: [(&str, ItemId); 3] = [("Codec", ItemId::OptCodec), ("Orientation", ItemId::OptOrient), ("Audio", ItemId::OptAudio)];
    for (ci, (lbl, id)) in row2.iter().enumerate() {
        let cx = c_left + ci as i32 * (col_w + col_gap);
        labels.push((*lbl, RECT { left: cx, top: y, right: cx + col_w, bottom: y + lbl_h }));
        items.push(HitItem { id: *id, rect: RECT { left: cx, top: y + lbl_h + sc(scale, 3), right: cx + col_w, bottom: y + lbl_h + sc(scale, 3) + cmb_h } });
    }
    y += lbl_h + sc(scale, 3) + cmb_h + sc(scale, 12);

    let chk_h = sc(scale, 23);
    let chk_half = (c_w - sc(scale, 10)) / 2;
    let left_col = [ItemId::ChkScreenOff, ItemId::ChkTouches, ItemId::ChkFull, ItemId::ChkCtrlBar];
    let right_col = [ItemId::ChkStayAwake, ItemId::ChkTop, ItemId::ChkNoCtrl];
    for (ri, id) in left_col.iter().enumerate() {
        let cy = y + ri as i32 * chk_h;
        items.push(HitItem { id: *id, rect: RECT { left: c_left, top: cy, right: c_left + chk_half, bottom: cy + chk_h } });
    }
    for (ri, id) in right_col.iter().enumerate() {
        let cy = y + ri as i32 * chk_h;
        items.push(HitItem { id: *id, rect: RECT { left: c_left + chk_half + sc(scale, 10), top: cy, right: c_left + c_w, bottom: cy + chk_h } });
    }
    y += chk_h * 4 + sc(scale, 10);
    let card_stream = RECT { left: pad, top: stream_top, right: pad + inner_w, bottom: y };
    y += sc(scale, 10);

    // Card 2: Automation (Whitelist + Shortcut)
    let auto_top = y;
    y += sc(scale, 11);

    let row_h = sc(scale, 27);
    let ctrl_w = sc(scale, 162);
    let plus_w = sc(scale, 28);
    let plus_gap = sc(scale, 5);
    let sel_w = ctrl_w - plus_w - plus_gap;
    let c_right = c_left + c_w;

    let wl_label = RECT { left: c_left, top: y, right: c_right - ctrl_w - sc(scale, 8), bottom: y + row_h };
    let wl_btn = RECT { left: c_right - ctrl_w, top: y, right: c_right - ctrl_w + sel_w, bottom: y + row_h };
    items.push(HitItem { id: ItemId::BtnWlSelect, rect: wl_btn });
    items.push(HitItem { id: ItemId::BtnWlToggle, rect: RECT { left: c_right - plus_w, top: y, right: c_right, bottom: y + row_h } });
    y += row_h + sc(scale, 8);

    let hk_label = RECT { left: c_left, top: y, right: c_right - ctrl_w - sc(scale, 8), bottom: y + row_h };
    items.push(HitItem { id: ItemId::BtnHotkey, rect: RECT { left: c_right - ctrl_w, top: y, right: c_right, bottom: y + row_h } });
    y += row_h + sc(scale, 8);

    let dir_label = RECT { left: c_left, top: y, right: c_right - ctrl_w - sc(scale, 8), bottom: y + row_h };
    items.push(HitItem { id: ItemId::BtnScrcpyDir, rect: RECT { left: c_right - ctrl_w, top: y, right: c_right, bottom: y + row_h } });
    y += row_h + sc(scale, 11);
    let card_auto = RECT { left: pad, top: auto_top, right: pad + inner_w, bottom: y };
    y += sc(scale, 10);

    // Footer toggles
    items.push(HitItem { id: ItemId::ChkRecord, rect: RECT { left: pad + sc(scale, 2), top: y, right: pad + sc(scale, 140), bottom: y + chk_h } });
    items.push(HitItem { id: ItemId::ChkRemember, rect: RECT { left: pad + inner_w - sc(scale, 146), top: y, right: pad + inner_w, bottom: y + chk_h } });
    y += chk_h + sc(scale, 12);

    Layout {
        w,
        h: y,
        dot_cx,
        dot_cy,
        header_model,
        header_serial,
        card_stream,
        card_auto,
        wl_label,
        hk_label,
        dir_label,
        wl_btn,
        labels,
        items,
    }
}

fn wl_popover_rect(st: &PopupState) -> RECT {
    let row_h = sc(st.scale, 28);
    let pad_y = sc(st.scale, 4);
    let rows = st.settings.allowed_devices.len().max(1) as i32;
    let total_h = rows * row_h + pad_y * 2;
    let pop_w = (st.wl_btn_rect.right - st.wl_btn_rect.left).max(sc(st.scale, 174));
    let right = st.wl_btn_rect.right;
    let left = right - pop_w;
    let bottom = st.wl_btn_rect.top - sc(st.scale, 5);
    let top = bottom - total_h;
    RECT { left, top, right, bottom }
}

fn wl_popover_row_rect(st: &PopupState, pop: RECT, idx: usize) -> RECT {
    let row_h = sc(st.scale, 28);
    let pad_y = sc(st.scale, 4);
    let pad_x = sc(st.scale, 4);
    let top = pop.top + pad_y + idx as i32 * row_h;
    RECT { left: pop.left + pad_x, top, right: pop.right - pad_x, bottom: top + row_h }
}

fn opt_choices_for(st: &PopupState, id: ItemId) -> Vec<String> {
    match id {
        ItemId::OptSize => st.size_choices.clone(),
        ItemId::OptFps => OPTS_FPS.iter().map(|s| s.to_string()).collect(),
        ItemId::OptBr => OPTS_BR.iter().map(|s| s.to_string()).collect(),
        ItemId::OptCodec => OPTS_CODEC.iter().map(|s| s.to_string()).collect(),
        ItemId::OptOrient => OPTS_ORIENT.iter().map(|s| s.to_string()).collect(),
        ItemId::OptAudio => OPTS_AUDIO.iter().map(|s| s.to_string()).collect(),
        _ => Vec::new(),
    }
}

fn opt_current_value<'a>(st: &'a PopupState, id: ItemId) -> &'a str {
    match id {
        ItemId::OptSize => st.settings.max_size.as_str(),
        ItemId::OptFps => st.settings.max_fps.as_str(),
        ItemId::OptBr => st.settings.bit_rate.as_str(),
        ItemId::OptCodec => st.settings.video_codec.as_str(),
        ItemId::OptOrient => st.settings.orientation.as_str(),
        ItemId::OptAudio => {
            if st.settings.audio_source == "output" {
                "device"
            } else {
                st.settings.audio_source.as_str()
            }
        }
        _ => "",
    }
}

fn opt_set_value(st: &mut PopupState, id: ItemId, val: String) {
    match id {
        ItemId::OptSize => st.settings.max_size = val,
        ItemId::OptFps => st.settings.max_fps = val,
        ItemId::OptBr => st.settings.bit_rate = val,
        ItemId::OptCodec => st.settings.video_codec = val,
        ItemId::OptOrient => st.settings.orientation = val,
        ItemId::OptAudio => st.settings.audio_source = val,
        _ => {}
    }
}

fn round_even(v: u32) -> u32 {
    let r = (v + 1) & !1;
    r.max(2)
}

fn format_res_label(st: &PopupState, val: &str) -> String {
    if let Some(idx) = st.size_choices.iter().position(|c| c == val) {
        let tag = match idx {
            0 => "1/1",
            1 => "3/4",
            2 => "2/3",
            3 => "1/2",
            4 => "1/3",
            _ => "",
        };
        if !tag.is_empty() && val != "Default" {
            return format!("{}  ({})", val, tag);
        }
    }
    val.to_string()
}

fn opt_popover_rect(st: &PopupState, id: ItemId, count: usize) -> RECT {
    let anchor = st.items.iter().find(|it| it.id == id).map(|it| it.rect).unwrap_or_default();
    let row_h = sc(st.scale, 25);
    let pad_y = sc(st.scale, 4);
    let total_h = (count.max(1) as i32) * row_h + pad_y * 2;
    let top = anchor.bottom + sc(st.scale, 3);
    let extra = if id == ItemId::OptSize { sc(st.scale, 18) } else { 0 };
    RECT { left: anchor.left, top, right: anchor.right + extra, bottom: top + total_h }
}

fn opt_popover_row_rect(st: &PopupState, pop: RECT, idx: usize) -> RECT {
    let row_h = sc(st.scale, 25);
    let pad_y = sc(st.scale, 4);
    let pad_x = sc(st.scale, 4);
    let top = pop.top + pad_y + idx as i32 * row_h;
    RECT { left: pop.left + pad_x, top, right: pop.right - pad_x, bottom: top + row_h }
}

fn draw_checkbox(hdc: crate::ffi::HDC, r: RECT, scale: f32, font: HFONT, text: &str, checked: bool, text_color: COLORREF, hover: bool) {
    let box_sz = sc(scale, 15);
    let by = r.top + (r.bottom - r.top - box_sz) / 2;
    let br = RECT { left: r.left, top: by, right: r.left + box_sz, bottom: by + box_sz };
    let fill = if checked { PRI_BG } else { CHK_BG };
    let border = if checked { PRI_BORDER } else if hover { CHK_BORDER_HOV } else { CHK_BORDER };
    draw_rounded_box(hdc, br, sc(scale, 4), Some(fill), Some(border));
    if checked {
        let thick = if scale >= 1.25 { 2 } else { 1 };
        draw_checkmark(hdc, br, rgb(255, 255, 255), thick);
    }
    let tr = RECT { left: br.right + sc(scale, 8), top: r.top, right: r.right, bottom: r.bottom };
    draw_text_line(hdc, text, tr, font, text_color, DT_LEFT);
}

fn paint(st: &PopupState, hwnd: HWND) {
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

        // Background
        let bg_br = CreateSolidBrush(BG_WIN);
        FillRect(hdc, &rc, bg_br);
        DeleteObject(bg_br as HGDIOBJ);

        // Subtle cards
        let card_r = sc(st.scale, 8);
        draw_rounded_box(hdc, st.card_stream, card_r, Some(BG_CARD), Some(BORDER_CARD));
        draw_rounded_box(hdc, st.card_auto, card_r, Some(BG_CARD), Some(BORDER_CARD));

        // Header + online status dot
        let dot_clr = if st.serial.is_empty() { DOT_OFFLINE } else { DOT_ONLINE };
        draw_dot(hdc, st.header_dot_cx, st.header_dot_cy, sc(st.scale, 4), dot_clr);
        draw_text_line(hdc, &st.model, st.header_model, st.fonts[1], TEXT_MAIN, DT_LEFT);
        if !st.serial.is_empty() {
            draw_text_line(hdc, &st.serial, st.header_serial, st.fonts[3], TEXT_MUTED, DT_RIGHT);
        }

        // Labels
        for (lbl, r) in &st.label_rects {
            draw_text_line(hdc, lbl, *r, st.fonts[3], TEXT_SUB, DT_LEFT);
        }
        let auto_lbl = if st.settings.allowed_devices.is_empty() {
            "Auto-open (off)".to_string()
        } else {
            format!("Auto-open ({} saved)", st.settings.allowed_devices.len())
        };
        draw_text_line(hdc, &auto_lbl, st.wl_label_rect, st.fonts[3], TEXT_SUB, DT_LEFT);
        draw_text_line(hdc, "Shortcut", st.hk_label_rect, st.fonts[3], TEXT_SUB, DT_LEFT);
        draw_text_line(hdc, "scrcpy folder", st.dir_label_rect, st.fonts[3], TEXT_SUB, DT_LEFT);

        let rad = sc(st.scale, 7);
        let rad_sm = sc(st.scale, 5);
        let any_menu_open = st.wl_menu_open || st.opt_menu.is_some();
        for (i, item) in st.items.iter().enumerate() {
            let hov = !any_menu_open && st.hover == Some(i);
            let pre = !any_menu_open && st.pressed == Some(i);
            match item.id {
                ItemId::BtnBoth => {
                    let bg = if pre { PRI_PRESS } else if hov { PRI_HOVER } else { PRI_BG };
                    draw_rounded_box(hdc, item.rect, rad, Some(bg), Some(PRI_BORDER));
                    draw_text_line(hdc, "Video + Audio", item.rect, st.fonts[2], rgb(255, 255, 255), DT_CENTER);
                }
                ItemId::BtnVideo => {
                    let bg = if pre { BTN_PRESS } else if hov { BTN_HOVER } else { BTN_BG };
                    draw_rounded_box(hdc, item.rect, rad, Some(bg), Some(BTN_BORDER));
                    draw_text_line(hdc, "Video only", item.rect, st.fonts[2], TEXT_MAIN, DT_CENTER);
                }
                ItemId::BtnAudio => {
                    let bg = if pre { BTN_PRESS } else if hov { BTN_HOVER } else { BTN_BG };
                    draw_rounded_box(hdc, item.rect, rad, Some(bg), Some(BTN_BORDER));
                    draw_text_line(hdc, "Audio only", item.rect, st.fonts[2], TEXT_MAIN, DT_CENTER);
                }
                ItemId::BtnNone => {
                    let bg = if pre || hov { Some(BTN_BG) } else { None };
                    draw_rounded_box(hdc, item.rect, rad, bg, Some(BORDER_CARD));
                    draw_text_line(hdc, "Do nothing", item.rect, st.fonts[0], if hov { TEXT_MAIN } else { TEXT_SUB }, DT_CENTER);
                }
                ItemId::OptSize | ItemId::OptFps | ItemId::OptBr | ItemId::OptCodec | ItemId::OptOrient | ItemId::OptAudio => {
                    let val = match item.id {
                        ItemId::OptSize => st.settings.max_size.as_str(),
                        ItemId::OptFps => st.settings.max_fps.as_str(),
                        ItemId::OptBr => st.settings.bit_rate.as_str(),
                        ItemId::OptCodec => st.settings.video_codec.as_str(),
                        ItemId::OptOrient => st.settings.orientation.as_str(),
                        ItemId::OptAudio => {
                            if st.settings.audio_source == "output" {
                                "device"
                            } else {
                                st.settings.audio_source.as_str()
                            }
                        }
                        _ => "",
                    };
                    let is_open = st.opt_menu == Some(item.id);
                    let bg = if pre { BTN_PRESS } else if is_open || hov { INPUT_HOVER } else { INPUT_BG };
                    let bd = if is_open { PRI_BORDER } else { INPUT_BORDER };
                    draw_rounded_box(hdc, item.rect, rad_sm, Some(bg), Some(bd));
                    let tr = RECT { left: item.rect.left + sc(st.scale, 10), top: item.rect.top, right: item.rect.right - sc(st.scale, 20), bottom: item.rect.bottom };
                    draw_text_line(hdc, val, tr, st.fonts[0], TEXT_MAIN, DT_LEFT);
                    let cx = item.rect.right - sc(st.scale, 12);
                    let cy = (item.rect.top + item.rect.bottom) / 2;
                    draw_chevron_down(hdc, cx, cy, sc(st.scale, 3), TEXT_MUTED);
                }
                ItemId::BtnWlSelect => {
                    let active = st.wl_menu_open;
                    let bg = if active || hov { INPUT_HOVER } else { INPUT_BG };
                    let bd = if active { PRI_BORDER } else { INPUT_BORDER };
                    draw_rounded_box(hdc, item.rect, rad_sm, Some(bg), Some(bd));
                    let count = st.settings.allowed_devices.len();
                    let label_owned = if count == 0 {
                        "Empty".to_string()
                    } else if count == 1 {
                        st.settings.allowed_devices[0].clone()
                    } else {
                        format!("{} saved", count)
                    };
                    let fg = if count == 0 { TEXT_MUTED } else { TEXT_MAIN };
                    let tr = RECT { left: item.rect.left + sc(st.scale, 9), top: item.rect.top, right: item.rect.right - sc(st.scale, 20), bottom: item.rect.bottom };
                    draw_text_line(hdc, &label_owned, tr, st.fonts[3], fg, DT_LEFT);
                    let cx = item.rect.right - sc(st.scale, 11);
                    let cy = (item.rect.top + item.rect.bottom) / 2;
                    draw_chevron_down(hdc, cx, cy, sc(st.scale, 3), TEXT_MUTED);
                }
                ItemId::BtnWlToggle => {
                    let is_wl = !st.serial.is_empty() && st.settings.allowed_devices.iter().any(|d| d == &st.serial);
                    let bg = if is_wl {
                        if pre { DNG_SOFT_BG } else if hov { DNG_SOFT_HOV } else { DNG_SOFT_BG }
                    } else if pre {
                        PRI_PRESS
                    } else if hov {
                        PRI_HOVER
                    } else {
                        ACC_SOFT_BG
                    };
                    let bd = if is_wl { DNG_BORDER } else { PRI_BORDER };
                    let fg = if is_wl { TEXT_DANGER } else { TEXT_ACCENT };
                    draw_rounded_box(hdc, item.rect, rad_sm, Some(bg), Some(bd));
                    draw_text_line(hdc, if is_wl { "−" } else { "+" }, item.rect, st.fonts[2], fg, DT_CENTER);
                }
                ItemId::BtnHotkey => {
                    let bg = if st.recording_hotkey { ACC_SOFT_BG } else if pre { BTN_PRESS } else if hov { INPUT_HOVER } else { INPUT_BG };
                    let bd = if st.recording_hotkey { PRI_BORDER } else { INPUT_BORDER };
                    draw_rounded_box(hdc, item.rect, rad_sm, Some(bg), Some(bd));
                    let txt = if st.recording_hotkey { "Press keys..." } else { st.settings.hotkey.as_str() };
                    let fg = if st.recording_hotkey { TEXT_ACCENT } else { TEXT_MAIN };
                    draw_text_line(hdc, txt, item.rect, st.fonts[3], fg, DT_CENTER);
                }
                ItemId::BtnScrcpyDir => {
                    let bg = if pre { BTN_PRESS } else if hov { INPUT_HOVER } else { INPUT_BG };
                    draw_rounded_box(hdc, item.rect, rad_sm, Some(bg), Some(INPUT_BORDER));
                    let display_owned = if st.settings.scrcpy_dir.is_empty() {
                        "Auto".to_string()
                    } else {
                        let p = std::path::Path::new(&st.settings.scrcpy_dir);
                        let name = p.file_name().and_then(|n| n.to_str()).unwrap_or("");
                        let parent = p.parent().and_then(|par| par.file_name()).and_then(|n| n.to_str()).unwrap_or("");
                        if !parent.is_empty() && !name.is_empty() {
                            format!("{}\\{}", parent, name)
                        } else if !name.is_empty() {
                            name.to_string()
                        } else {
                            st.settings.scrcpy_dir.clone()
                        }
                    };
                    let fg = if st.settings.scrcpy_dir.is_empty() { TEXT_MUTED } else { TEXT_MAIN };
                    let tr = RECT { left: item.rect.left + sc(st.scale, 8), top: item.rect.top, right: item.rect.right - sc(st.scale, 8), bottom: item.rect.bottom };
                    draw_text_line(hdc, &display_owned, tr, st.fonts[3], fg, DT_CENTER);
                }
                ItemId::ChkScreenOff => draw_checkbox(hdc, item.rect, st.scale, st.fonts[0], "Turn screen off", st.settings.turn_screen_off, TEXT_CHECK, hov),
                ItemId::ChkStayAwake => draw_checkbox(hdc, item.rect, st.scale, st.fonts[0], "Stay awake", st.settings.stay_awake, TEXT_CHECK, hov),
                ItemId::ChkTouches => draw_checkbox(hdc, item.rect, st.scale, st.fonts[0], "Show touches", st.settings.show_touches, TEXT_CHECK, hov),
                ItemId::ChkTop => draw_checkbox(hdc, item.rect, st.scale, st.fonts[0], "Always on top", st.settings.always_on_top, TEXT_CHECK, hov),
                ItemId::ChkFull => draw_checkbox(hdc, item.rect, st.scale, st.fonts[0], "Fullscreen", st.settings.fullscreen, TEXT_CHECK, hov),
                ItemId::ChkNoCtrl => draw_checkbox(hdc, item.rect, st.scale, st.fonts[0], "View only", st.settings.no_control, TEXT_CHECK, hov),
                ItemId::ChkCtrlBar => draw_checkbox(hdc, item.rect, st.scale, st.fonts[0], "Control bar", st.settings.show_control_bar, TEXT_CHECK, hov),
                ItemId::ChkRecord => draw_checkbox(hdc, item.rect, st.scale, st.fonts[3], "Record MP4", st.settings.record_mp4, TEXT_SUB, hov),
                ItemId::ChkRemember => draw_checkbox(hdc, item.rect, st.scale, st.fonts[3], "Remember settings", st.settings.remember_settings, TEXT_SUB, hov),
            }
        }

        // Custom dark in-window popover for the whitelist dropdown (no white Win32 menu!)
        if st.wl_menu_open {
            let pop = wl_popover_rect(st);
            draw_rounded_box(hdc, pop, sc(st.scale, 6), Some(POP_BG), Some(POP_BORDER));
            if st.settings.allowed_devices.is_empty() {
                let r = wl_popover_row_rect(st, pop, 0);
                draw_text_line(hdc, "No whitelisted devices", r, st.fonts[3], TEXT_MUTED, DT_CENTER);
            } else {
                for (idx, dev) in st.settings.allowed_devices.iter().enumerate() {
                    let row = wl_popover_row_rect(st, pop, idx);
                    let r_hov = st.wl_menu_hover == Some(idx);
                    if r_hov {
                        draw_rounded_box(hdc, row, sc(st.scale, 4), Some(POP_ROW_HOVER), None);
                    }
                    let txt_r = RECT { left: row.left + sc(st.scale, 8), top: row.top, right: row.right - sc(st.scale, 26), bottom: row.bottom };
                    let x_r = RECT { left: row.right - sc(st.scale, 24), top: row.top, right: row.right - sc(st.scale, 4), bottom: row.bottom };
                    draw_text_line(hdc, dev, txt_r, st.fonts[3], if r_hov { TEXT_MAIN } else { TEXT_CHECK }, DT_LEFT);
                    draw_text_line(hdc, "×", x_r, st.fonts[0], if r_hov { TEXT_DANGER } else { TEXT_MUTED }, DT_CENTER);
                }
            }
        }

        // Custom dark in-window dropdown popover for stream settings
        if let Some(opt_id) = st.opt_menu {
            let choices = opt_choices_for(st, opt_id);
            let current = opt_current_value(st, opt_id);
            let pop = opt_popover_rect(st, opt_id, choices.len());
            draw_rounded_box(hdc, pop, sc(st.scale, 6), Some(POP_BG), Some(POP_BORDER));
            for (idx, val) in choices.iter().enumerate() {
                let row = opt_popover_row_rect(st, pop, idx);
                let is_sel = val == current;
                let r_hov = st.opt_menu_hover == Some(idx);
                if r_hov {
                    draw_rounded_box(hdc, row, sc(st.scale, 4), Some(BTN_HOVER), None);
                } else if is_sel {
                    draw_rounded_box(hdc, row, sc(st.scale, 4), Some(ACC_SOFT_BG), None);
                }
                let txt_r = RECT { left: row.left + sc(st.scale, 8), top: row.top, right: row.right - sc(st.scale, 8), bottom: row.bottom };
                let fg = if is_sel { TEXT_ACCENT } else if r_hov { TEXT_MAIN } else { TEXT_CHECK };
                let display = if opt_id == ItemId::OptSize {
                    format_res_label(st, val)
                } else {
                    val.clone()
                };
                draw_text_line(hdc, &display, txt_r, st.fonts[0], fg, DT_LEFT);
            }
        }

        BitBlt(hdc_screen, 0, 0, w, h, hdc, 0, 0, SRCCOPY);
        SelectObject(hdc, old_bmp);
        DeleteObject(bmp as HGDIOBJ);
        DeleteDC(hdc);
        EndPaint(hwnd, &ps);
    }
}

fn handle_hotkey_record(st: &mut PopupState, vk: i32) {
    if matches!(vk, VK_CONTROL | VK_MENU | VK_SHIFT | VK_LWIN | VK_RWIN | 0xA0..=0xA5) {
        return;
    }
    if vk == VK_ESCAPE {
        st.recording_hotkey = false;
        set_watcher_hotkey_paused(false);
        unsafe { InvalidateRect(st.hwnd, std::ptr::null(), 0); }
        return;
    }

    let key_name = if (0x41..=0x5A).contains(&vk) || (0x30..=0x39).contains(&vk) {
        (vk as u8 as char).to_string()
    } else if (0x70..=0x7B).contains(&vk) {
        format!("F{}", vk - 0x6F)
    } else {
        return;
    };

    let mut parts = Vec::new();
    unsafe {
        if (GetKeyState(VK_CONTROL) as u16 & 0x8000) != 0 { parts.push("Ctrl".to_string()); }
        if (GetKeyState(VK_MENU) as u16 & 0x8000) != 0 { parts.push("Alt".to_string()); }
        if (GetKeyState(VK_SHIFT) as u16 & 0x8000) != 0 { parts.push("Shift".to_string()); }
        if ((GetKeyState(VK_LWIN) as u16 & 0x8000) != 0) || ((GetKeyState(VK_RWIN) as u16 & 0x8000) != 0) {
            parts.push("Win".to_string());
        }
    }
    parts.push(key_name);

    st.settings.hotkey = parts.join("+");
    st.settings.save_live_fields();
    st.recording_hotkey = false;
    set_watcher_hotkey_paused(false);
    unsafe { InvalidateRect(st.hwnd, std::ptr::null(), 0); }
}

fn handle_item_click(st: &mut PopupState, id: ItemId, forward: bool) {
    match id {
        ItemId::BtnBoth => { st.chosen = Some(Mode::Both); unsafe { DestroyWindow(st.hwnd); } }
        ItemId::BtnVideo => { st.chosen = Some(Mode::Video); unsafe { DestroyWindow(st.hwnd); } }
        ItemId::BtnAudio => { st.chosen = Some(Mode::Audio); unsafe { DestroyWindow(st.hwnd); } }
        ItemId::BtnNone => { st.chosen = None; unsafe { DestroyWindow(st.hwnd); } }
        ItemId::OptSize | ItemId::OptFps | ItemId::OptBr | ItemId::OptCodec | ItemId::OptOrient | ItemId::OptAudio => {
            if forward {
                st.wl_menu_open = false;
                if st.opt_menu == Some(id) {
                    st.opt_menu = None;
                } else {
                    st.opt_menu = Some(id);
                }
                st.opt_menu_hover = None;
            } else {
                match id {
                    ItemId::OptSize => cycle_opt_owned(&mut st.settings.max_size, &st.size_choices, false),
                    ItemId::OptFps => cycle_opt(&mut st.settings.max_fps, OPTS_FPS, false),
                    ItemId::OptBr => cycle_opt(&mut st.settings.bit_rate, OPTS_BR, false),
                    ItemId::OptCodec => cycle_opt(&mut st.settings.video_codec, OPTS_CODEC, false),
                    ItemId::OptOrient => cycle_opt(&mut st.settings.orientation, OPTS_ORIENT, false),
                    ItemId::OptAudio => cycle_opt(&mut st.settings.audio_source, OPTS_AUDIO, false),
                    _ => {}
                }
            }
        }
        ItemId::ChkScreenOff => st.settings.turn_screen_off = !st.settings.turn_screen_off,
        ItemId::ChkStayAwake => st.settings.stay_awake = !st.settings.stay_awake,
        ItemId::ChkTouches => st.settings.show_touches = !st.settings.show_touches,
        ItemId::ChkTop => st.settings.always_on_top = !st.settings.always_on_top,
        ItemId::ChkFull => st.settings.fullscreen = !st.settings.fullscreen,
        ItemId::ChkNoCtrl => st.settings.no_control = !st.settings.no_control,
        ItemId::ChkCtrlBar => st.settings.show_control_bar = !st.settings.show_control_bar,
        ItemId::ChkRecord => st.settings.record_mp4 = !st.settings.record_mp4,
        ItemId::ChkRemember => st.settings.remember_settings = !st.settings.remember_settings,
        ItemId::BtnWlSelect => {
            st.wl_menu_open = !st.wl_menu_open;
            st.wl_menu_hover = None;
        }
        ItemId::BtnWlToggle => {
            st.wl_menu_open = false;
            if !st.serial.is_empty() {
                if let Some(pos) = st.settings.allowed_devices.iter().position(|d| d == &st.serial) {
                    st.settings.allowed_devices.remove(pos);
                } else {
                    st.settings.allowed_devices.push(st.serial.clone());
                }
                st.settings.save_live_fields();
            }
        }
        ItemId::BtnHotkey => {
            st.wl_menu_open = false;
            st.recording_hotkey = !st.recording_hotkey;
            set_watcher_hotkey_paused(st.recording_hotkey);
        }
        ItemId::BtnScrcpyDir => {
            st.wl_menu_open = false;
            if forward {
                if let Some(folder) = pick_folder(st.hwnd, "Select the folder containing scrcpy.exe") {
                    st.settings.scrcpy_dir = folder;
                    st.settings.save_live_fields();
                }
            } else {
                st.settings.scrcpy_dir.clear();
                st.settings.save_live_fields();
            }
        }
    }
    unsafe { InvalidateRect(st.hwnd, std::ptr::null(), 0); }
}

unsafe extern "system" fn wnd_proc(hwnd: HWND, msg: UINT, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    let x = (lparam as i16) as i32;
    let y = ((lparam >> 16) as i16) as i32;

    match msg {
        WM_ERASEBKGND => 1,
        WM_PAINT => {
            if let Some(ref st) = PSTATE {
                paint(st, hwnd);
            }
            0
        }
        WM_SETCURSOR => {
            if let Some(ref st) = PSTATE {
                let hand = if st.wl_menu_open {
                    st.wl_menu_hover.is_some()
                } else if st.opt_menu.is_some() {
                    st.opt_menu_hover.is_some()
                } else {
                    st.hover.is_some()
                };
                if hand {
                    SetCursor(LoadCursorW(std::ptr::null_mut(), IDC_HAND as *const u16));
                    return 1;
                }
            }
            SetCursor(LoadCursorW(std::ptr::null_mut(), IDC_ARROW as *const u16));
            1
        }
        WM_MOUSEMOVE => {
            if let Some(ref mut st) = PSTATE {
                if st.wl_menu_open {
                    let pop = wl_popover_rect(st);
                    let mut new_row = None;
                    if !st.settings.allowed_devices.is_empty() && pt_in_rect(&pop, x, y) {
                        for idx in 0..st.settings.allowed_devices.len() {
                            if pt_in_rect(&wl_popover_row_rect(st, pop, idx), x, y) {
                                new_row = Some(idx);
                                break;
                            }
                        }
                    }
                    if new_row != st.wl_menu_hover {
                        st.wl_menu_hover = new_row;
                        InvalidateRect(hwnd, std::ptr::null(), 0);
                    }
                    return 0;
                }

                if let Some(opt_id) = st.opt_menu {
                    let choices = opt_choices_for(st, opt_id);
                    let pop = opt_popover_rect(st, opt_id, choices.len());
                    let mut new_row = None;
                    if pt_in_rect(&pop, x, y) {
                        for idx in 0..choices.len() {
                            if pt_in_rect(&opt_popover_row_rect(st, pop, idx), x, y) {
                                new_row = Some(idx);
                                break;
                            }
                        }
                    }
                    if new_row != st.opt_menu_hover {
                        st.opt_menu_hover = new_row;
                        InvalidateRect(hwnd, std::ptr::null(), 0);
                    }
                    return 0;
                }

                let new_hov = st.items.iter().position(|it| pt_in_rect(&it.rect, x, y));
                if new_hov != st.hover {
                    st.hover = new_hov;
                    InvalidateRect(hwnd, std::ptr::null(), 0);
                }
            }
            0
        }
        WM_LBUTTONDOWN => {
            if let Some(ref mut st) = PSTATE {
                if st.wl_menu_open {
                    let pop = wl_popover_rect(st);
                    if !st.settings.allowed_devices.is_empty() && pt_in_rect(&pop, x, y) {
                        for idx in 0..st.settings.allowed_devices.len() {
                            if pt_in_rect(&wl_popover_row_rect(st, pop, idx), x, y) {
                                st.settings.allowed_devices.remove(idx);
                                st.settings.save_live_fields();
                                if st.settings.allowed_devices.is_empty() {
                                    st.wl_menu_open = false;
                                }
                                st.wl_menu_hover = None;
                                InvalidateRect(hwnd, std::ptr::null(), 0);
                                return 0;
                            }
                        }
                    }
                    st.wl_menu_open = false;
                    st.wl_menu_hover = None;
                    InvalidateRect(hwnd, std::ptr::null(), 0);
                    return 0;
                }

                if let Some(opt_id) = st.opt_menu {
                    let choices = opt_choices_for(st, opt_id);
                    let pop = opt_popover_rect(st, opt_id, choices.len());
                    if pt_in_rect(&pop, x, y) {
                        for (idx, val) in choices.into_iter().enumerate() {
                            if pt_in_rect(&opt_popover_row_rect(st, pop, idx), x, y) {
                                opt_set_value(st, opt_id, val);
                                st.opt_menu = None;
                                st.opt_menu_hover = None;
                                InvalidateRect(hwnd, std::ptr::null(), 0);
                                return 0;
                            }
                        }
                    }
                    st.opt_menu = None;
                    st.opt_menu_hover = None;
                    InvalidateRect(hwnd, std::ptr::null(), 0);
                    return 0;
                }

                st.pressed = st.items.iter().position(|it| pt_in_rect(&it.rect, x, y));
                InvalidateRect(hwnd, std::ptr::null(), 0);
            }
            0
        }
        WM_LBUTTONUP => {
            if let Some(ref mut st) = PSTATE {
                let prev = st.pressed.take();
                let hit = st.items.iter().position(|it| pt_in_rect(&it.rect, x, y));
                if prev.is_some() && prev == hit {
                    let id = st.items[prev.unwrap()].id;
                    handle_item_click(st, id, true);
                } else {
                    if st.recording_hotkey {
                        st.recording_hotkey = false;
                        set_watcher_hotkey_paused(false);
                    }
                    InvalidateRect(hwnd, std::ptr::null(), 0);
                }
            }
            0
        }
        WM_RBUTTONUP => {
            if let Some(ref mut st) = PSTATE {
                if st.wl_menu_open {
                    st.wl_menu_open = false;
                    st.wl_menu_hover = None;
                    InvalidateRect(hwnd, std::ptr::null(), 0);
                    return 0;
                }
                if let Some(idx) = st.items.iter().position(|it| pt_in_rect(&it.rect, x, y)) {
                    let id = st.items[idx].id;
                    handle_item_click(st, id, false);
                }
            }
            0
        }
        WM_KEYDOWN | WM_SYSKEYDOWN => {
            if let Some(ref mut st) = PSTATE {
                let vk = wparam as i32;
                if st.recording_hotkey {
                    handle_hotkey_record(st, vk);
                    return 0;
                }
                if vk == VK_ESCAPE {
                    if st.wl_menu_open || st.opt_menu.is_some() {
                        st.wl_menu_open = false;
                        st.wl_menu_hover = None;
                        st.opt_menu = None;
                        st.opt_menu_hover = None;
                        InvalidateRect(hwnd, std::ptr::null(), 0);
                        return 0;
                    }
                    st.chosen = None;
                    DestroyWindow(hwnd);
                    return 0;
                }
                if vk == VK_RETURN && !st.wl_menu_open && st.opt_menu.is_none() {
                    st.chosen = Some(Mode::Both);
                    DestroyWindow(hwnd);
                    return 0;
                }
            }
            0
        }
        WM_TIMER if wparam == TIMER_DEVICE => {
            if let Some(ref mut st) = PSTATE {
                if st.had_device && !st.serial.is_empty() {
                    let connected = get_authorized_devices();
                    if !connected.iter().any(|d| d == &st.serial) {
                        st.chosen = None;
                        DestroyWindow(hwnd);
                    }
                }
            }
            0
        }
        WM_DESTROY => {
            KillTimer(hwnd, TIMER_DEVICE);
            set_watcher_hotkey_paused(false);
            if let Some(ref st) = PSTATE {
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

pub fn run(serial_arg: String) {
    let mutex_name = wide("Local\\ScrcpyPopupOpen");
    let mutex = unsafe { CreateMutexW(std::ptr::null_mut(), 1, mutex_name.as_ptr()) };
    if mutex.is_null() || unsafe { GetLastError() } == ERROR_ALREADY_EXISTS {
        if !mutex.is_null() {
            unsafe { CloseHandle(mutex); }
        }
        return;
    }

    let connected_devices = get_authorized_devices();
    let serial = if !serial_arg.is_empty() {
        serial_arg
    } else {
        connected_devices.first().cloned().unwrap_or_default()
    };
    let model = if !serial.is_empty() {
        get_device_model(&serial)
    } else {
        "No device".to_string()
    };

    let mut settings = Settings::load();

    // Build Resolution choices proportionally from the connected device's native display size
    let native_max = get_device_max_size(&serial);
    let mut size_choices: Vec<String> = Vec::new();
    if let Some(mx) = native_max {
        for (num, den) in [(1u32, 1u32), (3, 4), (2, 3), (1, 2), (1, 3)] {
            let scaled = if num == den { mx } else { round_even((mx * num) / den) };
            let s = scaled.to_string();
            if !size_choices.contains(&s) {
                size_choices.push(s);
            }
        }
        // Always default to full native resolution if saved value doesn't match this device's steps
        if settings.max_size == "Default" || settings.max_size.is_empty() || !size_choices.contains(&settings.max_size) {
            settings.max_size = mx.to_string();
        }
    } else {
        size_choices.push("Default".to_string());
    }

    unsafe {
        let hinst = GetModuleHandleW(std::ptr::null());
        let icon = LoadIconW(hinst, 1usize as *const u16);
        let cls = wide("ScrcpyRsPopupClass");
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
        let lay = build_layout(scale);

        let style = WS_CAPTION | WS_SYSMENU;
        let mut wr = RECT { left: 0, top: 0, right: lay.w, bottom: lay.h };
        AdjustWindowRectEx(&mut wr, style, 0, 0);
        let ww = wr.right - wr.left;
        let wh = wr.bottom - wr.top;
        let sx = GetSystemMetrics(SM_CXSCREEN);
        let sy = GetSystemMetrics(SM_CYSCREEN);
        let wx = (sx - ww) / 2;
        let wy = (sy - wh) / 2;

        let title = wide("Phone Link");
        let hwnd = CreateWindowExW(
            0,
            cls.as_ptr(),
            title.as_ptr(),
            style,
            wx, wy, ww, wh,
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

        let fonts = [
            make_font(scale, 8.75, FW_NORMAL),
            make_font(scale, 11.5, FW_SEMIBOLD),
            make_font(scale, 9.25, FW_MEDIUM),
            make_font(scale, 8.25, FW_NORMAL),
        ];

        PSTATE = Some(PopupState {
            hwnd,
            scale,
            fonts,
            serial: serial.clone(),
            model,
            size_choices,
            settings,
            items: lay.items,
            label_rects: lay.labels,
            card_stream: lay.card_stream,
            card_auto: lay.card_auto,
            header_dot_cx: lay.dot_cx,
            header_dot_cy: lay.dot_cy,
            header_model: lay.header_model,
            header_serial: lay.header_serial,
            wl_label_rect: lay.wl_label,
            hk_label_rect: lay.hk_label,
            dir_label_rect: lay.dir_label,
            wl_btn_rect: lay.wl_btn,
            hover: None,
            pressed: None,
            wl_menu_open: false,
            wl_menu_hover: None,
            opt_menu: None,
            opt_menu_hover: None,
            recording_hotkey: false,
            had_device: !serial.is_empty(),
            chosen: None,
        });

        ShowWindow(hwnd, SW_SHOW);
        force_foreground(hwnd);
        SetTimer(hwnd, TIMER_DEVICE, 1000, std::ptr::null_mut());

        let mut msg: MSG = std::mem::zeroed();
        while GetMessageW(&mut msg, std::ptr::null_mut(), 0, 0) > 0 {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }

        let taken = std::ptr::addr_of_mut!(PSTATE).as_mut().and_then(|s| s.take());
        CloseHandle(mutex);
        if let Some(st) = taken {
            if let Some(mode) = st.chosen {
                if st.settings.remember_settings {
                    st.settings.save();
                } else {
                    let mut minimal = Settings::default();
                    minimal.remember_settings = false;
                    minimal.hotkey = st.settings.hotkey.clone();
                    minimal.allowed_devices = st.settings.allowed_devices.clone();
                    minimal.save();
                }
                launch_scrcpy(mode, &st.serial, &st.settings);
            }
        }
    }
}
