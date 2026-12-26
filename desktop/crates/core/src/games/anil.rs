//! Pokemon Anil (Essentials v21.1, mkxp-z 2.4.2).

use std::fs;
use std::io::Read;
use std::path::Path;

use flate2::read::ZlibDecoder;

use super::{Feature, Game, Probe, title_starts_with};
use crate::payload::{KIT_FILES, Payload};

pub const GAME: Game = Game {
    id: "pokemon-anil",
    name: "Pokémon Añil",
    short: "Añil",
    tagline: "Intercambios y combates con la tecla F7",
    tested_version: "4.1.1",
    tested_scripts: &["e276de98e8ac8e8577968cd4b9c981cfb74e93c4dd598446cfcc219977f50831"],
    features: &[
        Feature { name: "Intercambios", available: true, note: "Con copia de la partida antes de cada cambio" },
        Feature { name: "Combates", available: true, note: "Individuales, con nivel a elegir" },
        Feature { name: "Combate aleatorio", available: true, note: "6 Pokémon al azar a nivel 50" },
        Feature { name: "Por Internet", available: true, note: "Con dos códigos que os pasáis por chat" },
        Feature { name: "En casa o Tailscale", available: true, note: "Por dirección IP" },
    ],
    open_menu: "Carga tu partida y, en el mapa, pulsa F7 para abrir el menú Online.",
    backgrounds: &["Graphics/Titles/title.png", "Graphics/Pictures/fondoIntro.png"],
    logos: &["Graphics/Titles/logo1.png"],
    logo_centered: true,
    cover: Some(include_bytes!("../../../../assets/portada-anil.jpg")),
    accent: [0x4c, 0x7d, 0xff],
    matches,
    read_version,
    payload: || Payload::embedded(KIT_FILES),
    release_kit: None,
};

fn matches(probe: &Probe) -> bool {
    ["pokemon anil", "polemon anil"]
        .iter()
        .any(|name| title_starts_with(&probe.window_title, name) || title_starts_with(&probe.title, name))
}

/// Lee `Settings::GAME_VERSION` de `Data/Scripts.rxdata`: cada script va
/// comprimido con zlib dentro de un Marshal de Ruby.
fn read_version(dir: &Path) -> Option<String> {
    let data = fs::read(dir.join("Data").join("Scripts.rxdata")).ok()?;
    version_in_scripts(&data)
}

pub(crate) fn version_in_scripts(data: &[u8]) -> Option<String> {
    let mut i = 0;
    while i + 2 <= data.len() {
        // Cabecera zlib habitual: 0x78 y un segundo byte multiplo de 31.
        if data[i] == 0x78 && (0x7800 + u32::from(data[i + 1])).is_multiple_of(31) {
            let mut source = Vec::new();
            let mut decoder = ZlibDecoder::new(&data[i..]);
            if (&mut decoder).take(4 * 1024 * 1024).read_to_end(&mut source).is_ok() {
                if let Some(version) = assigned_version(&source) {
                    return Some(version);
                }
                i += (decoder.total_in() as usize).max(1);
                continue;
            }
        }
        i += 1;
    }
    None
}

fn assigned_version(source: &[u8]) -> Option<String> {
    let text = String::from_utf8_lossy(source);
    text.lines().find_map(|line| {
        let rest = line.trim_start().strip_prefix("GAME_VERSION")?.trim_start().strip_prefix('=')?;
        let value = rest.split(['"', '\'']).nth(1)?;
        (!value.is_empty() && value.len() <= 20).then(|| value.to_string())
    })
}

#[cfg(test)]
mod tests {
    use std::io::Write;

    use flate2::Compression;
    use flate2::write::ZlibEncoder;

    use super::*;

    fn zlib(text: &str) -> Vec<u8> {
        let mut encoder = ZlibEncoder::new(Vec::new(), Compression::default());
        encoder.write_all(text.as_bytes()).unwrap();
        encoder.finish().unwrap()
    }

    #[test]
    fn finds_the_version_among_compressed_scripts() {
        let mut data = vec![0x04, 0x08, b'[', 0x07];
        data.extend(zlib("class Scene_Map\nend\n"));
        data.extend(b"\"\x0dSettings");
        data.extend(zlib("module Settings\n  GAME_VERSION = \"4.1.1\"\nend\n"));
        assert_eq!(version_in_scripts(&data).as_deref(), Some("4.1.1"));
        assert_eq!(version_in_scripts(&zlib("x = 1")), None);
        assert_eq!(version_in_scripts(b"basura x\x9c sin comprimir"), None);
    }
}
