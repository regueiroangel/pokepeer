//! Pokémon Ilíada (fangame hispano, Essentials).

use std::path::Path;

use super::{Game, Probe, title_starts_with};
use crate::payload::{KIT_FILES, Payload};

pub const GAME: Game = Game {
    id: "pokemon-iliada",
    name: "Pokémon Ilíada",
    short: "Ilíada",
    tagline: "Mundo abierto en Yhurel sobre La Base de Sky",
    tested_version: "1.2",
    tested_scripts: &["5735dbb68ccb14480418e6afc4d6076c5b209897e6b60e88f7d089efcf51fa41"],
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
    accent: [0xb9, 0x4a, 0x37],
    matches,
    read_version,
    payload: || Payload::embedded(KIT_FILES),
    release_kit: None,
};

fn matches(probe: &Probe) -> bool {
    title_starts_with(&probe.title, "pokemon iliada") || title_starts_with(&probe.window_title, "pokemon iliada")
}

/// Version publicada del juego (los scripts no la declaran de forma fiable).
fn read_version(_: &Path) -> Option<String> {
    Some("1.2".to_string())
}
