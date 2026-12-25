use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::time::Duration;

const USBMUXD_PLIST_LIST_DEVICES: &str = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\
<plist version=\"1.0\"><dict>\
<key>ClientVersionString</key><string>phone-mirror-auto</string>\
<key>MessageType</key><string>ListDevices</string>\
<key>ProgName</key><string>PhoneMirrorAuto</string>\
</dict></plist>";

/// Queries Apple's local usbmuxd service (127.0.0.1:27015, provided by Apple Devices / iTunes)
/// and returns USB-connected iPhone/iPad UDIDs. Returns an empty Vec if unavailable.
pub fn get_usb_iphones() -> Vec<String> {
    let addr: SocketAddr = match "127.0.0.1:27015".parse() {
        Ok(a) => a,
        Err(_) => return Vec::new(),
    };
    let Ok(mut stream) = TcpStream::connect_timeout(&addr, Duration::from_millis(120)) else {
        return Vec::new();
    };
    let _ = stream.set_read_timeout(Some(Duration::from_millis(250)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(250)));

    let payload = USBMUXD_PLIST_LIST_DEVICES.as_bytes();
    let total_len = (16 + payload.len()) as u32;
    let mut packet = Vec::with_capacity(16 + payload.len());
    packet.extend_from_slice(&total_len.to_le_bytes()); // length
    packet.extend_from_slice(&1u32.to_le_bytes()); // version = plist
    packet.extend_from_slice(&8u32.to_le_bytes()); // message = plist
    packet.extend_from_slice(&1u32.to_le_bytes()); // tag
    packet.extend_from_slice(payload);

    if stream.write_all(&packet).is_err() {
        return Vec::new();
    }

    let mut hdr = [0u8; 16];
    if stream.read_exact(&mut hdr).is_err() {
        return Vec::new();
    }
    let resp_len = u32::from_le_bytes([hdr[0], hdr[1], hdr[2], hdr[3]]) as usize;
    if resp_len < 16 || resp_len > 256 * 1024 {
        return Vec::new();
    }
    let body_len = resp_len - 16;
    let mut body = vec![0u8; body_len];
    if stream.read_exact(&mut body).is_err() {
        return Vec::new();
    }
    let Ok(xml) = String::from_utf8(body) else {
        return Vec::new();
    };
    parse_usb_udids(&xml)
}

fn parse_usb_udids(xml: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut rest = xml;
    while let Some(dict_start) = rest.find("<dict>") {
        let after = &rest[dict_start + 6..];
        let Some(dict_end) = after.find("</dict>") else {
            break;
        };
        let block = &after[..dict_end];
        rest = &after[dict_end + 7..];

        if !block.contains("<string>USB</string>") {
            continue;
        }
        if let Some(serial) = extract_plist_string(block, "SerialNumber") {
            let trimmed = serial.trim().to_string();
            if !trimmed.is_empty() && !out.contains(&trimmed) {
                out.push(trimmed);
            }
        }
    }
    out
}

fn extract_plist_string<'a>(block: &'a str, key: &str) -> Option<&'a str> {
    let needle = format!("<key>{}</key>", key);
    let idx = block.find(&needle)?;
    let after = &block[idx + needle.len()..];
    let s_start = after.find("<string>")?;
    let val_start = &after[s_start + 8..];
    let s_end = val_start.find("</string>")?;
    Some(&val_start[..s_end])
}

pub fn short_udid(udid: &str) -> String {
    if udid.len() > 14 {
        format!("{}...{}", &udid[..6], &udid[udid.len() - 4..])
    } else {
        udid.to_string()
    }
}
