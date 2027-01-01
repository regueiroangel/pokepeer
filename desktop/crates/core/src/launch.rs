//! Abrir un juego.

use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use crate::process;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum LaunchError {
    Missing,
    AlreadyRunning,
    NoWine,
    NeedsAdmin,
    Failed(String),
}

impl LaunchError {
    pub fn title(&self) -> &'static str {
        match self {
            LaunchError::Missing => "No encuentro el juego",
            LaunchError::AlreadyRunning => "El juego ya está abierto",
            LaunchError::NoWine => "Falta Wine para abrir el juego",
            LaunchError::NeedsAdmin => "El juego pide permisos de administrador",
            LaunchError::Failed(_) => "No se pudo abrir el juego",
        }
    }

    pub fn advice(&self) -> &'static str {
        match self {
            LaunchError::Missing => "¿Has movido la carpeta? Pulsa «Cambiar carpeta» y elígela de nuevo.",
            LaunchError::AlreadyRunning => "Búscalo en la barra de tareas.",
            LaunchError::NoWine => {
                "Los juegos son de Windows. Instala el paquete «wine» desde la tienda de aplicaciones de tu distribución y vuelve a pulsar Jugar."
            }
            LaunchError::NeedsAdmin => "Mueve la carpeta del juego a Documentos o al Escritorio y vuelve a intentarlo.",
            LaunchError::Failed(_) => {
                "Comprueba que el antivirus no haya bloqueado Game.exe y que la descarga esté completa."
            }
        }
    }
}

/// Wine en Linux: `POKEPEER_WINE` o `wine`/`wine64` del PATH.
pub fn find_wine() -> Option<PathBuf> {
    if let Some(custom) = std::env::var_os("POKEPEER_WINE").filter(|v| !v.is_empty()) {
        return Some(PathBuf::from(custom)).filter(|p| p.is_file());
    }
    let path = std::env::var_os("PATH")?;
    ["wine", "wine64"].iter().find_map(|name| std::env::split_paths(&path).map(|d| d.join(name)).find(|p| p.is_file()))
}

pub fn play(game_dir: &Path) -> Result<(), LaunchError> {
    let exe = crate::games::executable_path(game_dir).ok_or(LaunchError::Missing)?;
    if process::is_running(game_dir) {
        return Err(LaunchError::AlreadyRunning);
    }
    let mut command = if cfg!(windows) {
        Command::new(&exe)
    } else {
        let mut wine = Command::new(find_wine().ok_or(LaunchError::NoWine)?);
        wine.arg(exe.file_name().ok_or(LaunchError::Missing)?);
        wine
    };
    command
        .current_dir(game_dir)
        .env_remove("__COMPAT_LAYER")
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    match command.spawn() {
        Ok(mut child) => {
            // Recoger el proceso al terminar para no dejarlo zombi en Linux.
            std::thread::spawn(move || child.wait());
            Ok(())
        }
        Err(error) if cfg!(windows) && error.raw_os_error() == Some(740) => Err(LaunchError::NeedsAdmin),
        Err(error) => Err(LaunchError::Failed(error.to_string())),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::TempDir;

    #[test]
    fn a_folder_without_the_game_is_reported() {
        let tmp = TempDir::new("launch");
        assert_eq!(play(tmp.path()), Err(LaunchError::Missing));
    }
}
