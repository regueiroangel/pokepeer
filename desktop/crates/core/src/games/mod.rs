//! Juegos compatibles. Cada uno es un modulo independiente que sabe reconocer
//! su instalacion, que kit instalar y como se usa. Para anadir un juego: crear
//! su archivo, definir un [`Game`] y sumarlo a [`all`].

pub mod anil;
pub mod atlas;
pub mod awakening;
pub mod azabache;
pub mod compact;
pub mod consonancia;
pub mod iliada;
pub mod opalo;
pub mod panteon;
pub mod reminiscencia;
pub mod unbreakable;
pub mod z;

use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};

use crate::payload::Payload;
use crate::util::sha256_hex;

/// Una funcion del mod y si en este juego esta disponible.
#[derive(Clone, Copy, Debug)]
pub struct Feature {
    pub name: &'static str,
    pub available: bool,
    pub note: &'static str,
}

#[derive(Clone, Copy, Debug)]
pub struct Game {
    /// Identificador estable: nombra el perfil y las carpetas de datos.
    pub id: &'static str,
    pub name: &'static str,
    pub short: &'static str,
    pub tagline: &'static str,
    /// Version del juego con la que se ha probado el kit.
    pub tested_version: &'static str,
    /// SHA-256 del `Data/Scripts.rxdata` con el que se ha probado.
    pub tested_scripts: &'static [&'static str],
    pub features: &'static [Feature],
    /// Como abrir el menu Online dentro del juego.
    pub open_menu: &'static str,
    /// Fondo y logo, relativos a la carpeta del juego, por orden de preferencia.
    pub backgrounds: &'static [&'static str],
    pub logos: &'static [&'static str],
    /// El fondo tiene figuras a los lados: el logo va en el centro.
    pub logo_centered: bool,
    /// Portada vertical incluida en la aplicacion, si la hay.
    pub cover: Option<&'static [u8]>,
    /// Color de acento (RGB) para la interfaz.
    pub accent: [u8; 3],
    /// Devuelve true si la carpeta es de este juego.
    pub matches: fn(&Probe) -> bool,
    /// Version del juego leida de sus datos, si la declara.
    pub read_version: fn(&Path) -> Option<String>,
    /// El kit que trae el lanzador.
    pub payload: fn() -> Payload,
    /// Prefijo del kit publicado en GitHub Releases, si este juego lo tiene.
    pub release_kit: Option<&'static str>,
}

impl PartialEq for Game {
    fn eq(&self, other: &Self) -> bool {
        self.id == other.id
    }
}

pub static STANDARD_FEATURES: [Feature; 5] = [
    Feature { name: "Intercambios", available: true, note: "Con copia de la partida antes de cada cambio" },
    Feature { name: "Combates", available: true, note: "Individuales, con nivel a elegir" },
    Feature { name: "Combate aleatorio", available: false, note: "No disponible en este juego" },
    Feature { name: "Por Internet", available: true, note: "Con dos códigos que os pasáis por chat" },
    Feature { name: "En casa o Tailscale", available: true, note: "Por dirección IP" },
];

pub fn all() -> &'static [Game] {
    static ALL: [Game; 12] = [
        z::GAME,
        anil::GAME,
        opalo::GAME,
        unbreakable::GAME,
        awakening::GAME,
        panteon::GAME,
        reminiscencia::GAME,
        iliada::GAME,
        consonancia::GAME,
        compact::GAME,
        atlas::GAME,
        azabache::GAME,
    ];
    &ALL
}

pub fn by_id(id: &str) -> Option<&'static Game> {
    all().iter().find(|g| g.id == id)
}

/// Lo que se lee de una carpeta candidata para reconocer el juego.
#[derive(Debug, Default)]
pub struct Probe {
    /// `Title=` de `Game.ini`, en minusculas y sin tildes.
    pub title: String,
    /// `windowTitle` de `mkxp.json`, igual de normalizado.
    pub window_title: String,
}

