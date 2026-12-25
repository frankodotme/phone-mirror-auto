#![windows_subsystem = "windows"]

mod adb;
mod controls;
mod ffi;
mod ios;
mod launcher;
mod popup;
mod settings;
mod watcher;

fn main() {
    ffi::enable_dpi_awareness();

    let args: Vec<String> = std::env::args().collect();
    let mut mode = "watcher";
    let mut serial = String::new();
    let mut pid: u32 = 0;

    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--popup" => mode = "popup",
            "--controls" => mode = "controls",
            "--serial" => {
                if i + 1 < args.len() {
                    serial = args[i + 1].clone();
                    i += 1;
                }
            }
            "--pid" => {
                if i + 1 < args.len() {
                    pid = args[i + 1].parse().unwrap_or(0);
                    i += 1;
                }
            }
            _ => {}
        }
        i += 1;
    }

    match mode {
        "popup" => popup::run(serial),
        "controls" => controls::run(pid, serial),
        _ => watcher::run(),
    }
}
