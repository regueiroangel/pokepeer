//! Busca juegos compatibles en los sitios donde la gente suele ponerlos.
//!
//! Es una busqueda en anchura con limites de profundidad, carpetas y tiempo:
//! se prefieren las carpetas cercanas y nunca se recorre un disco entero.

use std::collections::{HashMap, VecDeque};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

use crate::games::{self, Game};
use crate::store::home_dir;

#[derive(Clone, Debug, PartialEq)]
pub struct Found {
    pub game: &'static Game,
    pub path: PathBuf,
}

#[derive(Clone, Debug)]
pub struct Root {
    pub path: PathBuf,
    /// Niveles por debajo de la raiz que se exploran.
    pub depth: u8,
}

#[derive(Clone, Copy, Debug)]
pub struct Limits {
    pub folders: usize,
    pub time: Duration,
}

impl Default for Limits {
    fn default() -> Self {
        Limits { folders: 60_000, time: Duration::from_secs(25) }
    }
}

/// Nombres de carpeta en los que no hay juegos y si miles de archivos.
const SKIP: &[&str] = &[
    "$recycle.bin",
    "$windows.~bt",
    "windows",
    "windows.old",
    "appdata",
    "programdata",
    "system volume information",
    "node_modules",
    "target",
    "library",
    "__pycache__",
    "recovery",
    "perflogs",
    "msocache",
    "winsxs",
    // Carpetas internas de los propios juegos.
    "audio",
    "graphics",
    "fonts",
    "data",
    "pbs",
    "p2p",
    "plugins",
];

fn skipped(name: &str) -> bool {
    name.starts_with('.') || SKIP.contains(&name.to_lowercase().as_str())
}

/// Raices habituales en este equipo, de la mas probable a la menos.
pub fn default_roots() -> Vec<Root> {
    let mut roots = Vec::new();
    let mut add = |path: PathBuf, depth: u8| roots.push(Root { path, depth });
    if let Some(home) = home_dir() {
        for sub in ["Desktop", "Escritorio", "Downloads", "Descargas", "Documents", "Documentos", "Games", "Juegos"] {
            add(home.join(sub), 4);
        }
        if cfg!(windows) {
            for sub in ["OneDrive/Desktop", "OneDrive/Escritorio", "OneDrive/Documents", "OneDrive/Documentos"] {
                add(home.join(sub), 4);
            }
        } else {
            let wine = std::env::var_os("WINEPREFIX").map(PathBuf::from).unwrap_or_else(|| home.join(".wine"));
            add(wine.join("drive_c"), 4);
        }
        add(home, 2);
    }
    if cfg!(windows) {
        for letter in b'C'..=b'Z' {
            let drive = PathBuf::from(format!("{}:\\", letter as char));
            if drive.is_dir() {
                add(drive, 3);
            }
        }
    } else {
        for mount in ["/media", "/run/media", "/mnt"] {
            add(PathBuf::from(mount), 4);
        }
    }
    roots
}

/// Recorre las raices. `on_progress` recibe la carpeta que se esta mirando y
/// cuantas van; `cancel` detiene la busqueda.
pub fn scan(
    roots: &[Root],
    limits: Limits,
    cancel: &AtomicBool,
    on_progress: &mut dyn FnMut(&Path, usize),
    on_found: &mut dyn FnMut(&Found),
) -> Vec<Found> {
    let started = Instant::now();
    // Niveles que ya se exploraron por debajo de cada carpeta.
    let mut seen: HashMap<PathBuf, u8> = HashMap::new();
    let mut found = Vec::new();
    let mut visited = 0;
    // Una cola por raiz: se agotan en orden, asi el Escritorio va antes que un
    // disco entero.
    'roots: for root in roots {
        let mut queue = VecDeque::from([(root.path.clone(), 0u8)]);
        while let Some((dir, level)) = queue.pop_front() {
            if cancel.load(Ordering::Relaxed) || visited >= limits.folders || started.elapsed() >= limits.time {
                break 'roots;
            }
            // Ya vista desde otra raiz con al menos esta profundidad por debajo.
            let below = root.depth - level;
            if seen.get(&dir).is_some_and(|&done| done >= below) {
                continue;
            }
            seen.insert(dir.clone(), below);
            visited += 1;
            on_progress(&dir, visited);
            if games::looks_like_game(&dir) {
                if let Some(game) = games::identify(&dir) {
                    let item = Found { game, path: dir.clone() };
                    if !found.iter().any(|f: &Found| same_dir(&f.path, &item.path)) {
                        on_found(&item);
                        found.push(item);
                    }
                }
                continue;
            }
            if level >= root.depth {
                continue;
            }
            let Ok(entries) = fs::read_dir(&dir) else { continue };
            for entry in entries.flatten() {
                // `file_type` no sigue enlaces: sin bucles.
                if entry.file_type().is_ok_and(|t| t.is_dir()) && !skipped(&entry.file_name().to_string_lossy()) {
                    queue.push_back((entry.path(), level + 1));
                }
            }
        }
    }
    found
}

