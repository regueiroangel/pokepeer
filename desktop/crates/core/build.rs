//! Incrusta en el binario el kit del mod, tal cual sale de `src/`: los dos
//! cargadores y `p2p/*.rb` van juntos en la carpeta `P2P\` del juego, y el arte
//! de `gfx/` en `P2P\gfx\`. Pokemon Z y Anil instalan el mismo kit.

use std::env;
use std::fs;
use std::path::{Path, PathBuf};

/// Los `.rb` y `.png` de una carpeta, sin entrar en subcarpetas.
fn collect(dir: &Path, prefix: &str, out: &mut Vec<(String, PathBuf)>) {
    println!("cargo:rerun-if-changed={}", dir.display());
    let entries = fs::read_dir(dir).unwrap_or_else(|e| panic!("no se puede leer {}: {e}", dir.display()));
    for entry in entries {
        let path = entry.expect("entrada de directorio").path();
        let ext = path.extension().and_then(|e| e.to_str()).unwrap_or("");
        if !path.is_file() || (ext != "rb" && ext != "png") {
            continue;
        }
        println!("cargo:rerun-if-changed={}", path.display());
        let name = path.file_name().expect("archivo sin nombre").to_string_lossy();
        out.push((format!("{prefix}{name}"), path));
    }
}

fn main() {
    let manifest = PathBuf::from(env::var("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR"));
    let out = PathBuf::from(env::var("OUT_DIR").expect("OUT_DIR"));
    let src = manifest.join("../../../src");
    let mut files = Vec::new();
    collect(&src, "", &mut files);
    collect(&src.join("p2p"), "", &mut files);
    collect(&src.join("gfx"), "gfx/", &mut files);
    assert!(!files.is_empty(), "el kit {} esta vacio", src.display());
    files.sort();
    let mut code = String::from("pub static KIT_FILES: &[(&str, &[u8])] = &[\n");
    for (rel, abs) in files {
        code.push_str(&format!("    ({rel:?}, include_bytes!({:?}) as &[u8]),\n", abs.display().to_string()));
    }
    code.push_str("];\n");
    fs::write(out.join("payloads.rs"), code).expect("escribir payloads.rs");
}
