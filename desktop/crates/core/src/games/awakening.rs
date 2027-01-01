//! Pokémon Awakening HD (fangame hispano, Essentials).

use std::path::Path;

use super::{Game, Probe, title_starts_with};
use crate::payload::{KIT_FILES, Payload};

pub const GAME: Game = Game {
    id: "pokemon-awakening",
    name: "Pokémon Awakening HD",
    short: "Awakening HD",
    tagline: "Orden o caos en Angard: fangame completo en español",
    tested_version: "2.0",
    tested_scripts: &["7a10f8cbd5994481b5fb0f74cb7b8f541969e567855e89753e238056abba64fa"],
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
    accent: [0x7d, 0x4f, 0xd8],
    matches,
    read_version,
    payload: || Payload::embedded(KIT_FILES),
    release_kit: None,
};

fn matches(probe: &Probe) -> bool {
    title_starts_with(&probe.title, "pokemon awakening") || title_starts_with(&probe.window_title, "pokemon awakening")
}

/// Version publicada del juego (los scripts no la declaran de forma fiable).
fn read_version(_: &Path) -> Option<String> {
    Some("2.0".to_string())
}
