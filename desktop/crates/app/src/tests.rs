//! Pruebas de la interfaz sin ventana: clics reales sobre el arbol de elementos
//! contra juegos de mentira en carpetas temporales.

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::Duration;

use pokepeer_core::detect::Found;
use pokepeer_core::games;
use pokepeer_core::install;
use pokepeer_core::store::{Profile, Settings, Store, Theme};
use pokepeer_core::update::{self, Asset, Release, UpdateError};
use rune::{Env, Runtime};

use crate::bus::Msg;
use crate::state::{AppUpdate, Page, Retry, State, Status, WizardStep};
use crate::views;

struct Sandbox(PathBuf);

impl Sandbox {
    fn new(tag: &str) -> Sandbox {
        static NEXT: AtomicU32 = AtomicU32::new(0);
        let n = NEXT.fetch_add(1, Ordering::Relaxed);
        let path = std::env::temp_dir().join(format!("pokepeer-ui-{}-{tag}-{n}", std::process::id()));
        let _ = fs::remove_dir_all(&path);
        fs::create_dir_all(&path).unwrap();
        Sandbox(path)
    }

    fn store(&self) -> Store {
        Store::new(self.0.join("datos"))
    }

    fn game(&self, folder: &str, title: &str) -> PathBuf {
        let dir = self.0.join(folder);
        fs::create_dir_all(dir.join("Data")).unwrap();
        fs::write(dir.join("Game.exe"), b"MZ").unwrap();
        fs::write(dir.join("Game.ini"), format!("[Game]\r\nTitle={title}\r\n")).unwrap();
        fs::write(dir.join("mkxp.json"), format!("{{\n    \"windowTitle\": \"{title}\",\n    \"vsync\": false\n}}\n"))
            .unwrap();
        fs::write(dir.join("Data").join("Scripts.rxdata"), b"scripts").unwrap();
        dir
    }

    /// Un usuario que ya paso el asistente y tiene Pokemon Z elegido.
    fn with_z(&self) -> PathBuf {
        let dir = self.game("Pokemon Z", "Pokemon Z Prueba PokePeer");
        let store = self.store();
        store.save_settings(&Settings { welcomed: true, ..Settings::default() }).unwrap();
        store.save_profile("pokemon-z", &Profile { path: Some(dir.clone()), ..Profile::default() }).unwrap();
        dir
    }
}

