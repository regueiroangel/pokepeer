//! En el ejecutable de Windows pone el icono de PokePeer y sus datos de version,
//! tambien si se compila desde Linux (usa el `windres` de MinGW).

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    windows_resources();
}

fn windows_resources() {
    use std::{env, fs, path::PathBuf};

    if env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("windows") {
        return;
    }
    let manifest = PathBuf::from(env::var("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR"));
    let png_path = manifest.join("../../../docs/assets/logo-256.png");
    println!("cargo:rerun-if-changed={}", png_path.display());
    let png = fs::read(&png_path).expect("logo");
    // Un .ico con una sola imagen PNG de 256 px (valido desde Windows Vista).
    let mut ico = vec![0, 0, 1, 0, 1, 0, 0, 0, 0, 0, 1, 0, 32, 0];
    ico.extend_from_slice(&u32::try_from(png.len()).expect("tamano").to_le_bytes());
    ico.extend_from_slice(&22u32.to_le_bytes());
    ico.extend_from_slice(&png);
    let out = PathBuf::from(env::var("OUT_DIR").expect("OUT_DIR")).join("pokepeer.ico");
    fs::write(&out, ico).expect("escribir icono");
    let mut resource = winresource::WindowsResource::new();
    resource.set_icon(out.to_str().expect("ruta del icono"));
    resource.set("ProductName", "PokePeer");
    resource.set("FileDescription", "PokePeer - Juega con tus amigos");
    resource.set("LegalCopyright", "Proyecto de fans, no oficial");
    resource.compile().expect("recursos de Windows");
}
