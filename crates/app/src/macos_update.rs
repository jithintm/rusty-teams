//! macOS in-app updater: downloads `teams-macos.zip`, replaces the running
//! `.app` bundle, strips the Gatekeeper quarantine xattr, and relaunches.

use std::ffi::OsString;
use std::path::{Path, PathBuf};
use std::process::Command;

/// True when the binary is running inside a `.app` bundle.
pub fn is_in_bundle() -> bool {
    app_bundle_path().is_some()
}

/// Path to the `.app` bundle wrapping this binary, if any.
/// The binary lives at `<bundle>/Contents/MacOS/<name>`, so we walk up 3 levels.
pub fn app_bundle_path() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    let app = exe.parent()?.parent()?.parent()?;
    if app.extension().map_or(false, |e| e == "app") {
        Some(app.to_owned())
    } else {
        None
    }
}

/// Extract `Rusty Teams.app` from `zip_bytes`, replace `current_app` with it,
/// and strip the Gatekeeper quarantine xattr from the new bundle.
/// On failure the old app is left in place.
pub fn install(zip_bytes: &[u8], current_app: &Path) -> Result<(), String> {
    // Write the zip and extract into temp directories under $TMPDIR.
    let tmp = std::env::temp_dir();
    let zip_path = tmp.join("rusty-teams-update.zip");
    std::fs::write(&zip_path, zip_bytes)
        .map_err(|e| format!("write zip: {e}"))?;

    let extract_dir = tmp.join("rusty-teams-update-extract");
    if extract_dir.exists() {
        let _ = std::fs::remove_dir_all(&extract_dir);
    }
    std::fs::create_dir_all(&extract_dir)
        .map_err(|e| format!("create extract dir: {e}"))?;

    // Extract: ditto -x -k preserves Mac metadata inside the zip.
    let status = Command::new("ditto")
        .args([
            "-x",
            "-k",
            zip_path.to_str().unwrap_or(""),
            extract_dir.to_str().unwrap_or(""),
        ])
        .status()
        .map_err(|e| format!("ditto -x: {e}"))?;
    let _ = std::fs::remove_file(&zip_path);
    if !status.success() {
        return Err("ditto failed to extract update zip".to_owned());
    }

    let new_app = extract_dir.join("Rusty Teams.app");
    if !new_app.exists() {
        return Err("'Rusty Teams.app' not found in update zip".to_owned());
    }

    // Strip quarantine from the new bundle before it moves into place.
    let _ = Command::new("xattr")
        .args([
            "-dr",
            "com.apple.quarantine",
            new_app.to_str().unwrap_or(""),
        ])
        .status();

    // Rename the running bundle aside so we can roll back on failure.
    let parent = current_app
        .parent()
        .unwrap_or_else(|| Path::new("/Applications"));
    let old_app = parent.join("Rusty Teams.old.app");
    if old_app.exists() {
        let _ = std::fs::remove_dir_all(&old_app);
    }
    std::fs::rename(current_app, &old_app)
        .map_err(|e| format!("move old app: {e}"))?;

    // Copy the new bundle into place (ditto preserves extended attributes).
    let result = Command::new("ditto")
        .args([
            new_app.to_str().unwrap_or(""),
            current_app.to_str().unwrap_or(""),
        ])
        .status();

    let _ = std::fs::remove_dir_all(&extract_dir);
    match result {
        Ok(s) if s.success() => {
            let _ = std::fs::remove_dir_all(&old_app);
            Ok(())
        }
        result => {
            // Roll back: put the old bundle back.
            let _ = std::fs::rename(&old_app, current_app);
            Err(result.map_or_else(
                |e| format!("ditto: {e}"),
                |_| "ditto failed to copy new app".to_owned(),
            ))
        }
    }
}

/// Re-exec the binary inside `app`, passing current restart arguments and the
/// relaunch env var so the new instance can wait for us to exit.
pub fn relaunch(app: &Path) -> Result<(), String> {
    let binary_name: OsString = std::env::current_exe()
        .ok()
        .and_then(|p| p.file_name().map(|n| n.to_owned()))
        .unwrap_or_else(|| OsString::from("teams"));
    let exe = app.join("Contents/MacOS").join(&binary_name);
    Command::new(&exe)
        .args(app_base::start_flags::current_restart_arguments(None))
        .env(
            app_base::updater::RELAUNCH_ENV,
            std::process::id().to_string(),
        )
        .spawn()
        .map_err(|e| format!("relaunch: {e}"))?;
    Ok(())
}
