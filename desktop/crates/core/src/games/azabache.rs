//! Pokémon Azabache (fangame hispano, Essentials).

use std::path::Path;

use super::{Game, Probe, title_starts_with};
use crate::payload::{KIT_FILES, Payload};

pub const GAME: Game = Game {
    id: "pokemon-azabache",
    name: "Pokémon Azabache",
    short: "Azabache",
    tagline: "La región de Léter y sus misterios (Beta 2.06)",
    tested_version: "2.06",
    tested_scripts: &["0057f9ca67cf0c97d386076234e42c7e262f023656db54486eb80865274e52ef"],
    features: &super::STANDARD_FEATURES,
    open_menu: "Carga tu partida y pulsa F7 para abrir el menú Online.",
    backgrounds: &[
        "Graphics/Titles/title.png",
        "Graphics/Titles/Title.png",
        "Graphics/Titles/splash.png",
        "Graphics/Titles/armaTitulo.png",
    ],
    logos: &[],
    logo_centered: true,
    cover: None,
    accent: [0x3c, 0x3f, 0x58],
    matches,
    read_version,
    payload: || Payload::embedded(KIT_FILES),
    release_kit: None,
};

fn matches(probe: &Probe) -> bool {
    title_starts_with(&probe.title, "pokemon azabache") || title_starts_with(&probe.window_title, "pokemon azabache")
}

/// Version publicada del juego (los scripts no la declaran de forma fiable).
fn read_version(_: &Path) -> Option<String> {
    Some("2.06".to_string())
}
