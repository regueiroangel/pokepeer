//! Pokémon Atlas (fangame hispano, Essentials).

use std::path::Path;

use super::{Game, Probe, title_starts_with};
use crate::payload::{KIT_FILES, Payload};

pub const GAME: Game = Game {
    id: "pokemon-atlas",
    name: "Pokémon Atlas",
    short: "Atlas",
    tagline: "La región de Ingháran y la Demo 2 en español",
    tested_version: "Demo 2 (2.0)",
    tested_scripts: &["849b2f6037dfc8c22c35bf7ac4f7c7c798554652a57173a271644f50cad81b07"],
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
    accent: [0x8b, 0x63, 0xc4],
    matches,
    read_version,
    payload: || Payload::embedded(KIT_FILES),
    release_kit: None,
};

fn matches(probe: &Probe) -> bool {
    title_starts_with(&probe.title, "pokemon atlas") || title_starts_with(&probe.window_title, "pokemon atlas")
}

/// Version publicada del juego (los scripts no la declaran de forma fiable).
fn read_version(_: &Path) -> Option<String> {
    Some("Demo 2 (2.0)".to_string())
}
