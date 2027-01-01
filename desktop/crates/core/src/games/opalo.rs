//! Pokémon Ópalo (fangame hispano, Essentials).

use std::path::Path;

use super::{Game, Probe, title_starts_with};
use crate::payload::{KIT_FILES, Payload};

pub const GAME: Game = Game {
    id: "pokemon-opalo",
    name: "Pokémon Ópalo",
    short: "Ópalo",
    tagline: "Un western en dos regiones, completo en español",
    tested_version: "2.11",
    tested_scripts: &["384af9e9a0ecc30285c4c9a22aecfca0784d2c5f42fe6b5a67cb86df62d24630"],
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
    accent: [0xc9, 0x8a, 0x2b],
    matches,
    read_version,
    payload: || Payload::embedded(KIT_FILES),
    release_kit: None,
};

fn matches(probe: &Probe) -> bool {
    title_starts_with(&probe.title, "pokemon opalo") || title_starts_with(&probe.window_title, "pokemon opalo")
}

/// Version publicada del juego (los scripts no la declaran de forma fiable).
fn read_version(_: &Path) -> Option<String> {
    Some("2.11".to_string())
}
