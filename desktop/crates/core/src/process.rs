//! Saber si un juego esta abierto.

use std::path::Path;

/// Windows no deja abrir para escribir un `.exe` en ejecucion: esa es la senal.
#[cfg(windows)]
pub fn is_running(dir: &Path) -> bool {
    const SHARING_VIOLATION: i32 = 32;
    // Pide FILE_WRITE_DATA (con solo "append" Windows si lo permite). Abrir sin
    // truncar ni escribir no cambia el archivo.
    let Some(exe) = crate::games::executable_path(dir) else { return false };
    match std::fs::OpenOptions::new().write(true).open(exe) {
        Ok(_) => false,
        Err(error) => error.raw_os_error() == Some(SHARING_VIOLATION),
    }
}

/// En Linux el juego corre bajo Wine: se busca un proceso que trabaje en su
/// carpeta y mencione `Game.exe`.
#[cfg(target_os = "linux")]
pub fn is_running(dir: &Path) -> bool {
    let Ok(dir) = dir.canonicalize() else { return false };
    let Ok(procs) = std::fs::read_dir("/proc") else { return false };
    let exe_name = crate::games::executable_path(&dir)
        .and_then(|p| p.file_name().map(|n| n.to_string_lossy().to_ascii_lowercase()))
        .unwrap_or_else(|| "game.exe".to_string());
    procs.flatten().any(|entry| {
        let path = entry.path();
        std::fs::read_link(path.join("cwd")).is_ok_and(|cwd| cwd == dir)
            && std::fs::read(path.join("cmdline"))
                .is_ok_and(|cmd| String::from_utf8_lossy(&cmd).to_ascii_lowercase().contains(&exe_name))
    })
}

#[cfg(not(any(windows, target_os = "linux")))]
pub fn is_running(_: &Path) -> bool {
    false
}
