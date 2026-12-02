//! Incrusta en el binario los kits del mod: el de Pokemon Z sale de `dist/P2P`
//! del repositorio y el de Anil de `desktop/payloads/anil/P2P`.

use std::env;
use std::fs;
use std::path::{Path, PathBuf};

fn walk(root: &Path, dir: &Path, out: &mut Vec<(String, PathBuf)>) {
    println!("cargo:rerun-if-changed={}", dir.display());
    let entries = fs::read_dir(dir).unwrap_or_else(|e| panic!("no se puede leer {}: {e}", dir.display()));
    for entry in entries {
        let path = entry.expect("entrada de directorio").path();
        if path.is_dir() {
            walk(root, &path, out);
            continue;
        }
        let ext = path.extension().and_then(|e| e.to_str()).unwrap_or("");
        if ext != "rb" && ext != "png" {
            continue;
        }
        println!("cargo:rerun-if-changed={}", path.display());
        let rel = path.strip_prefix(root).expect("ruta dentro del kit");
        let rel = rel.components().map(|c| c.as_os_str().to_string_lossy()).collect::<Vec<_>>().join("/");
        out.push((rel, path));
    }
}

fn main() {
    let manifest = PathBuf::from(env::var("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR"));
    let out = PathBuf::from(env::var("OUT_DIR").expect("OUT_DIR"));
    let mut code = String::new();
    for (name, rel) in [("Z_FILES", "../../../dist/P2P"), ("ANIL_FILES", "../../payloads/anil/P2P")] {
        let root = manifest.join(rel);
        let mut files = Vec::new();
        walk(&root, &root, &mut files);
        assert!(!files.is_empty(), "el kit {} esta vacio", root.display());
        files.sort();
        code.push_str(&format!("pub static {name}: &[(&str, &[u8])] = &[\n"));
        for (rel, abs) in files {
            code.push_str(&format!("    ({rel:?}, include_bytes!({:?}) as &[u8]),\n", abs.display().to_string()));
        }
        code.push_str("];\n");
    }
    fs::write(out.join("payloads.rs"), code).expect("escribir payloads.rs");
}
