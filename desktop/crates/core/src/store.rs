//! Ajustes y perfiles en disco. Cada juego guarda su configuracion en un
//! archivo propio, de modo que un perfil danado no arrastra a los demas.

use std::env;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};

use crate::util::write_atomic;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Theme {
    #[default]
    Dark,
    Light,
    System,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct Settings {
    pub theme: Theme,
    pub check_updates: bool,
    pub include_betas: bool,
    pub reduce_motion: bool,
    /// El asistente inicial ya se completo o se salto.
    pub welcomed: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Settings {
            theme: Theme::Dark,
            check_updates: true,
            // Hoy todas las versiones publicadas son de prueba.
            include_betas: true,
            reduce_motion: false,
            welcomed: false,
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct Profile {
    /// Carpeta del juego elegida.
    pub path: Option<PathBuf>,
    /// Otras copias encontradas.
    pub other_paths: Vec<PathBuf>,
}

#[derive(Clone, Debug)]
pub struct Store {
    root: PathBuf,
}

impl Store {
    pub fn new(root: impl Into<PathBuf>) -> Store {
        Store { root: root.into() }
    }

    /// La carpeta de datos de este usuario. `POKEPEER_HOME` la cambia (pruebas
    /// o instalacion portatil).
    pub fn default_root() -> PathBuf {
        if let Some(dir) = env::var_os("POKEPEER_HOME").filter(|d| !d.is_empty()) {
            return PathBuf::from(dir);
        }
        let base = if cfg!(windows) {
            env::var_os("APPDATA").map(PathBuf::from)
        } else {
            env::var_os("XDG_CONFIG_HOME")
                .map(PathBuf::from)
                .filter(|p| p.is_absolute())
                .or_else(|| home_dir().map(|h| h.join(".config")))
        };
        let name = if cfg!(windows) { "PokePeer" } else { "pokepeer" };
        base.unwrap_or_else(env::temp_dir).join(name)
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    /// Kits descargados de GitHub.
    pub fn kits_dir(&self, game: &str) -> PathBuf {
        self.root.join("kits").join(game)
    }

    pub fn downloads_dir(&self) -> PathBuf {
        self.root.join("descargas")
    }

    fn settings_path(&self) -> PathBuf {
        self.root.join("ajustes.json")
    }

    fn profile_path(&self, game: &str) -> PathBuf {
        self.root.join("perfiles").join(format!("{game}.json"))
    }

    pub fn settings(&self) -> Loaded<Settings> {
        load(&self.settings_path())
    }

    pub fn save_settings(&self, settings: &Settings) -> io::Result<()> {
        save(&self.settings_path(), settings)
    }

    pub fn profile(&self, game: &str) -> Loaded<Profile> {
        load(&self.profile_path(game))
    }

    pub fn save_profile(&self, game: &str, profile: &Profile) -> io::Result<()> {
        save(&self.profile_path(game), profile)
    }
}

pub fn home_dir() -> Option<PathBuf> {
    let key = if cfg!(windows) { "USERPROFILE" } else { "HOME" };
    env::var_os(key).filter(|v| !v.is_empty()).map(PathBuf::from)
}

#[derive(Clone, Debug, Default)]
pub struct Loaded<T> {
    pub value: T,
    /// El archivo estaba danado: se aparto a `.danado` y se usan los valores
    /// por defecto.
    pub recovered: bool,
}

fn load<T: DeserializeOwned + Default>(path: &Path) -> Loaded<T> {
    let Ok(bytes) = fs::read(path) else { return Loaded::default() };
    match serde_json::from_slice(&bytes) {
        Ok(value) => Loaded { value, recovered: false },
        Err(_) => {
            let mut aside = path.as_os_str().to_os_string();
            aside.push(".danado");
            let _ = fs::rename(path, aside);
            Loaded { value: T::default(), recovered: true }
        }
    }
}

fn save<T: Serialize>(path: &Path, value: &T) -> io::Result<()> {
    let bytes = serde_json::to_vec_pretty(value).map_err(io::Error::other)?;
    write_atomic(path, &bytes)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::TempDir;

    #[test]
    fn settings_and_profiles_persist_separately() {
        let tmp = TempDir::new("store");
        let store = Store::new(tmp.path());
        assert_eq!(store.settings().value, Settings::default());
        let settings = Settings { theme: Theme::Light, welcomed: true, ..Settings::default() };
        store.save_settings(&settings).unwrap();
        let z = Profile { path: Some("C:/juegos/z".into()), ..Profile::default() };
        store.save_profile("pokemon-z", &z).unwrap();
        assert_eq!(store.settings().value, settings);
        assert_eq!(store.profile("pokemon-z").value, z);
        assert_eq!(store.profile("pokemon-anil").value, Profile::default());
    }

    #[test]
    fn a_damaged_file_is_set_aside_and_defaults_are_used() {
        let tmp = TempDir::new("damaged");
        let store = Store::new(tmp.path());
        fs::write(tmp.path().join("ajustes.json"), "{ roto").unwrap();
        let loaded = store.settings();
        assert!(loaded.recovered);
        assert_eq!(loaded.value, Settings::default());
        assert!(tmp.path().join("ajustes.json.danado").exists());
    }

    #[test]
    fn unknown_and_missing_fields_are_tolerated() {
        let tmp = TempDir::new("forward");
        let store = Store::new(tmp.path());
        fs::write(tmp.path().join("ajustes.json"), r#"{"theme":"light","nuevo":1}"#).unwrap();
        let loaded = store.settings();
        assert!(!loaded.recovered);
        assert_eq!(loaded.value.theme, Theme::Light);
        assert!(loaded.value.check_updates);
    }
}
