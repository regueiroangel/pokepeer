//! Pokemon Z (RPG Maker XP, Essentials v16, mkxp-z 1.3.0).

use std::path::Path;

use super::{Feature, Game, Probe, title_starts_with};
use crate::payload::{KIT_FILES, Payload};

pub const GAME: Game = Game {
    id: "pokemon-z",
    name: "Pokémon Z",
    short: "Z",
    tagline: "Intercambios y combates desde el Centro Pokémon",
    tested_version: "2.19",
    tested_scripts: &["0d2fb0bc24bb5a69d6df8d8d7fc787a6dc804ceaff94209171394e5e0cc6abec"],
    features: &[
        Feature { name: "Intercambios", available: true, note: "Con copia de la partida antes de cada cambio" },
        Feature { name: "Combates", available: true, note: "Individuales, con nivel a elegir" },
        Feature { name: "Combate aleatorio", available: true, note: "6 Pokémon al azar a nivel 50" },
        Feature { name: "Por Internet", available: true, note: "Con dos códigos que os pasáis por chat" },
        Feature { name: "En casa o Tailscale", available: true, note: "Por dirección IP" },
    ],
    open_menu: "Entra en un Centro Pokémon, habla con la recepcionista de la izquierda y elige Online.",
    backgrounds: &["Graphics/Titles/armaTitulo.png", "Graphics/Titles/custom_background.png"],
    logos: &["Graphics/Titles/pokelogo.png"],
    logo_centered: false,
    cover: None,
    accent: [0xf2, 0xb5, 0x35],
    matches,
    read_version,
    payload: || Payload::embedded(KIT_FILES),
    release_kit: Some("pokepeer-kit-"),
};

fn matches(probe: &Probe) -> bool {
    title_starts_with(&probe.window_title, "pokemon z") || title_starts_with(&probe.title, "pokemon z")
}

/// Pokemon Z no declara su version en los scripts.
fn read_version(_: &Path) -> Option<String> {
    None
}
