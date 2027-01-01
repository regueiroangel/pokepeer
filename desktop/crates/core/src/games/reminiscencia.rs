//! Pokémon Reminiscencia (fangame hispano, Essentials).

use std::path::Path;

use super::{Game, Probe, title_starts_with};
use crate::payload::{KIT_FILES, Payload};

pub const GAME: Game = Game {
    id: "pokemon-reminiscencia",
    name: "Pokémon Reminiscencia",
    short: "Reminiscencia",
    tagline: "Roguelike Pokémon con DLC, completo en español",
    tested_version: "2.3",
    tested_scripts: &["b27459b1eb653ced91c7df62c7acb0d4dde67dbb870c67a9773c70556f60d3bd"],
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
    accent: [0x3e, 0xa7, 0xa0],
    matches,
    read_version,
    payload: || Payload::embedded(KIT_FILES),
    release_kit: None,
};

fn matches(probe: &Probe) -> bool {
    title_starts_with(&probe.title, "reminiscencia")
        || title_starts_with(&probe.window_title, "reminiscencia")
        || title_starts_with(&probe.title, "pokemon reminiscencia")
        || title_starts_with(&probe.window_title, "pokemon reminiscencia")
}

/// Version publicada del juego (los scripts no la declaran de forma fiable).
fn read_version(_: &Path) -> Option<String> {
    Some("2.3".to_string())
}
