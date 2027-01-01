//! Pokémon Compact (fangame hispano, Essentials).

use std::path::Path;

use super::{Game, Probe, title_starts_with};
use crate::payload::{KIT_FILES, Payload};

pub const GAME: Game = Game {
    id: "pokemon-compact",
    name: "Pokémon Compact",
    short: "Compact",
    tagline: "Kanto y las Islas Sevii en una aventura compacta",
    tested_version: "1.2.2",
    tested_scripts: &["6ab26a11005bb5a034afd13bb7cfe3367811ac0513548dde805dcff65515856b"],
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
    accent: [0x4e, 0x93, 0x62],
    matches,
    read_version,
    payload: || Payload::embedded(KIT_FILES),
    release_kit: None,
};

fn matches(probe: &Probe) -> bool {
    title_starts_with(&probe.title, "pokemon compact") || title_starts_with(&probe.window_title, "pokemon compact")
}

/// Version publicada del juego (los scripts no la declaran de forma fiable).
fn read_version(_: &Path) -> Option<String> {
    Some("1.2.2".to_string())
}
