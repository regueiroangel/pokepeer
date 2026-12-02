//! Utilidades pequenas: escritura atomica y huellas.

use std::fs;
use std::io;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};

use sha2::{Digest, Sha256};

/// Escribe `bytes` en `path` pasando por un temporal del mismo directorio, para
/// que un corte a medias no deje el archivo a medias.
pub fn write_atomic(path: &Path, bytes: &[u8]) -> io::Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut name = path.file_name().map(|n| n.to_os_string()).unwrap_or_default();
    name.push(".pp-tmp");
    let tmp = path.with_file_name(name);
    fs::write(&tmp, bytes)?;
    match fs::rename(&tmp, path) {
        Ok(()) => Ok(()),
        Err(error) => {
            let _ = fs::remove_file(&tmp);
            Err(error)
        }
    }
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    hex(&Sha256::digest(bytes))
}

/// Huella de un archivo del mod. Los `.rb` se comparan sin `\r`, para que un
/// checkout con otros finales de linea no parezca una version distinta.
pub fn mod_file_hash(name: &str, bytes: &[u8]) -> String {
    if name.ends_with(".rb") {
        let clean: Vec<u8> = bytes.iter().copied().filter(|&b| b != b'\r').collect();
        sha256_hex(&clean)
    } else {
        sha256_hex(bytes)
    }
}

pub fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

pub fn unix_now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ruby_files_hash_the_same_with_either_line_ending() {
        assert_eq!(mod_file_hash("a.rb", b"x\r\ny\r\n"), mod_file_hash("a.rb", b"x\ny\n"));
        assert_ne!(mod_file_hash("a.png", b"x\r\n"), mod_file_hash("a.png", b"x\n"));
    }
}
