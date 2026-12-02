//! Carpetas temporales y juegos de mentira para las pruebas.

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, Ordering};

pub struct TempDir(PathBuf);

impl TempDir {
    pub fn new(tag: &str) -> TempDir {
        static NEXT: AtomicU32 = AtomicU32::new(0);
        let n = NEXT.fetch_add(1, Ordering::Relaxed);
        let path = std::env::temp_dir().join(format!("pokepeer-test-{}-{tag}-{n}", std::process::id()));
        let _ = fs::remove_dir_all(&path);
        fs::create_dir_all(&path).unwrap();
        TempDir(path)
    }

    pub fn path(&self) -> &Path {
        &self.0
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

pub const MKXP: &str = "{\n    \"vsync\": false,\n    \"windowTitle\": \"TITLE\",\n    \"subImageFix\": false\n}\n";

pub fn fake_game(root: &Path, folder: &str, ini_title: &str, window_title: &str) -> PathBuf {
    let dir = root.join(folder);
    fs::create_dir_all(dir.join("Data")).unwrap();
    fs::write(dir.join("Game.exe"), b"MZ").unwrap();
    fs::write(dir.join("Game.ini"), format!("[Game]\r\nTitle={ini_title}\r\n")).unwrap();
    fs::write(dir.join("mkxp.json"), MKXP.replace("TITLE", window_title)).unwrap();
    fs::write(dir.join("Data").join("Scripts.rxdata"), b"scripts").unwrap();
    dir
}
