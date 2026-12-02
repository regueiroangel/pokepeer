//! PokePeer Desktop: lanzador de PokePeer para varios juegos.

#![forbid(unsafe_code)]
// En Windows la version publicada no abre una consola detras de la ventana.
#![cfg_attr(all(windows, not(debug_assertions), not(feature = "tooling")), windows_subsystem = "windows")]

mod art;
mod bus;
mod icons;
mod scenes;
mod state;
mod theme;
mod views;
mod widgets;

#[cfg(test)]
mod tests;

use std::time::Duration;

use pokepeer_core::selfinstall::{self, APP_ID, Places};
use pokepeer_core::store::Store;
use pokepeer_core::update;
use rune::{App, AppSpec, CpuFirst};

use crate::state::{APP_VERSION, RESTART_AFTER, State, color_scheme};

/// Opciones de Rune para generar capturas sin abrir ventana.
const HEADLESS: [&str; 8] =
    ["--snap", "--tree", "--script", "--list-scenes", "--strip", "--video", "--trace", "--list-windows"];

fn headless() -> bool {
    std::env::args().any(|a| HEADLESS.iter().any(|h| a == *h || a.starts_with(&format!("{h}="))))
}

fn boot() -> State {
    State::new(Store::new(Store::default_root()), headless())
}

/// Tras actualizarse, la copia nueva espera a que la anterior termine para no
/// toparse con su ventana unica.
fn wait_for_previous() {
    let Some(pid) = std::env::var(RESTART_AFTER).ok().and_then(|v| v.parse::<u32>().ok()) else { return };
    if cfg!(target_os = "linux") {
        let proc = std::path::PathBuf::from(format!("/proc/{pid}"));
        for _ in 0..100 {
            if !proc.exists() {
                return;
            }
            std::thread::sleep(Duration::from_millis(100));
        }
    } else {
        std::thread::sleep(Duration::from_millis(1500));
    }
}

fn main() {
    let first = std::env::args().nth(1).unwrap_or_default();
    match first.as_str() {
        "--version" => {
            println!("PokePeer Desktop {APP_VERSION}");
            return;
        }
        // Lo llama "Aplicaciones instaladas" de Windows.
        "--desinstalar" => {
            let result = Places::for_user().map(|p| selfinstall::uninstall(&p));
            std::process::exit(i32::from(!matches!(result, Some(Ok(())))));
        }
        _ => {}
    }
    wait_for_previous();
    let quiet = headless();
    if !quiet {
        // Una sola ventana: abrirlo otra vez trae la que ya hay.
        if !rune::single_instance(APP_ID) {
            return;
        }
        if let Ok(exe) = std::env::current_exe() {
            update::clean_previous(&exe);
        }
    }
    let theme = Store::new(Store::default_root()).settings().value.theme;
    let spec = AppSpec {
        min_size: Some((900.0, 620.0)),
        scenes: scenes::ALL,
        setup: Some(|s: &mut State, waker| {
            s.bus.set_waker(waker);
            s.start();
        }),
        poll: Some(|s, _, _| s.pump()),
        ..AppSpec::new("PokePeer", (1100.0, 740.0), boot, views::view)
    };
    App::new(spec)
        .app_id(APP_ID)
        // Un instalador no necesita la GPU: asi usa la mitad de memoria y
        // arranca sin compilar sombreadores.
        .cpu_first(CpuFirst::Only)
        .color_scheme(color_scheme(theme))
        // Al volver a la ventana se releen los juegos: se pueden haber movido,
        // actualizado o instalado a mano.
        .on_focus(|s, focused, _| {
            if focused && !s.headless {
                s.refresh_all();
            }
        })
        .run();
}