pub fn same_dir(a: &Path, b: &Path) -> bool {
    match (a.canonicalize(), b.canonicalize()) {
        (Ok(a), Ok(b)) => a == b,
        _ => a == b,
    }
}

/// Interpreta lo que el jugador suelta o elige: la carpeta del juego, un
/// archivo de dentro o la carpeta que la contiene.
pub fn resolve_choice(path: &Path) -> Option<Found> {
    let start = if path.is_file() { path.parent()?.to_path_buf() } else { path.to_path_buf() };
    if let Some(game) = games::identify(&start) {
        return Some(Found { game, path: start });
    }
    // Descomprimir un .zip suele dejar el juego una o dos carpetas mas abajo.
    let roots = [Root { path: start, depth: 2 }];
    let limits = Limits { folders: 400, time: Duration::from_secs(3) };
    let mut found = scan(&roots, limits, &AtomicBool::new(false), &mut |_, _| {}, &mut |_| {});
    (found.len() == 1).then(|| found.remove(0))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::{TempDir, fake_game};

    fn run(root: &Path, depth: u8) -> Vec<Found> {
        let roots = [Root { path: root.to_path_buf(), depth }];
        scan(&roots, Limits::default(), &AtomicBool::new(false), &mut |_, _| {}, &mut |_| {})
    }

    #[test]
    fn finds_games_within_the_depth_and_skips_noise() {
        let tmp = TempDir::new("scan");
        fake_game(tmp.path(), "Juegos/Pokemon Z v2.19", "Pokemon Z", "Pokemon Z");
        fake_game(tmp.path(), "a/b/c/anil", "Pokemon Anil", "Pokémon Añil 4.0");
        fake_game(tmp.path(), "node_modules/z", "Pokemon Z", "Pokemon Z");
        fake_game(tmp.path(), "otro", "Otro juego", "Otro juego");
        let ids = |found: Vec<Found>| found.iter().map(|f| f.game.id).collect::<Vec<_>>();
        assert_eq!(ids(run(tmp.path(), 2)), ["pokemon-z"]);
        assert_eq!(ids(run(tmp.path(), 4)), ["pokemon-z", "pokemon-anil"]);
    }

    #[test]
    fn overlapping_roots_report_each_game_once_and_cancel_stops() {
        let tmp = TempDir::new("overlap");
        fake_game(tmp.path(), "d/z", "Pokemon Z", "Pokemon Z");
        let roots = [Root { path: tmp.path().join("d"), depth: 1 }, Root { path: tmp.path().to_path_buf(), depth: 3 }];
        let found = scan(&roots, Limits::default(), &AtomicBool::new(false), &mut |_, _| {}, &mut |_| {});
        assert_eq!(found.len(), 1);
        let found = scan(&roots, Limits::default(), &AtomicBool::new(true), &mut |_, _| {}, &mut |_| {});
        assert!(found.is_empty());
    }

    #[test]
    fn a_dropped_file_or_parent_folder_resolves_to_the_game() {
        let tmp = TempDir::new("drop");
        let game = fake_game(tmp.path(), "descarga/Pokemon Z/Pokemon Z", "Pokemon Z", "Pokemon Z");
        for choice in [game.clone(), game.join("Game.exe"), tmp.path().join("descarga")] {
            assert_eq!(resolve_choice(&choice).map(|f| f.path), Some(game.clone()), "{choice:?}");
        }
        assert_eq!(resolve_choice(&tmp.path().join("no-existe")), None);
        fake_game(tmp.path(), "descarga/otra copia", "Pokemon Z", "Pokemon Z");
        assert_eq!(resolve_choice(&tmp.path().join("descarga")), None, "con dos copias hay que elegir");
    }
}
