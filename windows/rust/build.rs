use std::path::PathBuf;
use std::process::Command;

fn main() {
    println!("cargo:rerun-if-changed=app.rc");
    println!("cargo:rerun-if-changed=app.ico");

    let out_dir = PathBuf::from(std::env::var("OUT_DIR").unwrap());
    let res_path = out_dir.join("app.res");

    let status = Command::new("rc.exe")
        .args(["/nologo", "/fo", res_path.to_str().unwrap(), "app.rc"])
        .status()
        .expect("Failed to run rc.exe from MSVC Build Tools");
    assert!(status.success(), "rc.exe failed");

    println!("cargo:rustc-link-arg-bins={}", res_path.display());
}
