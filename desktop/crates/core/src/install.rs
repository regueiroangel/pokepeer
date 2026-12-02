//! Instalar, reparar, actualizar y quitar el mod en la carpeta de un juego.
//!
//! La instalacion es todo o nada: si un paso falla, se restauran los archivos
//! que habia antes. Nunca se tocan `p2p.log`, `intercambios\` ni `copias\`.

use std::fs;
use std::io;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use crate::games::{self, Game};
use crate::mkxp;
use crate::payload::Payload;
use crate::process;
use crate::util::{mod_file_hash, unix_now, write_atomic};
use crate::version::Version;

pub const MOD_DIR: &str = "P2P";
pub const PRELOAD_ENTRY: &str = "P2P/p2p_preload.rb";
pub const MKXP: &str = "mkxp.json";
/// El mismo nombre de copia que usa `instalar.bat`, para que sean intercambiables.
pub const MKXP_BACKUP: &str = "mkxp.json.p2p.bak";
const MANIFEST: &str = "pokepeer-desktop.json";
const PROBE: &str = ".pokepeer-escritura";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Step {
    Check,
    Backup,
    Copy,
    Configure,
    Verify,
}

impl Step {
    pub const ALL: [Step; 5] = [Step::Check, Step::Backup, Step::Copy, Step::Configure, Step::Verify];