impl Drop for Sandbox {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

type Ui = Runtime<State>;

const SIZE: (f32, f32) = (1100.0, 1600.0);

fn open(store: Store) -> Ui {
    let mut ui = Runtime::new(State::new(store, true), views::view, SIZE, Env::new(true, 1.0));
    rest(&mut ui);
    ui
}

/// Avanza hasta que las animaciones terminan.
fn rest(ui: &mut Ui) {
    for _ in 0..90 {
        ui.frame(1.0 / 60.0);
    }
}

#[track_caller]
fn click(ui: &mut Ui, key: &str) {
    let (x, y) = ui.find(key).unwrap_or_else(|| panic!("no hay ningun elemento «{key}»"));
    ui.pointer_down(x, y);
    ui.pointer_up(x, y);
    rest(ui);
}

/// Procesa los mensajes de los hilos hasta que no quede ninguna tarea.
fn finish_tasks(ui: &mut Ui) {
    while ui.state.games.iter().any(|g| g.task.is_some()) {
        let msg = ui.state.bus.wait(Duration::from_secs(20)).expect("una tarea no termino");
        ui.update(move |s, _| s.apply(msg));
        ui.frame(1.0 / 60.0);
    }
    rest(ui);
}

fn z(ui: &Ui) -> Status {
    ui.state.games[0].status()
}

fn screen_text(ui: &Ui) -> String {
    ui.accessibility_json().to_string()
}

fn config(dir: &Path) -> String {
    fs::read_to_string(dir.join("mkxp.json")).unwrap()
}

#[test]
fn one_click_on_the_card_installs_the_game() {
    let sandbox = Sandbox::new("install");
    let dir = sandbox.with_z();
    let mut ui = open(sandbox.store());
    assert_eq!(z(&ui), Status::NotInstalled);
    assert!(screen_text(&ui).contains("Instalar PokePeer"));
    click(&mut ui, "card-pokemon-z");
    finish_tasks(&mut ui);
    assert_eq!(z(&ui), Status::Ready);
    assert!(config(&dir).contains("P2P/p2p_preload.rb"));
    assert!(screen_text(&ui).contains("Listo para jugar"));
    assert!(ui.state.toast.as_ref().is_some_and(|t| t.text.contains("listo")));
}

#[test]
fn removing_asks_first_and_then_restores_the_config() {
    let sandbox = Sandbox::new("remove");
    let dir = sandbox.with_z();
    let original = config(&dir);
    let mut ui = open(sandbox.store());
    click(&mut ui, "card-pokemon-z");
    finish_tasks(&mut ui);
    click(&mut ui, "details-pokemon-z");
    assert_eq!(ui.state.page, Page::Game(0));
    click(&mut ui, "remove");
    assert!(config(&dir) != original, "nada se quita sin confirmar");
    click(&mut ui, "dialog-cancel");
    assert!(ui.state.dialog.is_none());
    click(&mut ui, "remove");
    click(&mut ui, "confirm-remove");
    finish_tasks(&mut ui);
    assert_eq!(z(&ui), Status::NotInstalled);
    assert_eq!(config(&dir), original);
}

#[test]
fn a_failed_install_explains_what_to_do_and_can_be_retried() {
    let sandbox = Sandbox::new("failure");
    let dir = sandbox.with_z();
    let good = config(&dir);
    let mut ui = open(sandbox.store());
    // El archivo se estropea despues de abrir la aplicacion.
    fs::write(dir.join("mkxp.json"), "{ roto").unwrap();
    click(&mut ui, "card-pokemon-z");
    finish_tasks(&mut ui);
    click(&mut ui, "details-pokemon-z");
    let text = screen_text(&ui);
    assert!(text.contains("La configuración del juego está dañada"), "{text}");
    assert!(ui.find("retry").is_some() && ui.find("copy-report").is_some());
    fs::write(dir.join("mkxp.json"), good).unwrap();
    click(&mut ui, "retry");
    finish_tasks(&mut ui);
    assert_eq!(z(&ui), Status::Ready);
    assert!(ui.state.games[0].trouble.is_none());
}

#[test]
fn the_first_run_wizard_finds_installs_and_remembers() {
    let sandbox = Sandbox::new("wizard");
    let z_dir = sandbox.game("juegos/Pokemon Z", "Pokemon Z");
    let anil_dir = sandbox.game("juegos/Pokemon Anil", "Pokemon Anil");
    let mut ui = open(sandbox.store());
    assert!(ui.state.wizard.is_some(), "la primera vez sale el asistente");
    click(&mut ui, "wizard-start");
    assert!(ui.state.searching());
    // Sin ventana no se recorre el disco: se entregan los hallazgos.
    let found = [
        Found { game: games::by_id("pokemon-z").unwrap(), path: z_dir.clone() },
        Found { game: games::by_id("pokemon-anil").unwrap(), path: anil_dir.clone() },
    ];
    ui.update(move |s, _| {
        for f in found {
            s.apply(Msg::ScanFound(f));
        }
        s.apply(Msg::ScanDone);
    });
    rest(&mut ui);
    click(&mut ui, "wizard-next");
    finish_tasks(&mut ui);
    assert_eq!(ui.state.wizard.as_ref().map(|w| w.step), Some(WizardStep::Done));
    for (i, dir) in [&z_dir, &anil_dir].into_iter().enumerate() {
        let slot = &ui.state.games[i];
        assert_eq!(install::inspect(dir, &slot.payload).state, install::State::Ready, "{}", slot.def.name);
    }
    click(&mut ui, "wizard-finish");
    assert!(ui.state.wizard.is_none());
    let reopened = State::new(sandbox.store(), true);
    assert!(reopened.wizard.is_none(), "no vuelve a salir");
    assert_eq!(reopened.games[1].status(), Status::Ready);
}

#[test]
fn a_game_can_be_unticked_in_the_wizard() {
    let sandbox = Sandbox::new("untick");
    let z_dir = sandbox.game("Pokemon Z", "Pokemon Z");
    let anil_dir = sandbox.game("Pokemon Anil", "Pokemon Anil");
    let mut ui = open(sandbox.store());
    click(&mut ui, "wizard-start");
    let found = [
        Found { game: games::by_id("pokemon-z").unwrap(), path: z_dir },
        Found { game: games::by_id("pokemon-anil").unwrap(), path: anil_dir.clone() },
    ];
    ui.update(move |s, _| {
        for f in found {
            s.apply(Msg::ScanFound(f));
        }
        s.apply(Msg::ScanDone);
    });
    rest(&mut ui);
    click(&mut ui, "choose-pokemon-anil");
    click(&mut ui, "wizard-next");
    finish_tasks(&mut ui);
    assert_eq!(z(&ui), Status::Ready);
    assert!(!anil_dir.join("P2P").join("runtime.rb").exists());
}

#[test]
fn the_app_only_installs_the_mod() {
    let sandbox = Sandbox::new("hub");
    let dir = sandbox.with_z();
    let mut ui = open(sandbox.store());
    click(&mut ui, "card-pokemon-z");
    finish_tasks(&mut ui);
    // En el juego queda solo el mod: ni un archivo de mas.
    assert!(!dir.join("P2P/pokepeer_desktop.rb").exists());
    assert_eq!(config(&dir).matches("P2P/").count(), 1);
    // Sin pantallas ni indicadores de conexion: eso vive dentro del juego.
    for key in ["nav-friends", "nav-connection", "connection-status", "backup"] {
        assert!(ui.find(key).is_none(), "{key}");
    }
}

#[test]
fn the_theme_choice_is_saved() {
    let sandbox = Sandbox::new("theme");
    sandbox.with_z();
    let mut ui = open(sandbox.store());
    click(&mut ui, "nav-settings");
    ui.update(|s, tx| s.set_theme(Theme::Light, tx));
    rest(&mut ui);
    assert_eq!(sandbox.store().settings().value.theme, Theme::Light);
    assert!(!ui.state.dark(true));
}

#[test]
fn dropping_a_folder_assigns_the_game() {
    let sandbox = Sandbox::new("drop");
    sandbox.store().save_settings(&Settings { welcomed: true, ..Settings::default() }).unwrap();
    let dir = sandbox.game("descarga/Pokemon Anil", "Pokemon Anil");
    let parent = dir.parent().unwrap().to_path_buf();
    let mut ui = open(sandbox.store());
    ui.update(move |s, _| s.use_folder(&parent, Some(0)));
    rest(&mut ui);
    assert_eq!(ui.state.games[1].path(), Some(dir.as_path()));
    assert!(ui.state.toast.as_ref().is_some_and(|t| t.text.contains("Pokémon Añil")), "avisa de que era el otro juego");
}

#[test]
fn retry_repeats_whatever_failed() {
    let sandbox = Sandbox::new("retry");
    let dir = sandbox.with_z();
    let mut ui = open(sandbox.store());
    click(&mut ui, "card-pokemon-z");
    finish_tasks(&mut ui);
    click(&mut ui, "details-pokemon-z");
    let installed = config(&dir);
    fs::write(dir.join("mkxp.json"), "{ roto").unwrap();
    click(&mut ui, "remove");
    click(&mut ui, "confirm-remove");
    finish_tasks(&mut ui);
    assert_eq!(ui.state.games[0].trouble.as_ref().map(|t| t.retry), Some(Retry::Remove));
    fs::write(dir.join("mkxp.json"), installed).unwrap();
    click(&mut ui, "retry");
    finish_tasks(&mut ui);
    assert_eq!(z(&ui), Status::NotInstalled, "reintentar vuelve a quitar, no a instalar");
}

/// Deja el PokePeer instalado en una version anterior.
fn age(dir: &Path) {
    let path = dir.join("P2P/protocol.rb");
    let current = fs::read_to_string(&path).unwrap();
    fs::write(path, current.replace(crate::state::APP_VERSION, "0.0.1")).unwrap();
}

fn release(version: &str) -> Release {
    let name = format!("pokepeer-v{version}-{}.zip", update::PLATFORM);
    let asset = Asset { name, url: "https://github.com/x".into(), size: 0, digest: None };
    Release { tag_name: format!("v{version}"), draft: false, prerelease: false, assets: vec![asset] }
}

#[test]
fn one_button_updates_every_outdated_game() {
    let sandbox = Sandbox::new("update-games");
    let z_dir = sandbox.with_z();
    let anil_dir = sandbox.game("Pokemon Anil", "Pokemon Anil");
    sandbox
        .store()
        .save_profile("pokemon-anil", &Profile { path: Some(anil_dir.clone()), ..Profile::default() })
        .unwrap();
    let mut ui = open(sandbox.store());
    assert!(ui.find("home-update").is_none(), "sin nada instalado no hay nada que actualizar");
    click(&mut ui, "card-pokemon-z");
    click(&mut ui, "card-pokemon-anil");
    finish_tasks(&mut ui);
    assert!(ui.find("home-update").is_none(), "al dia no sale el aviso");
    age(&z_dir);
    age(&anil_dir);
    ui.update(|s, _| s.refresh_all());
    rest(&mut ui);
    assert_eq!(ui.state.outdated_games(), [0, 1]);
    click(&mut ui, "home-update");
    finish_tasks(&mut ui);
    assert_eq!(ui.state.games[0].status(), Status::Ready);
    assert_eq!(ui.state.games[1].status(), Status::Ready);
    assert!(ui.state.games[2..].iter().all(|g| g.status() == Status::NotFound));
    assert!(ui.find("home-update").is_none());
}

#[test]
fn updating_the_app_waits_for_running_tasks_before_restarting() {
    let sandbox = Sandbox::new("update-app");
    sandbox.with_z();
    let mut ui = open(sandbox.store());
    ui.update(|s, _| s.apply(Msg::Releases { manual: false, result: Ok(vec![release("99.0.0")]) }));
    rest(&mut ui);
    assert!(screen_text(&ui).contains("99.0.0"));
    click(&mut ui, "home-update");
    assert_eq!(ui.state.updates.app_state, AppUpdate::Downloading);
    // Mientras se descarga se empieza a instalar un juego.
    click(&mut ui, "card-pokemon-z");
    assert!(ui.state.busy());
    ui.update(|s, _| s.apply(Msg::AppUpdated(Ok(()))));
    assert!(!ui.state.should_restart(), "no se reinicia con una instalacion a medias");
    finish_tasks(&mut ui);
    assert!(ui.state.should_restart());
}

#[test]
fn a_failed_update_is_explained_and_can_be_retried() {
    let sandbox = Sandbox::new("update-error");
    sandbox.with_z();
    let mut ui = open(sandbox.store());
    ui.update(|s, _| s.apply(Msg::Releases { manual: false, result: Ok(vec![release("99.0.0")]) }));
    rest(&mut ui);
    click(&mut ui, "home-update");
    ui.update(|s, _| s.apply(Msg::AppUpdated(Err(UpdateError::Disk("lleno".into())))));
    rest(&mut ui);
    assert!(screen_text(&ui).contains("No se pudo guardar la actualización"));
    assert!(!ui.state.should_restart());
    click(&mut ui, "home-update");
    assert_eq!(ui.state.updates.app_state, AppUpdate::Downloading);
}

#[test]
fn a_silent_check_that_fails_only_shows_in_settings() {
    let sandbox = Sandbox::new("update-silent");
    sandbox.with_z();
    let mut ui = open(sandbox.store());
    ui.update(|s, _| s.apply(Msg::Releases { manual: false, result: Err(UpdateError::Busy) }));
    rest(&mut ui);
    assert!(ui.state.updates.trouble.is_none() && ui.find("home-update").is_none());
    click(&mut ui, "nav-settings");
    assert!(screen_text(&ui).contains("No se ha podido comprobar"));
}

#[cfg(target_os = "linux")]
#[test]
fn an_open_game_is_updated_once_it_is_closed() {
    let sandbox = Sandbox::new("update-open");
    let dir = sandbox.with_z();
    let mut ui = open(sandbox.store());
    click(&mut ui, "card-pokemon-z");
    finish_tasks(&mut ui);
    age(&dir);
    ui.update(|s, _| s.refresh_all());
    // Un proceso que trabaja en la carpeta y se llama Game.exe.
    let mut game = std::process::Command::new("sh")
        .args(["-c", "read _", "Game.exe"])
        .current_dir(&dir)
        .stdin(std::process::Stdio::piped())
        .spawn()
        .unwrap();
    // Recien lanzado todavia no tiene su linea de ordenes en /proc.
    for _ in 0..200 {
        if pokepeer_core::process::is_running(&dir) {
            break;
        }
        std::thread::sleep(Duration::from_millis(10));
    }
    ui.update(|s, _| s.update_games());
    rest(&mut ui);
    assert!(matches!(ui.state.games[0].task, Some(crate::state::Task::Waiting)));
    assert!(ui.state.bus.wait(Duration::from_millis(700)).is_none(), "no toca nada con el juego abierto");
    drop(game.stdin.take());
    game.wait().unwrap();
    finish_tasks(&mut ui);
    assert_eq!(z(&ui), Status::Ready);
}

#[test]
fn every_scene_renders_at_the_smallest_window() {
    let sandbox = Sandbox::new("scenes");
    sandbox.with_z();
    for (name, scene) in crate::scenes::ALL {
        let mut state = State::new(sandbox.store(), true);
        scene(&mut state);
        let mut ui = Runtime::new(state, views::view, (900.0, 620.0), Env::new(true, 1.0));
        rest(&mut ui);
        assert!(screen_text(&ui).len() > 200, "escena vacia: {name}");
    }
}
