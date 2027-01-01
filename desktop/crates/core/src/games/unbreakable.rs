//! Pokémon Unbreakable Ties (fangame hispano, Essentials).

use std::path::Path;

use super::{Game, Probe, title_starts_with};
use crate::payload::{KIT_FILES, Payload};

pub const GAME: Game = Game {
    id: "pokemon-unbreakable-ties",
    name: "Pokémon Unbreakable Ties",
    short: "Unbreakable Ties",
    tagline: "Aventura hispana en la región de Akebia (Essentials v19.1)",
    tested_version: "4.9.1",
    tested_scripts: &["7de01f83971297845ea67c9e3d75f83dfb4cff1524fb67d4921740357129085a"],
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
    accent: [0x63, 0x9e, 0x5a],
    matches,
    read_version,
    payload: || Payload::embedded(KIT_FILES),
    release_kit: None,
};

fn matches(probe: &Probe) -> bool {
    title_starts_with(&probe.title, "pokemon unbreakable ties")
        || title_starts_with(&probe.window_title, "pokemon unbreakable ties")
}

/// Version publicada del juego (los scripts no la declaran de forma fiable).
fn read_version(_: &Path) -> Option<String> {
    Some("4.9.1".to_string())
}
