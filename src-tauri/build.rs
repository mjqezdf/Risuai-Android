fn main() {
    // tauri_build only tracks tauri.conf.json and capabilities via
    // rerun-if-changed; manual cargo builds (our Android packaging bypasses the
    // tauri CLI) would embed a stale dist otherwise.
    println!(
        "cargo:rerun-if-changed={}",
        std::path::Path::new(&std::env::var("CARGO_MANIFEST_DIR").unwrap())
            .join("../dist")
            .display()
    );
    tauri_build::build()
}