/// Ejecutable con el que se abre el juego. La mayoria usa `Game.exe`; algunos
/// renombran el suyo (Reminiscencia.exe) o traen un mkxp alternativo
/// (Gamemkxp.exe en Awakening, que es el que arranca bien bajo Wine).
pub fn executable_path(dir: &Path) -> Option<PathBuf> {
    if cfg!(target_os = "linux") && dir.join("Gamemkxp.exe").is_file() {
        return Some(dir.join("Gamemkxp.exe"));
    }
    if dir.join("Game.exe").is_file() {
        return Some(dir.join("Game.exe"));
    }
    let title = ini_title(dir).map(|t| t.to_lowercase());
    let mut candidates = Vec::new();
    if let Ok(entries) = fs::read_dir(dir) {
        for entry in entries.flatten() {
            let path = entry.path();
            if path.extension().and_then(|e| e.to_str()).is_some_and(|e| e.eq_ignore_ascii_case("exe")) {
                candidates.push(path);
            }
        }
    }
    if let Some(title) = title
        && let Some(found) = candidates
            .iter()
            .find(|p| p.file_stem().and_then(|s| s.to_str()).is_some_and(|s| s.to_lowercase() == title))
    {
        return Some(found.clone());
    }
    const SKIP: &[&str] = &[
        "animmaker.exe",
        "gameold.exe",
        "game-joiplay.exe",
        "game_joyplay.exe",
        "extendtext.exe",
        "positioner.exe",
        "gamemkxp.exe",
        "gamealter.exe",
    ];
    let usable: Vec<PathBuf> = candidates
        .into_iter()
        .filter(|p| p.file_name().and_then(|n| n.to_str()).is_some_and(|n| !SKIP.contains(&n.to_lowercase().as_str())))
        .collect();
    if usable.len() == 1 {
        return usable.into_iter().next();
    }
    None
}

/// Carpeta de un juego de RPG Maker con motor mkxp-z.
pub fn looks_like_game(dir: &Path) -> bool {
    let data = dir.join("Data");
    executable_path(dir).is_some()
        && dir.join("mkxp.json").is_file()
        && (data.join("Scripts.rxdata").is_file() || data.join("Scripts").is_dir() || data.join("export").is_dir())
}

/// Que juego compatible hay en `dir`.
pub fn identify(dir: &Path) -> Option<&'static Game> {
    if !looks_like_game(dir) {
        return None;
    }
    let probe = probe(dir);
    all().iter().find(|g| (g.matches)(&probe))
}

pub fn probe(dir: &Path) -> Probe {
    Probe {
        title: ini_title(dir).map(|t| fold(&t)).unwrap_or_default(),
        window_title: read_text(&dir.join("mkxp.json"), 64 * 1024)
            .and_then(|t| window_title(&t))
            .map(|t| fold(&t))
            .unwrap_or_default(),
    }
}

/// `Title=` de `Game.ini`: da nombre a la carpeta de partidas guardadas.
pub fn ini_title(dir: &Path) -> Option<String> {
    let text = read_text(&dir.join("Game.ini"), 64 * 1024)?;
    text.lines()
        .filter_map(|l| l.trim().split_once('='))
        .find(|(k, _)| k.trim().eq_ignore_ascii_case("Title"))
        .map(|(_, v)| v.trim().to_string())
        .filter(|v| !v.is_empty())
}

fn window_title(mkxp: &str) -> Option<String> {
    mkxp.lines()
        .map(str::trim)
        .filter(|l| !l.starts_with("//"))
        .find_map(|l| l.strip_prefix("\"windowTitle\""))
        .and_then(|rest| rest.split('"').nth(1))
        .map(str::to_string)
}

fn read_text(path: &Path, limit: u64) -> Option<String> {
    let mut bytes = Vec::new();
    fs::File::open(path).ok()?.take(limit).read_to_end(&mut bytes).ok()?;
    Some(match String::from_utf8(bytes) {
        Ok(text) => text,
        // Los .ini antiguos vienen en Windows-1252.
        Err(error) => error.into_bytes().into_iter().map(char::from).collect(),
    })
}

/// Minusculas sin tildes: "Pokémon Añil" -> "pokemon anil".
pub fn fold(text: &str) -> String {
    text.chars()
        .flat_map(char::to_lowercase)
        .map(|c| match c {
            'á' | 'à' | 'ä' => 'a',
            'é' | 'è' | 'ë' => 'e',
            'í' | 'ì' | 'ï' => 'i',
            'ó' | 'ò' | 'ö' => 'o',
            'ú' | 'ù' | 'ü' => 'u',
            'ñ' => 'n',
            other => other,
        })
        .collect()
}

/// True si `name` aparece como palabra completa al principio del titulo:
/// "pokemon z" vale para "pokemon z 2.19" pero no para "pokemon zafiro".
pub fn title_starts_with(title: &str, name: &str) -> bool {
    title.strip_prefix(name).is_some_and(|rest| !rest.starts_with(char::is_alphanumeric))
}

/// Primer archivo existente de la lista, dentro de la carpeta del juego.
pub fn first_existing(dir: &Path, candidates: &[&str]) -> Option<PathBuf> {
    candidates.iter().map(|rel| dir.join(rel)).find(|p| p.is_file())
}

