//! Pokémon Consonancia (fangame hispano, Essentials).

use std::path::Path;

use super::{Game, Probe, title_starts_with};
use crate::payload::{KIT_FILES, Payload};

pub const GAME: Game = Game {
    id: "pokemon-consonancia",
    name: "Pokémon Consonancia",
    short: "Consonancia",
    tagline: "Pasio, gacha y combates al estilo Pokémon Masters",
    tested_version: "1.0.0",
    tested_scripts: &["d6f5f7104614505d5c049733c9d3af5871af927f38931edf59667795011c998d"],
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
    accent: [0x45, 0x7b, 0xc9],
    matches,
    read_version,
    payload: || Payload::embedded(KIT_FILES),
    release_kit: None,
};

fn matches(probe: &Probe) -> bool {
    title_starts_with(&probe.title, "pokemon consonancia")
        || title_starts_with(&probe.window_title, "pokemon consonancia")
}

/// Version publicada del juego (los scripts no la declaran de forma fiable).
fn read_version(_: &Path) -> Option<String> {
    Some("1.0.0".to_string())
}
