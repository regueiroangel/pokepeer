//! Pokémon Panteón (fangame hispano, Essentials).

use std::path::Path;

use super::{Game, Probe, title_starts_with};
use crate::payload::{KIT_FILES, Payload};

pub const GAME: Game = Game {
    id: "pokemon-panteon",
    name: "Pokémon Panteón",
    short: "Panteón",
    tagline: "Mitos y leyendas en la región de Olimpia (Beta)",
    tested_version: "2.5.3",
    tested_scripts: &["ece852218278168117bd5a661dc87b8e9216c367554f29df311405b5e612d954"],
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
    accent: [0xd7, 0x9b, 0x30],
    matches,
    read_version,
    payload: || Payload::embedded(KIT_FILES),
    release_kit: None,
};

fn matches(probe: &Probe) -> bool {
    title_starts_with(&probe.title, "pokemon panteon") || title_starts_with(&probe.window_title, "pokemon panteon")
}

/// Version publicada del juego (los scripts no la declaran de forma fiable).
fn read_version(_: &Path) -> Option<String> {
    Some("2.5.3".to_string())
}
