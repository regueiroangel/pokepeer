//! Herramienta de desarrollo para probar la logica contra copias reales.
//!
//! ```sh
//! cargo run -p pokepeer-core --example diagnostico -- buscar
//! cargo run -p pokepeer-core --example diagnostico -- ver "D:\copia\Pokemon Z"
//! cargo run -p pokepeer-core --example diagnostico -- instalar "D:\copia\Pokemon Z"
//! cargo run -p pokepeer-core --example diagnostico -- quitar "D:\copia\Pokemon Z"
//! cargo run -p pokepeer-core --example diagnostico -- releases
//! ```

use std::path::PathBuf;
use std::sync::atomic::AtomicBool;
use std::time::Instant;

use pokepeer_core::{detect, games, install, update};

fn main() {
    let mut args = std::env::args().skip(1);
    let command = args.next().unwrap_or_default();
    let dir = args.next().map(PathBuf::from);
    let started = Instant::now();
    match command.as_str() {
        "buscar" => {
            let mut folders = 0;
            let found = detect::scan(
                &detect::default_roots(),
                detect::Limits::default(),
                &AtomicBool::new(false),
                &mut |_, n| folders = n,
                &mut |f| println!("{:>6.1}s {} {}", started.elapsed().as_secs_f32(), f.game.id, f.path.display()),
            );
            println!("{} juegos, {folders} carpetas, {:.1}s", found.len(), started.elapsed().as_secs_f32());
        }
        "ver" | "instalar" | "quitar" => {
            let dir = dir.expect("falta la carpeta del juego");
            let Some(game) = games::identify(&dir) else {
                println!("no es un juego compatible: {}", dir.display());
                std::process::exit(1);
            };
            let payload = (game.payload)();
            let result = match command.as_str() {
                "instalar" => install::install(game, &dir, &payload, &mut |p| {
                    println!("{:>3.0}% {}", p.fraction * 100.0, p.step.label())
                }),
                "quitar" => install::uninstall(game, &dir, &payload),
                _ => Ok(()),
            };
            if let Err(error) = result {
                println!("ERROR: {} | {} | {}", error.title(), error.advice(), error.detail());
                std::process::exit(1);
            }
            println!("juego: {} (kit {})", game.name, payload.version);
            println!("estado: {:?}", install::inspect(&dir, &payload));
            println!("compatibilidad: {:?}", games::compatibility(game, &dir));
        }
        "releases" => match update::fetch_releases() {
            Ok(releases) => {
                for game in games::all() {
                    if let Some(prefix) = game.release_kit {
                        let zero = pokepeer_core::version::Version::parse("0.0.0").expect("version");
                        match update::kit_update(&releases, prefix, &zero, true) {
                            Some(found) => {
                                println!(
                                    "{}: ultimo kit publicado {} ({} B)",
                                    game.name, found.version, found.asset.size
                                );
                                match update::download(&found.asset, 16 * 1024 * 1024)
                                    .and_then(|b| update::unpack_kit(&b))
                                {
                                    Ok(p) => println!(
                                        "  descargado y verificado: {} archivos, version {}",
                                        p.files.len(),
                                        p.version
                                    ),
                                    Err(e) => println!("  ERROR {e:?}"),
                                }
                            }
                            None => println!("{}: sin kits publicados", game.name),
                        }
                    }
                }
            }
            Err(error) => println!("ERROR {error:?}"),
        },
        _ => println!("uso: buscar | ver <dir> | instalar <dir> | quitar <dir> | releases"),
    }
}
