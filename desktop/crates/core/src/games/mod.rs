//! Juegos compatibles. Cada uno es un modulo independiente que sabe reconocer
//! su instalacion, que kit instalar y como se usa. Para anadir un juego: crear
//! su archivo, definir un [`Game`] y sumarlo a [`all`].

pub mod anil;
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

pub fn all() -> &'static [Game] {
    static ALL: [Game; 2] = [z::GAME, anil::GAME];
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

/// Carpeta de un juego de RPG Maker con motor mkxp-z.
pub fn looks_like_game(dir: &Path) -> bool {
    dir.join("Game.exe").is_file()
        && dir.join("mkxp.json").is_file()
        && dir.join("Data").join("Scripts.rxdata").is_file()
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

/// Huella de los scripts del juego.
pub fn scripts_hash(dir: &Path) -> Option<String> {
    let path = dir.join("Data").join("Scripts.rxdata");
    let size = fs::metadata(&path).ok()?.len();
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
        assert_ne!(games[0].id, games[1].id);
        for game in games {
            assert!(!(game.payload)().files.is_empty(), "{}", game.id);
        }
    }
}
