//! Los archivos del mod que se instalan en un juego.

use std::borrow::Cow;

use crate::version::Version;

include!(concat!(env!("OUT_DIR"), "/payloads.rs"));

#[derive(Clone, Debug)]
pub struct PayloadFile {
    /// Ruta relativa dentro de `P2P/`, con `/`.
    pub name: Cow<'static, str>,
    pub bytes: Cow<'static, [u8]>,
}

#[derive(Clone, Debug)]
pub struct Payload {
    pub version: Version,
    pub files: Vec<PayloadFile>,
}

impl Payload {
    pub fn embedded(table: &'static [(&'static str, &'static [u8])]) -> Payload {
        let files: Vec<PayloadFile> = table
            .iter()
            .map(|(name, bytes)| PayloadFile { name: Cow::Borrowed(*name), bytes: Cow::Borrowed(*bytes) })
            .collect();
        Payload::from_files(files).expect("el kit incrustado declara su version")
    }

    /// Construye un kit comprobando que es instalable: trae la entrada de
    /// arranque y declara una version.
    pub fn from_files(files: Vec<PayloadFile>) -> Result<Payload, String> {
        for needed in ["p2p_preload.rb", "p2p_loader.rb", "protocol.rb", "runtime.rb"] {
            if !files.iter().any(|f| f.name == needed) {
                return Err(format!("al kit le falta {needed}"));
            }
        }
        let protocol = files.iter().find(|f| f.name == "protocol.rb").map(|f| f.bytes.as_ref()).unwrap_or_default();
        let version = mod_version(protocol).ok_or("el kit no declara su version")?;
        Ok(Payload { version, files })
    }

    pub fn file(&self, name: &str) -> Option<&PayloadFile> {
        self.files.iter().find(|f| f.name == name)
    }
}

/// Lee `MOD_VERSION = "..."` de `protocol.rb`.
pub fn mod_version(protocol_rb: &[u8]) -> Option<Version> {
    let text = String::from_utf8_lossy(protocol_rb);
    for line in text.lines() {
        let line = line.trim_start();
        if let Some(rest) = line.strip_prefix("MOD_VERSION") {
            let value = rest.split('"').nth(1)?;
            return Version::parse(value);
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn both_embedded_kits_are_installable() {
        let z = Payload::embedded(Z_FILES);
        let anil = Payload::embedded(ANIL_FILES);
        assert!(z.file("npc.rb").is_some());
        assert!(anil.file("anil.rb").is_some() && anil.file("game.rb").is_some());
        assert!(z.file("gfx/sky.png").is_some() && anil.file("gfx/sky.png").is_some());
        assert!(z.version >= Version::parse("0.4.0-beta.5").unwrap());
        assert!(anil.version >= Version::parse("0.4.0-beta.4").unwrap());
    }

    #[test]
    fn a_kit_without_the_boot_file_is_rejected() {
        let only = vec![PayloadFile { name: "protocol.rb".into(), bytes: Cow::Borrowed(b"MOD_VERSION = \"1.0\"") }];
        assert!(Payload::from_files(only).is_err());
    }
}