fn hash_tree(dir: &Path) -> Option<String> {
    fn visit(root: &Path, dir: &Path, files: &mut Vec<(String, PathBuf)>) -> Option<()> {
        for entry in fs::read_dir(dir).ok()? {
            let entry = entry.ok()?;
            let path = entry.path();
            if path.is_dir() {
                visit(root, &path, files)?;
            } else if path.is_file() {
                let rel = path.strip_prefix(root).ok()?.to_string_lossy().replace('\\', "/");
                files.push((rel, path));
            }
        }
        Some(())
    }
    let mut files = Vec::new();
    visit(dir, dir, &mut files)?;
    files.sort_by(|a, b| a.0.cmp(&b.0));
    let mut bytes = Vec::new();
    for (rel, path) in files {
        bytes.extend_from_slice(rel.as_bytes());
        bytes.push(0);
        bytes.extend_from_slice(&fs::read(path).ok()?);
        bytes.push(0);
    }
    Some(sha256_hex(&bytes))
}

/// Huella de los scripts del juego. Algunos juegos traen los scripts en una
/// carpeta (`Data/Scripts` o `Data/export`) y un `Scripts.rxdata` diminuto que
/// solo los carga; se hashea la carpeta entera en ese caso.
pub fn scripts_hash(dir: &Path) -> Option<String> {
    let data = dir.join("Data");
    let path = data.join("Scripts.rxdata");
    let size = fs::metadata(&path).ok().map(|m| m.len());
    // Scripts.rxdata diminuto = cargador que lee una carpeta de scripts.
    let tiny_loader = size.is_none_or(|n| n < 4096);
    if tiny_loader {
        for sub in ["Scripts", "export"] {
            let folder = data.join(sub);
            if folder.is_dir() {
                return hash_tree(&folder);
            }
        }
    }
    let size = size?;
    if size > 64 * 1024 * 1024 {
        return None;
    }
    Some(sha256_hex(&fs::read(path).ok()?))
}

/// Resultado de comparar la copia del jugador con la probada.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Compatibility {
    pub verified: bool,
    pub version: Option<String>,
}

pub fn compatibility(game: &Game, dir: &Path) -> Option<Compatibility> {
    let hash = scripts_hash(dir)?;
    Some(Compatibility { verified: game.tested_scripts.contains(&hash.as_str()), version: (game.read_version)(dir) })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::{TempDir, fake_game};

    #[test]
    fn each_game_is_recognised_by_its_titles() {
        let tmp = TempDir::new("identify");
        let z = fake_game(tmp.path(), "z", "Pokemon Z", "Pokemon Z");
        let anil = fake_game(tmp.path(), "anil", "Pokemon Anil", "Pokémon Añil 4.0");
        let copy = fake_game(tmp.path(), "copy", "Pokemon Z TradeA", "Pokemon Z");
        let other = fake_game(tmp.path(), "other", "Pokemon Zafiro", "Pokemon Zafiro");
        assert_eq!(identify(&z).map(|g| g.id), Some("pokemon-z"));
        assert_eq!(identify(&anil).map(|g| g.id), Some("pokemon-anil"));
        assert_eq!(identify(&copy).map(|g| g.id), Some("pokemon-z"));
        assert_eq!(identify(&other), None);
        assert_eq!(identify(tmp.path()), None);
    }

    #[test]
    fn ids_are_unique_and_every_game_has_a_kit() {
        let games = all();
        assert_eq!(games.len(), 12);
        for (i, game) in games.iter().enumerate() {
            assert!(games[..i].iter().all(|other| other.id != game.id), "{}", game.id);
            assert!(!(game.payload)().files.is_empty(), "{}", game.id);
        }
    }

    #[test]
    fn recognizes_the_ten_spanish_games_by_title() {
        let cases = [
            ("opalo", "Pokemon Opalo", "pokemon-opalo"),
            ("ubt", "Pokémon Unbreakable Ties", "pokemon-unbreakable-ties"),
            ("awak", "Pokemon Awakening", "pokemon-awakening"),
            ("panteon", "Pokemon Panteon", "pokemon-panteon"),
            ("remin", "Reminiscencia", "pokemon-reminiscencia"),
            ("iliada", "Pokemon Iliada", "pokemon-iliada"),
            ("conso", "Pokemon Consonancia", "pokemon-consonancia"),
            ("compact", "Pokemon Compact", "pokemon-compact"),
            ("atlas", "Pokemon Atlas", "pokemon-atlas"),
            ("azabache", "Pokemon Azabache", "pokemon-azabache"),
        ];
        let tmp = TempDir::new("identify-hispano");
        for (folder, title, id) in cases {
            let dir = fake_game(tmp.path(), folder, title, title);
            assert_eq!(identify(&dir).map(|g| g.id), Some(id), "{title}");
        }
    }
}