    pub fn label(self) -> &'static str {
        match self {
            Step::Check => "Comprobando la carpeta del juego",
            Step::Backup => "Guardando una copia de seguridad",
            Step::Copy => "Copiando PokePeer",
            Step::Configure => "Configurando el juego",
            Step::Verify => "Comprobando que todo está en su sitio",
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Progress {
    pub step: Step,
    /// De 0 a 1 sobre la instalacion completa.
    pub fraction: f32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum InstallError {
    NotAGame,
    WrongGame { expected: &'static str, found: Option<&'static str> },
    GameRunning,
    NoPermission(String),
    BadConfig(String),
    DiskFull,
    Io(String),
    Verify(String),
}

impl InstallError {
    pub fn title(&self) -> String {
        match self {
            InstallError::NotAGame => "Esa carpeta no es la del juego".into(),
            InstallError::WrongGame { expected, found: Some(found) } => format!("Ahí está {found}, no {expected}"),
            InstallError::WrongGame { expected, found: None } => format!("Esa carpeta no es de {expected}"),
            InstallError::GameRunning => "El juego está abierto".into(),
            InstallError::NoPermission(_) => "Windows no deja escribir en la carpeta".into(),
            InstallError::BadConfig(_) => "La configuración del juego está dañada".into(),
            InstallError::DiskFull => "No queda espacio en el disco".into(),
            InstallError::Io(_) => "No se pudieron copiar los archivos".into(),
            InstallError::Verify(_) => "La comprobación final ha fallado".into(),
        }
    }

    /// Que puede hacer el jugador.
    pub fn advice(&self) -> &'static str {
        match self {
            InstallError::NotAGame => {
                "Elige la carpeta que contiene Game.exe. Si descargaste el juego en un .zip, descomprímelo primero."
            }
            InstallError::WrongGame { .. } => {
                "Elige la carpeta del juego correcto o instala PokePeer desde su propia tarjeta."
            }
            InstallError::GameRunning => "Guarda tu partida, cierra el juego y vuelve a intentarlo.",
            InstallError::NoPermission(_) => {
                "Mueve la carpeta del juego a Documentos o al Escritorio y vuelve a intentarlo. No hace falta ser administrador."
            }
            InstallError::BadConfig(_) => {
                "Vuelve a copiar el archivo mkxp.json desde la descarga original del juego y repite la instalación."
            }
            InstallError::DiskFull => "Libera algo de espacio y vuelve a intentarlo.",
            InstallError::Io(_) => {
                "Cierra otros programas que estén usando la carpeta (antivirus, copias en la nube) y vuelve a intentarlo."
            }
            InstallError::Verify(_) => {
                "Puede que el antivirus haya apartado un archivo. Revisa su cuarentena y vuelve a instalar."
            }
        }
    }

    /// Detalle tecnico, para copiarlo al pedir ayuda.
    pub fn detail(&self) -> &str {
        match self {
            InstallError::NoPermission(d)
            | InstallError::BadConfig(d)
            | InstallError::Io(d)
            | InstallError::Verify(d) => d,
            _ => "",
        }
    }

    fn io(what: &Path, error: io::Error) -> InstallError {
        let detail = format!("{}: {error}", what.display());
        match (error.kind(), error.raw_os_error()) {
            (io::ErrorKind::PermissionDenied, _) => InstallError::NoPermission(detail),
            (io::ErrorKind::StorageFull, _) => InstallError::DiskFull,
            (_, Some(32)) if cfg!(windows) => InstallError::GameRunning,
            _ => InstallError::Io(detail),
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Problem {
    ConfigUnreadable,
    MissingFiles,
    ModifiedFiles,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum State {
    NotInstalled,
    Ready,
    UpdateAvailable,
    /// La copia instalada es posterior a la que trae el lanzador.
    Newer,
    NeedsRepair(Problem),
}

#[derive(Clone, Debug)]
pub struct Inspection {
    pub state: State,
    pub installed: Option<Version>,
}

/// `mkxp.json` como texto sin perder bytes: UTF-8 o, si no lo es, Latin-1.
struct Config {
    text: String,
    latin1: bool,
}

impl Config {
    fn read(path: &Path) -> io::Result<Config> {
        Ok(match String::from_utf8(fs::read(path)?) {
            Ok(text) => Config { text, latin1: false },
            Err(error) => Config { text: error.into_bytes().into_iter().map(char::from).collect(), latin1: true },
        })
    }

    fn bytes(&self, text: &str) -> Vec<u8> {
        if self.latin1 { text.chars().map(|c| c as u8).collect() } else { text.as_bytes().to_vec() }
    }
}

fn target(dir: &Path, name: &str) -> PathBuf {
    name.split('/').fold(dir.join(MOD_DIR), |p, part| p.join(part))
}

fn installed_version(dir: &Path) -> Option<Version> {
    crate::payload::mod_version(&fs::read(target(dir, "protocol.rb")).ok()?)
}

fn matches_file(path: &Path, name: &str, bytes: &[u8]) -> bool {
    fs::read(path).is_ok_and(|have| mod_file_hash(name, &have) == mod_file_hash(name, bytes))
}

pub fn inspect(dir: &Path, payload: &Payload) -> Inspection {
    let installed = installed_version(dir);
    let entries = Config::read(&dir.join(MKXP))
        .map_err(|e| e.to_string())
        .and_then(|c| mkxp::preload_entries(&c.text).map_err(|e| e.to_string()));
    let Ok(entries) = entries else {
        return Inspection { state: State::NeedsRepair(Problem::ConfigUnreadable), installed };
    };
    if !entries.iter().any(|e| e == PRELOAD_ENTRY) {
        return Inspection { state: State::NotInstalled, installed };
    }
    let missing = payload.files.iter().any(|f| !target(dir, &f.name).is_file());
    let state = match &installed {
        Some(v) if *v > payload.version => State::Newer,
        Some(v) if *v < payload.version => State::UpdateAvailable,
        None => State::NeedsRepair(Problem::MissingFiles),
        Some(_) if missing => State::NeedsRepair(Problem::MissingFiles),
        Some(_) if payload.files.iter().any(|f| !matches_file(&target(dir, &f.name), &f.name, &f.bytes)) => {
            State::NeedsRepair(Problem::ModifiedFiles)
        }
        Some(_) => State::Ready,
    };
    Inspection { state, installed }
}

/// Comprobaciones previas, sin modificar nada.
fn preflight(game: &Game, dir: &Path) -> Result<(), InstallError> {
    if !games::looks_like_game(dir) {
        return Err(InstallError::NotAGame);
    }
    match games::identify(dir) {
        Some(found) if found == game => {}
        found => return Err(InstallError::WrongGame { expected: game.name, found: found.map(|g| g.name) }),
    }
    if process::is_running(dir) {
        return Err(InstallError::GameRunning);
    }
    let mod_dir = dir.join(MOD_DIR);
    fs::create_dir_all(&mod_dir).map_err(|e| InstallError::io(&mod_dir, e))?;
    let probe = mod_dir.join(PROBE);
    fs::write(&probe, b"ok").map_err(|e| InstallError::io(&probe, e))?;
    fs::remove_file(&probe).map_err(|e| InstallError::io(&probe, e))
}

/// Lo que habia en cada archivo antes de tocarlo.
#[derive(Default)]
struct Undo(Vec<(PathBuf, Option<Vec<u8>>)>);

impl Undo {
    fn write(&mut self, path: PathBuf, bytes: &[u8]) -> Result<(), InstallError> {
        let before = match fs::read(&path) {
            Ok(old) if old == bytes => return Ok(()),
            Ok(old) => Some(old),
            Err(error) if error.kind() == io::ErrorKind::NotFound => None,
            Err(error) => return Err(InstallError::io(&path, error)),
        };
        write_atomic(&path, bytes).map_err(|e| InstallError::io(&path, e))?;
        self.0.push((path, before));
        Ok(())
    }

    fn roll_back(self) {
        for (path, before) in self.0.into_iter().rev() {
            // Lo mejor posible: ya se esta informando de un fallo anterior.
            let _ = match before {
                Some(bytes) => write_atomic(&path, &bytes),
                None => fs::remove_file(&path),
            };
        }
    }
}

#[derive(Serialize, Deserialize)]
struct Manifest {
    game: String,
    mod_version: String,
    app_version: String,
    installed_at: u64,
    files: Vec<String>,
}

/// Instala, actualiza o repara (es la misma operacion).
pub fn install(
    game: &Game,
    dir: &Path,
    payload: &Payload,
    progress: &mut dyn FnMut(Progress),
) -> Result<(), InstallError> {
    let total = payload.files.len() + 5;
    let mut report = |step, done: usize| progress(Progress { step, fraction: done as f32 / total as f32 });
    report(Step::Check, 0);
    preflight(game, dir)?;
    let config_path = dir.join(MKXP);
    let config = Config::read(&config_path).map_err(|e| InstallError::io(&config_path, e))?;
    mkxp::preload_entries(&config.text).map_err(|e| InstallError::BadConfig(format!("{MKXP}: {e}")))?;

    let mut undo = Undo::default();
    let result = (|| {
        report(Step::Backup, 1);
        let backup = dir.join(MKXP_BACKUP);
        if !backup.exists() {
            undo.write(backup, &config.bytes(&config.text))?;
        }

        for (i, file) in payload.files.iter().enumerate() {
            report(Step::Copy, 2 + i);
            undo.write(target(dir, &file.name), &file.bytes)?;
        }

        report(Step::Configure, total - 2);
        let added = mkxp::add_preload(&config.text, PRELOAD_ENTRY)
            .map_err(|e| InstallError::BadConfig(format!("{MKXP}: {e}")))?;
        if let Some(text) = added {
            undo.write(config_path.clone(), &config.bytes(&text))?;
        }

        report(Step::Verify, total - 1);
        if let Some(file) = payload.files.iter().find(|f| !matches_file(&target(dir, &f.name), &f.name, &f.bytes)) {
            return Err(InstallError::Verify(format!("{MOD_DIR}/{} no coincide", file.name)));
        }
        let check = inspect(dir, payload);
        if check.state != State::Ready {
            return Err(InstallError::Verify(format!("estado final {:?}", check.state)));
        }
        let manifest = Manifest {
            game: game.id.into(),
            mod_version: payload.version.to_string(),
            app_version: env!("CARGO_PKG_VERSION").into(),
            installed_at: unix_now(),
            files: payload.files.iter().map(|f| f.name.to_string()).collect(),
        };
        let json = serde_json::to_vec_pretty(&manifest).map_err(|e| InstallError::Io(e.to_string()))?;
        undo.write(target(dir, MANIFEST), &json)
    })();
    match result {
        Ok(()) => {
            progress(Progress { step: Step::Verify, fraction: 1.0 });
            Ok(())
        }
        Err(error) => {
            undo.roll_back();
            Err(error)
        }
    }
}

/// Quita PokePeer del juego. Conserva lo que el mod ha escrito: registro,
/// historial de intercambios y copias de la partida.
pub fn uninstall(game: &Game, dir: &Path, payload: &Payload) -> Result<(), InstallError> {
    preflight(game, dir)?;
    let config_path = dir.join(MKXP);
    let config = Config::read(&config_path).map_err(|e| InstallError::io(&config_path, e))?;
    let removed = mkxp::remove_preload(&config.text, PRELOAD_ENTRY)
        .map_err(|e| InstallError::BadConfig(format!("{MKXP}: {e}")))?;
    // Primero se desengancha: aunque falle un borrado, el juego ya no lo carga.
    if let Some(text) = removed {
        write_atomic(&config_path, &config.bytes(&text)).map_err(|e| InstallError::io(&config_path, e))?;
    }
    let manifest: Option<Manifest> = fs::read(target(dir, MANIFEST)).ok().and_then(|b| serde_json::from_slice(&b).ok());
    let mut names: Vec<String> = payload.files.iter().map(|f| f.name.to_string()).collect();
    names.extend(manifest.into_iter().flat_map(|m| m.files).filter(|n| safe_kit_name(n)));
    names.push(MANIFEST.to_string());
    for name in names {
        let path = target(dir, &name);
        match fs::remove_file(&path) {
            Ok(()) => {}
            Err(error) if error.kind() == io::ErrorKind::NotFound => {}
            Err(error) => return Err(InstallError::io(&path, error)),
        }
    }
    // Solo se borran las carpetas si quedan vacias.
    let _ = fs::remove_dir(dir.join(MOD_DIR).join("gfx"));
    let _ = fs::remove_dir(dir.join(MOD_DIR));
    Ok(())
}

/// Un nombre de archivo del kit que no puede salirse de `P2P\`.
pub fn safe_kit_name(name: &str) -> bool {
    let parts: Vec<&str> = name.split('/').collect();
    let plain = |p: &&str| {
        !p.is_empty() && !p.starts_with('.') && p.chars().all(|c| c.is_ascii_alphanumeric() || "._-".contains(c))
    };
    match parts.as_slice() {
        [file] => plain(file) && (file.ends_with(".rb") || *file == MANIFEST),
        ["gfx", file] => plain(file) && file.ends_with(".png"),
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::games::{anil, z};
    use crate::testutil::{TempDir, fake_game};

    fn setup(tag: &str) -> (TempDir, PathBuf, Payload) {
        let tmp = TempDir::new(tag);
        let dir = fake_game(tmp.path(), "Pokemon Z", "Pokemon Z", "Pokemon Z");
        (tmp, dir, (z::GAME.payload)())
    }

    fn snapshot(dir: &Path) -> Vec<(PathBuf, Vec<u8>)> {
        let mut out = Vec::new();
        let mut stack = vec![dir.to_path_buf()];
        while let Some(d) = stack.pop() {
            for entry in fs::read_dir(d).unwrap().flatten() {
                let path = entry.path();
                if path.is_dir() { stack.push(path) } else { out.push((path.clone(), fs::read(path).unwrap())) }
            }
        }
        out.sort();
        out
    }

    #[test]
    fn install_then_uninstall_leaves_the_game_as_it_was() {
        let (_tmp, dir, payload) = setup("roundtrip");
        let original = fs::read(dir.join(MKXP)).unwrap();
        assert_eq!(inspect(&dir, &payload).state, State::NotInstalled);
        let mut fractions = Vec::new();
        install(&z::GAME, &dir, &payload, &mut |p| fractions.push(p.fraction)).unwrap();
        assert!(fractions.windows(2).all(|w| w[0] <= w[1]) && fractions.last() == Some(&1.0));
        let after = inspect(&dir, &payload);
        assert_eq!(after.state, State::Ready);
        let config = fs::read_to_string(dir.join(MKXP)).unwrap();
        assert_eq!(mkxp::preload_entries(&config).unwrap(), [PRELOAD_ENTRY], "solo el mod");
        assert_eq!(after.installed.as_ref(), Some(&payload.version));
        assert_eq!(fs::read(dir.join(MKXP_BACKUP)).unwrap(), original);
        // Datos del jugador creados por el juego.
        fs::create_dir_all(dir.join("P2P/intercambios")).unwrap();
        fs::write(dir.join("P2P/intercambios/historial.txt"), "x").unwrap();
        fs::write(dir.join("P2P/p2p.log"), "log").unwrap();
        uninstall(&z::GAME, &dir, &payload).unwrap();
        assert_eq!(inspect(&dir, &payload).state, State::NotInstalled);
        assert_eq!(fs::read(dir.join(MKXP)).unwrap(), original);
        assert!(dir.join("P2P/intercambios/historial.txt").exists() && dir.join("P2P/p2p.log").exists());
        assert!(!dir.join("P2P/runtime.rb").exists() && !dir.join("P2P/gfx").exists());
    }

    #[test]
    fn a_damaged_install_is_detected_and_repaired() {
        let (_tmp, dir, payload) = setup("repair");
        install(&z::GAME, &dir, &payload, &mut |_| {}).unwrap();
        fs::write(dir.join("P2P/menu.rb"), "roto").unwrap();
        assert_eq!(inspect(&dir, &payload).state, State::NeedsRepair(Problem::ModifiedFiles));
        fs::remove_file(dir.join("P2P/menu.rb")).unwrap();
        assert_eq!(inspect(&dir, &payload).state, State::NeedsRepair(Problem::MissingFiles));
        install(&z::GAME, &dir, &payload, &mut |_| {}).unwrap();
        assert_eq!(inspect(&dir, &payload).state, State::Ready);
    }

    #[test]
    fn older_and_newer_copies_are_told_apart() {
        let (_tmp, dir, payload) = setup("versions");
        install(&z::GAME, &dir, &payload, &mut |_| {}).unwrap();
        let protocol = dir.join("P2P/protocol.rb");
        fs::write(&protocol, "MOD_VERSION = \"0.1.0\"\n").unwrap();
        assert_eq!(inspect(&dir, &payload).state, State::UpdateAvailable);
        fs::write(&protocol, "MOD_VERSION = \"9.0.0\"\n").unwrap();
        assert_eq!(inspect(&dir, &payload).state, State::Newer);
    }

    #[test]
    fn an_install_made_with_the_bat_kit_is_recognised() {
        let (_tmp, dir, payload) = setup("manual");
        for f in &payload.files {
            write_atomic(&target(&dir, &f.name), &f.bytes).unwrap();
        }
        let text = fs::read_to_string(dir.join(MKXP)).unwrap();
        fs::write(dir.join(MKXP), mkxp::add_preload(&text, PRELOAD_ENTRY).unwrap().unwrap()).unwrap();
        let found = inspect(&dir, &payload);
        assert_eq!(found.state, State::Ready);
    }

    #[test]
    fn a_failure_halfway_restores_every_file() {
        let (_tmp, dir, payload) = setup("rollback");
        fs::create_dir_all(dir.join("P2P")).unwrap();
        fs::write(dir.join("P2P/battle.rb"), "version anterior").unwrap();
        // Una carpeta donde va un archivo hace fallar la copia a mitad.
        fs::create_dir_all(dir.join("P2P/ui.rb")).unwrap();
        let before = snapshot(&dir);
        let error = install(&z::GAME, &dir, &payload, &mut |_| {}).unwrap_err();
        assert!(matches!(error, InstallError::Io(_) | InstallError::NoPermission(_)), "{error:?}");
        assert_eq!(snapshot(&dir), before);
    }

    #[test]
    fn the_wrong_game_and_a_broken_config_are_refused_untouched() {
        let (tmp, dir, payload) = setup("refuse");
        let other = fake_game(tmp.path(), "anil", "Pokemon Anil", "Pokémon Añil 4.0");
        let error = install(&z::GAME, &other, &payload, &mut |_| {}).unwrap_err();
        assert_eq!(error, InstallError::WrongGame { expected: "Pokémon Z", found: Some(anil::GAME.name) });
        assert_eq!(install(&z::GAME, tmp.path(), &payload, &mut |_| {}), Err(InstallError::NotAGame));
        fs::write(dir.join(MKXP), "{ roto").unwrap();
        assert!(matches!(install(&z::GAME, &dir, &payload, &mut |_| {}), Err(InstallError::BadConfig(_))));
        assert!(!dir.join(MKXP_BACKUP).exists() && !dir.join("P2P/runtime.rb").exists());
    }

    #[test]
    fn kit_names_cannot_escape_the_mod_folder() {
        for good in ["a.rb", "gfx/sky.png", MANIFEST] {
            assert!(safe_kit_name(good), "{good}");
        }
        for bad in ["../a.rb", "gfx/../a.png", "/a.rb", "a.exe", "x/y.rb", "gfx/a.rb", ".a.rb", "a\\b.rb", ""] {
            assert!(!safe_kit_name(bad), "{bad}");
        }
    }
}
