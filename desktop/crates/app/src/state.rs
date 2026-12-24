//! Estado de la aplicacion y todo lo que hace. La interfaz solo lee esto y
//! llama a estos metodos.

use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use pokepeer_core::detect::{self, Found, same_dir};
use pokepeer_core::games::{self, Compatibility, Game};
use pokepeer_core::install::{self, Inspection, InstallError, Problem, State as ModState, Step};
use pokepeer_core::launch;
use pokepeer_core::payload::Payload;
use pokepeer_core::process;
use pokepeer_core::selfinstall::{self, Places};
use pokepeer_core::store::{Profile, Settings, Store, Theme};
use pokepeer_core::update::{self, Available, Release, UpdateError};
use pokepeer_core::version::Version;
use rune::{ColorScheme, FileDialogOptions, Tx};

use crate::art::Art;
use crate::bus::{Bus, Msg};
use crate::theme::Tone;

pub const APP_VERSION: &str = env!("CARGO_PKG_VERSION");
/// Variable con el proceso al que hay que esperar al reiniciarse.
pub const RESTART_AFTER: &str = "POKEPEER_RESTART_AFTER";
/// La copia nueva termina lo que empezo «Actualizar todo»: faltan los juegos.
pub const UPDATE_GAMES: &str = "POKEPEER_UPDATE_GAMES";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Page {
    Home,
    Game(usize),
    Settings,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WizardStep {
    Welcome,
    Search,
    Install,
    Done,
}

pub struct Wizard {
    pub step: WizardStep,
    /// Juegos marcados para instalar.
    pub chosen: Vec<bool>,
}

#[derive(Clone, Debug)]
pub enum Task {
    Installing {
        step: Step,
        fraction: f32,
    },
    Removing,
    Downloading,
    /// Se actualizara en cuanto se cierre el juego.
    Waiting,
}

/// Lo que repite el boton "Reintentar".
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Retry {
    Install,
    Remove,
    Play,
}

/// Un fallo contado para quien juega.
#[derive(Clone, Debug)]
pub struct Trouble {
    pub title: String,
    pub advice: String,
    pub detail: String,
    pub retry: Retry,
}

impl Trouble {
    pub fn new(title: impl Into<String>, advice: impl Into<String>, detail: impl Into<String>) -> Trouble {
        Trouble { title: title.into(), advice: advice.into(), detail: detail.into(), retry: Retry::Install }
    }

    pub fn retrying(self, retry: Retry) -> Trouble {
        Trouble { retry, ..self }
    }

    fn install(e: &InstallError) -> Trouble {
        Trouble::new(e.title(), e.advice(), e.detail())
    }

    fn update(e: &UpdateError) -> Trouble {
        Trouble::new(e.title(), e.advice(), e.detail())
    }
}

/// Situacion de un juego, de la que salen la etiqueta y el boton principal.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Status {
    /// Aun no se sabe donde esta.
    NotFound,
    /// Se sabia, pero la carpeta ya no esta.
    FolderGone,
    NotInstalled,
    Ready,
    UpdateAvailable,
    Newer,
    NeedsRepair(Problem),
}

impl Status {
    pub fn badge(&self) -> (&'static str, Tone) {
        match self {
            Status::NotFound => ("No encontrado", Tone::Idle),
            Status::FolderGone => ("Carpeta no encontrada", Tone::Bad),
            Status::NotInstalled => ("Falta instalar", Tone::Info),
            Status::Ready => ("Listo para jugar", Tone::Good),
            Status::UpdateAvailable => ("Actualización disponible", Tone::Warn),
            Status::Newer => ("Versión más nueva", Tone::Info),
            Status::NeedsRepair(_) => ("Necesita reparación", Tone::Bad),
        }
    }

    pub fn playable(&self) -> bool {
        matches!(self, Status::Ready | Status::Newer | Status::UpdateAvailable)
    }
}

pub struct Slot {
    pub def: &'static Game,
    pub profile: Profile,
    pub payload: Payload,
    pub inspection: Option<Inspection>,
    pub compat: Option<Compatibility>,
    pub task: Option<Task>,
    pub trouble: Option<Trouble>,
    /// Kit publicado mas nuevo que el que hay a mano.
    pub release: Option<Available>,
    pub just_installed: bool,
}

impl Slot {
    pub fn path(&self) -> Option<&Path> {
        self.profile.path.as_deref()
    }

    pub fn status(&self) -> Status {
        let Some(path) = self.path() else { return Status::NotFound };
        let Some(inspection) = &self.inspection else {
            return if games::looks_like_game(path) { Status::NotInstalled } else { Status::FolderGone };
        };
        match &inspection.state {
            ModState::NotInstalled => Status::NotInstalled,
            ModState::Ready if self.release.is_some() => Status::UpdateAvailable,
            ModState::Ready => Status::Ready,
            ModState::UpdateAvailable => Status::UpdateAvailable,
            ModState::Newer => Status::Newer,
            ModState::NeedsRepair(p) => Status::NeedsRepair(*p),
        }
    }

    pub fn installed_version(&self) -> Option<&Version> {
        self.inspection.as_ref()?.installed.as_ref()
    }

    /// Todas las carpetas conocidas de este juego, la elegida primero.
    pub fn copies(&self) -> Vec<PathBuf> {
        self.profile.path.iter().chain(&self.profile.other_paths).cloned().collect()
    }
}

pub struct Scan {
    pub folders: usize,
    pub current: String,
    pub found: Vec<Found>,
    cancel: Arc<AtomicBool>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub enum AppUpdate {
    #[default]
    Idle,
    Downloading,
    /// Instalada; falta reiniciar.
    Ready,
}

#[derive(Default)]
pub struct Updates {
    pub checking: bool,
    pub checked: bool,
    /// La ultima consulta no obtuvo respuesta.
    pub failed: bool,
    pub trouble: Option<Trouble>,
    pub app: Option<Available>,
    pub app_state: AppUpdate,
    /// Reiniciar solo en cuanto no quede ninguna tarea a medias.
    restart: bool,
}

pub enum Dialog {
    Remove { game: usize },
    Downgrade { game: usize },
    Folders { game: usize },
    SelfRemove,
}

pub struct Toast {
    pub id: u64,
    pub text: String,
    pub tone: Tone,
}

pub struct State {
    pub store: Store,
    pub settings: Settings,
    pub games: Vec<Slot>,
    pub page: Page,
    pub wizard: Option<Wizard>,
    pub scan: Option<Scan>,
    pub updates: Updates,
    pub dialog: Option<Dialog>,
    pub toast: Option<Toast>,
    pub art: Art,
    pub bus: Bus,
    /// Hay un archivo o carpeta arrastrandose sobre la ventana.
    pub dragging: bool,
    /// PokePeer esta instalado para este usuario.
    pub installed_here: bool,
    /// El programa tal como se arranco: tras actualizarse, en Linux ya no se
    /// puede preguntar al sistema.
    exe: Option<PathBuf>,
    /// Ejecucion sin ventana (capturas y pruebas): nada de red ni procesos.
    pub headless: bool,
    toasts: u64,
}

impl State {
    pub fn new(store: Store, headless: bool) -> State {
        let settings = store.settings();
        let mut recovered = settings.recovered;
        let games = games::all()
            .iter()
            .map(|def| {
                let profile = store.profile(def.id);
                recovered |= profile.recovered;
                Slot {
                    def,
                    profile: profile.value,
                    payload: update::best_payload(&store, def),
                    inspection: None,
                    compat: None,
                    task: None,
                    trouble: None,
                    release: None,
                    just_installed: false,
                }
            })
            .collect::<Vec<_>>();
        let welcomed = settings.value.welcomed;
        let bus = Bus::new();
        let art = Art::new(bus.art_waker(), games.len(), headless);
        let mut state = State {
            settings: settings.value,
            store,
            page: Page::Home,
            wizard: (!welcomed).then(|| Wizard { step: WizardStep::Welcome, chosen: Vec::new() }),
            games,
            scan: None,
            updates: Updates::default(),
            dialog: None,
            toast: None,
            art,
            bus,
            dragging: false,
            exe: std::env::current_exe().ok(),
            installed_here: !headless && Places::for_user().is_some_and(|p| p.executable().is_file()),
            headless,
            toasts: 0,
        };
        for i in 0..state.games.len() {
            state.refresh(i);
        }
        if recovered {
            state.toast("Un archivo de ajustes estaba dañado y se ha restablecido.", Tone::Warn);
        }
        state
    }

    /// Tareas de arranque que necesitan la ventana.
    pub fn start(&mut self) {
        if self.headless {
            return;
        }
        // La primera vez no se consulta nada hasta terminar el asistente.
        if self.wizard.is_none() {
            if std::env::var_os(UPDATE_GAMES).is_some() {
                self.update_games();
            }
            self.online_checks();
            // Los juegos que falten se buscan solos.
            if self.games.iter().any(|g| matches!(g.status(), Status::NotFound | Status::FolderGone)) {
                self.start_scan();
            }
        }
    }

    fn online_checks(&mut self) {
        if self.settings.check_updates {
            self.check_updates(false);
        }
    }

    pub fn dark(&self, system_dark: bool) -> bool {
        match self.settings.theme {
            Theme::Dark => true,
            Theme::Light => false,
            Theme::System => system_dark,
        }
    }

    // --- Juegos ------------------------------------------------------------

    /// Vuelve a leer del disco la situacion de un juego.
    pub fn refresh(&mut self, i: usize) {
        let slot = &mut self.games[i];
        let path = slot.profile.path.clone().filter(|p| games::looks_like_game(p));
        slot.inspection = path.as_deref().map(|p| install::inspect(p, &slot.payload));
        slot.compat = path.as_deref().and_then(|p| games::compatibility(slot.def, p));
        let (def, art_path) = (slot.def, slot.profile.path.clone());
        self.art.load_game(i, def, art_path.as_deref(), self.headless);
    }

    pub fn refresh_all(&mut self) {
        for i in 0..self.games.len() {
            if self.games[i].task.is_none() {
                self.refresh(i);
            }
        }
    }

    fn save_profile(&mut self, i: usize) {
        let slot = &self.games[i];
        if let Err(error) = self.store.save_profile(slot.def.id, &slot.profile) {
            self.toast(format!("No se pudo guardar la configuración: {error}"), Tone::Bad);
        }
    }

    pub fn use_copy(&mut self, i: usize, path: PathBuf) {
        let profile = &mut self.games[i].profile;
        if let Some(old) = profile.path.take()
            && !same_dir(&old, &path)
        {
            profile.other_paths.push(old);
        }
        profile.other_paths.retain(|p| !same_dir(p, &path) && games::looks_like_game(p));
        profile.path = Some(path);
        self.games[i].trouble = None;
        self.games[i].just_installed = false;
        self.save_profile(i);
        self.refresh(i);
    }

    /// Una carpeta elegida o soltada en la ventana.
    pub fn use_folder(&mut self, path: &Path, expected: Option<usize>) {
        let Some(found) = detect::resolve_choice(path) else {
            self.toast(
                "Ahí no he encontrado ningún juego compatible. Elige la carpeta que contiene Game.exe.",
                Tone::Bad,
            );
            return;
        };
        let Some(i) = self.games.iter().position(|g| g.def == found.game) else { return };
        let name = self.games[i].def.name;
        self.use_copy(i, found.path.clone());
        match expected {
            Some(e) if e != i => {
                self.toast(format!("Esa carpeta es de {name}: la he guardado en su ficha."), Tone::Info)
            }
            _ => self.toast(format!("{name} añadido."), Tone::Good),
        }
        if let Some(scan) = &mut self.scan
            && !scan.found.iter().any(|f| same_dir(&f.path, &found.path))
        {
            scan.found.push(found);
        }
        if let Some(wizard) = &mut self.wizard
            && let Some(slot) = wizard.chosen.get_mut(i)
        {
            *slot = true;
        }
    }

    pub fn choose_folder(&mut self, expected: Option<usize>, tx: &mut Tx) {
        let mut options = FileDialogOptions::new();
        options.title = match expected {
            Some(i) => format!("Elige la carpeta de {}", self.games[i].def.name),
            None => "Elige la carpeta del juego".into(),
        };
        tx.open_folder(options, move |s: &mut State, result, _| match result {
            Ok(Some(path)) => s.use_folder(&path, expected),
            Ok(None) => {}
            Err(error) => s.toast(
                format!("No se pudo abrir el selector ({error}). Arrastra la carpeta del juego a esta ventana."),
                Tone::Bad,
            ),
        });
    }

    // --- Busqueda ------------------------------------------------------------

    pub fn start_scan(&mut self) {
        if self.scan.is_some() {
            return;
        }
        let cancel = Arc::new(AtomicBool::new(false));
        self.scan = Some(Scan { folders: 0, current: String::new(), found: Vec::new(), cancel: cancel.clone() });
        if self.headless {
            return;
        }
        let roots = detect::default_roots();
        self.bus.spawn("pokepeer-busqueda", move |post| {
            let mut reported = std::time::Instant::now();
            let sink = post.clone();
            detect::scan(
                &roots,
                detect::Limits::default(),
                &cancel,
                &mut |dir, folders| {
                    if reported.elapsed() >= Duration::from_millis(120) {
                        reported = std::time::Instant::now();
                        sink.send(Msg::ScanProgress { folders, current: dir.display().to_string() });
                    }
                },
                &mut |found| post.send(Msg::ScanFound(found.clone())),
            );
            post.send(Msg::ScanDone);
        });
    }

    pub fn stop_scan(&mut self) {
        if let Some(scan) = &self.scan {
            scan.cancel.store(true, Ordering::Relaxed);
        }
    }

    pub fn searching(&self) -> bool {
        self.scan.is_some()
    }

    /// Reparte lo encontrado entre los perfiles. Se prefiere una copia que ya
    /// tenga PokePeer y, despues, la version comprobada.
    fn adopt(&mut self, found: &[Found]) {
        for i in 0..self.games.len() {
            let def = self.games[i].def;
            let mut candidates: Vec<PathBuf> = found.iter().filter(|f| f.game == def).map(|f| f.path.clone()).collect();
            if candidates.is_empty() {
                continue;
            }
            let payload = &self.games[i].payload;
            candidates.sort_by_cached_key(|p| {
                let installed = install::inspect(p, payload).state != ModState::NotInstalled;
                let verified = games::compatibility(def, p).is_some_and(|c| c.verified);
                std::cmp::Reverse((installed, verified))
            });
            let profile = &mut self.games[i].profile;
            if !profile.path.as_deref().is_some_and(games::looks_like_game) {
                profile.path = Some(candidates.remove(0));
            }
            for path in candidates {
                if !self.games[i].copies().iter().any(|p| same_dir(p, &path)) {
                    self.games[i].profile.other_paths.push(path);
                }
            }
            self.save_profile(i);
            self.refresh(i);
        }
    }

    // --- Instalar, quitar, jugar ----------------------------------------------

    /// Instala, actualiza o repara. Una version mas nueva pide confirmacion.
    pub fn install(&mut self, i: usize) {
        if self.games[i].status() == Status::Newer {
            self.dialog = Some(Dialog::Downgrade { game: i });
            return;
        }
        match self.games[i].release.clone() {
            Some(release) => self.download_kit(i, release),
            None => self.run_install(i),
        }
    }

    pub fn run_install(&mut self, i: usize) {
        self.spawn_install(i, false);
    }

    /// Con `wait`, si el juego esta abierto espera a que se cierre.
    fn spawn_install(&mut self, i: usize, wait: bool) {
        self.dialog = None;
        let slot = &mut self.games[i];
        let Some(path) = slot.profile.path.clone() else { return };
        if slot.task.is_some() {
            return;
        }
        slot.trouble = None;
        slot.just_installed = false;
        let wait = wait && process::is_running(&path);
        slot.task = Some(if wait { Task::Waiting } else { Task::Installing { step: Step::Check, fraction: 0.0 } });
        let (def, payload) = (slot.def, slot.payload.clone());
        self.bus.spawn("pokepeer-instalar", move |post| {
            while wait && process::is_running(&path) {
                std::thread::sleep(Duration::from_millis(500));
            }
            let result = install::install(def, &path, &payload, &mut |progress| {
                post.send(Msg::Progress { game: i, progress });
            });
            post.send(Msg::Installed { game: i, result });
        });
    }

    fn download_kit(&mut self, i: usize, release: Available) {
        let slot = &mut self.games[i];
        if slot.task.is_some() {
            return;
        }
        slot.trouble = None;
        slot.task = Some(Task::Downloading);
        let (def, store) = (slot.def, self.store.clone());
        self.bus.spawn("pokepeer-descarga", move |post| {
            let result = update::fetch_kit(&store, def, &release).map(|_| ());
            post.send(Msg::KitReady { game: i, result });
        });
    }

    pub fn remove(&mut self, i: usize) {
        self.dialog = None;
        let slot = &mut self.games[i];
        let Some(path) = slot.profile.path.clone() else { return };
        if slot.task.is_some() {
            return;
        }
        slot.trouble = None;
        slot.just_installed = false;
        slot.task = Some(Task::Removing);
        let (def, payload) = (slot.def, slot.payload.clone());
        self.bus.spawn("pokepeer-quitar", move |post| {
            let result = install::uninstall(def, &path, &payload);
            post.send(Msg::Removed { game: i, result });
        });
    }

    pub fn play(&mut self, i: usize) {
        let Some(path) = self.games[i].profile.path.clone() else { return };
        match launch::play(&path) {
            Ok(()) => {
                self.games[i].trouble = None;
                let name = self.games[i].def.name;
                self.toast(format!("Abriendo {name}…"), Tone::Good);
            }
            Err(error) => {
                let detail = match &error {
                    launch::LaunchError::Failed(d) => d.clone(),
                    _ => String::new(),
                };
                self.games[i].trouble = Some(Trouble::new(error.title(), error.advice(), detail).retrying(Retry::Play));
                self.page = Page::Game(i);
            }
        }
    }

    /// Repite lo que fallo.
    pub fn retry(&mut self, i: usize) {
        let Some(trouble) = self.games[i].trouble.take() else { return };
        self.refresh(i);
        match trouble.retry {
            Retry::Install => self.install(i),
            Retry::Remove => self.remove(i),
            Retry::Play => self.play(i),
        }
    }

    pub fn open_path(&mut self, path: &Path, tx: &mut Tx) {
        if let Err(error) = std::fs::create_dir_all(path)
            .map_err(|e| e.to_string())
            .and_then(|()| tx.open_path(path).map_err(|e| e.to_string()))
        {
            self.toast(format!("No se pudo abrir la carpeta: {error}"), Tone::Bad);
        }
    }

    pub fn open_url(&mut self, url: &str, tx: &mut Tx) {
        if tx.open_url(url).is_err() {
            tx.copy(url.to_string());
            self.toast("No se pudo abrir el navegador. He copiado el enlace.", Tone::Warn);
        }
    }

    pub fn copy(&mut self, text: impl Into<String>, what: &str, tx: &mut Tx) {
        tx.copy(text.into());
        self.toast(format!("{what} copiado."), Tone::Good);
    }

    /// Texto para pedir ayuda.
    pub fn report(&self, i: usize) -> String {
        let slot = &self.games[i];
        let mut out = format!(
            "PokePeer {APP_VERSION} ({})\nJuego: {}\nKit: {}\nInstalado: {}\nEstado: {:?}\n",
            std::env::consts::OS,
            slot.def.name,
            slot.payload.version,
            slot.installed_version().map_or("no".into(), Version::to_string),
            slot.status(),
        );
        if let Some(c) = &slot.compat {
            out += &format!(
                "Versión del juego: {} ({})
",
                c.version.as_deref().unwrap_or("sin declarar"),
                if c.verified { "comprobada" } else { "sin comprobar" }
            );
        }
        if let Some(t) = &slot.trouble {
            out += &format!("Problema: {}\nDetalle: {}\n", t.title, t.detail);
        }
        out
    }

    // --- Actualizaciones ----------------------------------------------------

    pub fn check_updates(&mut self, manual: bool) {
        if self.updates.checking {
            return;
        }
        self.updates.checking = true;
        self.updates.trouble = None;
        if self.headless {
            return;
        }
        self.bus.spawn("pokepeer-versiones", move |post| {
            post.send(Msg::Releases { manual, result: update::fetch_releases() });
        });
    }

    fn apply_releases(&mut self, releases: &[Release]) -> usize {
        let betas = self.settings.include_betas;
        self.updates.app = Version::parse(APP_VERSION).and_then(|v| update::app_update(releases, &v, betas));
        for slot in &mut self.games {
            slot.release = slot.def.release_kit.and_then(|prefix| {
                // Contra el mas nuevo de: lo que hay a mano y lo instalado.
                let have =
                    slot.installed_version().filter(|v| **v > slot.payload.version).unwrap_or(&slot.payload.version);
                update::kit_update(releases, prefix, have, betas)
            });
        }
        usize::from(self.updates.app.is_some()) + self.games.iter().filter(|g| g.release.is_some()).count()
    }

    /// Hay algo a medias que no se debe cortar. Esperar a que se cierre un
    /// juego no cuenta: la copia nueva vuelve a esperar.
    pub fn busy(&self) -> bool {
        self.games.iter().any(|g| !matches!(g.task, None | Some(Task::Waiting)))
    }

    pub fn outdated_games(&self) -> Vec<usize> {
        (0..self.games.len()).filter(|&i| self.games[i].status() == Status::UpdateAvailable).collect()
    }

    /// Un solo paso: la aplicacion, reiniciarla y los juegos que ya tenian
    /// PokePeer. Los juegos van despues porque el mod viaja en la aplicacion.
    pub fn update_all(&mut self) {
        if self.updates.app.is_some() {
            self.update_app();
        } else {
            self.update_games();
        }
    }

    pub fn update_games(&mut self) {
        for i in self.outdated_games() {
            match self.games[i].release.clone() {
                Some(release) => self.download_kit(i, release),
                None => self.spawn_install(i, true),
            }
        }
    }

    fn update_app(&mut self) {
        let Some(update) = self.updates.app.clone() else { return };
        if self.updates.app_state != AppUpdate::Idle {
            return;
        }
        let Some(exe) = self.exe.clone() else { return };
        self.updates.restart = false;
        self.updates.app_state = AppUpdate::Downloading;
        self.updates.trouble = None;
        if self.headless {
            return;
        }
        self.bus.spawn("pokepeer-actualizar", move |post| {
            post.send(Msg::AppUpdated(update::fetch_app(&exe, &update)));
        });
    }

    /// Cierra y vuelve a abrir la aplicacion, ya actualizada.
    pub fn restart(&mut self, tx: &mut Tx) {
        self.updates.restart = false;
        let Some(exe) = &self.exe else { return };
        let mut command = std::process::Command::new(exe);
        command.env(RESTART_AFTER, std::process::id().to_string()).env(UPDATE_GAMES, "1");
        match command.spawn() {
            Ok(_) => tx.quit(),
            Err(error) => self.toast(format!("Cierra PokePeer y vuelve a abrirlo ({error})."), Tone::Warn),
        }
    }

    // --- Ajustes y asistente ---------------------------------------------------

    pub fn save_settings(&mut self) {
        if let Err(error) = self.store.save_settings(&self.settings) {
            self.toast(format!("No se pudieron guardar los ajustes: {error}"), Tone::Bad);
        }
    }

    pub fn set_theme(&mut self, theme: Theme, tx: &mut Tx) {
        self.settings.theme = theme;
        tx.set_color_scheme(color_scheme(theme));
        self.save_settings();
    }

    pub fn begin_wizard(&mut self) {
        self.dialog = None;
        self.wizard = Some(Wizard { step: WizardStep::Welcome, chosen: Vec::new() });
    }

    pub fn wizard_search(&mut self) {
        if let Some(w) = &mut self.wizard {
            w.step = WizardStep::Search;
            w.chosen = self.games.iter().map(|g| g.status() != Status::NotFound).collect();
        }
        self.start_scan();
    }

    /// Juegos marcados que necesitan instalar algo.
    pub fn wizard_pending(&self) -> Vec<usize> {
        let Some(w) = &self.wizard else { return Vec::new() };
        (0..self.games.len())
            .filter(|&i| w.chosen.get(i) == Some(&true))
            .filter(|&i| {
                matches!(
                    self.games[i].status(),
                    Status::NotInstalled | Status::UpdateAvailable | Status::NeedsRepair(_)
                )
            })
            .collect()
    }

    pub fn wizard_install(&mut self) {
        self.stop_scan();
        let pending = self.wizard_pending();
        let Some(w) = &mut self.wizard else { return };
        if pending.is_empty() {
            w.step = WizardStep::Done;
            return;
        }
        w.step = WizardStep::Install;
        for i in pending {
            self.install(i);
        }
    }

    pub fn finish_wizard(&mut self) {
        self.stop_scan();
        self.wizard = None;
        self.page = Page::Home;
        self.settings.welcomed = true;
        self.save_settings();
        if !self.headless {
            self.online_checks();
        }
    }

    // --- PokePeer en este equipo ----------------------------------------------

    pub fn install_self(&mut self) {
        if self.headless {
            return;
        }
        let (Some(places), Some(exe)) = (Places::for_user(), self.exe.clone()) else {
            self.toast("No encuentro tu carpeta de usuario.", Tone::Bad);
            return;
        };
        self.bus.spawn("pokepeer-instalarse", move |post| {
            let result = selfinstall::install(&places, &exe, crate::art::BRAND).map(drop);
            post.send(Msg::SelfInstalled(result.map_err(|e| e.to_string())));
        });
    }

    pub fn remove_self(&mut self, tx: &mut Tx) {
        self.dialog = None;
        if self.headless {
            return;
        }
        let (Some(places), Some(exe)) = (Places::for_user(), self.exe.clone()) else { return };
        let running_installed = places.is_installed_copy(&exe);
        match selfinstall::uninstall(&places) {
            Ok(()) if running_installed => tx.quit(),
            Ok(()) => {
                self.installed_here = false;
                self.toast("PokePeer quitado de este equipo.", Tone::Good);
            }
            Err(error) => self.toast(format!("No se pudo quitar: {error}"), Tone::Bad),
        }
    }

    // --- Avisos ----------------------------------------------------------------

    pub fn toast(&mut self, text: impl Into<String>, tone: Tone) {
        self.toasts += 1;
        let id = self.toasts;
        self.toast = Some(Toast { id, text: text.into(), tone });
        if !self.headless {
            let seconds = if matches!(tone, Tone::Bad | Tone::Warn) { 9 } else { 4 };
            self.bus.after(Duration::from_secs(seconds), Msg::ToastExpired(id));
        }
    }

    /// Aplica los mensajes pendientes. True si cambio algo.
    pub fn pump(&mut self, tx: &mut Tx) -> bool {
        let mut changed = false;
        while let Some(msg) = self.bus.next() {
            self.apply(msg);
            changed = true;
        }
        if self.should_restart() {
            self.restart(tx);
            changed = true;
        }
        changed
    }

    /// Reiniciar a mitad de una instalacion dejaria el juego a medias.
    pub fn should_restart(&self) -> bool {
        self.updates.restart && self.updates.app_state == AppUpdate::Ready && !self.busy()
    }

    pub fn apply(&mut self, msg: Msg) {
        match msg {
            // Basta con recibirlo: `pump` marca el cambio.
            Msg::ArtReady => {}
            Msg::ScanProgress { folders, current } => {
                if let Some(scan) = &mut self.scan {
                    scan.folders = folders;
                    scan.current = current;
                }
            }
            Msg::ScanFound(found) => {
                if let Some(scan) = &mut self.scan {
                    scan.found.push(found);
                }
            }
            Msg::ScanDone => {
                let Some(scan) = self.scan.take() else { return };
                self.adopt(&scan.found);
                if self.wizard.is_some() {
                    let have: Vec<bool> = self.games.iter().map(|g| g.status() != Status::NotFound).collect();
                    if let Some(w) = &mut self.wizard {
                        w.chosen = have;
                    }
                } else if !scan.found.is_empty() {
                    self.toast(plural(scan.found.len(), "Encontrada 1 copia", "Encontradas {} copias"), Tone::Good);
                }
            }
            Msg::Progress { game, progress } => {
                if matches!(self.games[game].task, Some(Task::Installing { .. } | Task::Waiting)) {
                    self.games[game].task = Some(Task::Installing { step: progress.step, fraction: progress.fraction });
                }
            }
            Msg::Installed { game, result } => {
                self.games[game].task = None;
                match result {
                    Ok(()) => {
                        self.games[game].just_installed = true;
                        let name = self.games[game].def.name;
                        self.refresh(game);
                        self.toast(format!("PokePeer está listo en {name}."), Tone::Good);
                    }
                    Err(error) => {
                        self.refresh(game);
                        self.games[game].trouble = Some(Trouble::install(&error));
                    }
                }
                self.advance_wizard();
            }
            Msg::Removed { game, result } => {
                self.games[game].task = None;
                self.refresh(game);
                match result {
                    Ok(()) => self.toast("PokePeer quitado. Tus partidas no se han tocado.", Tone::Good),
                    Err(error) => self.games[game].trouble = Some(Trouble::install(&error).retrying(Retry::Remove)),
                }
            }
            Msg::KitReady { game, result } => {
                self.games[game].task = None;
                match result {
                    Ok(()) => {
                        let def = self.games[game].def;
                        self.games[game].payload = update::best_payload(&self.store, def);
                        self.games[game].release = None;
                        self.refresh(game);
                        self.run_install(game);
                    }
                    Err(error) => {
                        self.games[game].trouble = Some(Trouble::update(&error));
                        self.advance_wizard();
                    }
                }
            }
            Msg::Releases { manual, result } => {
                self.updates.checking = false;
                match result {
                    Ok(releases) => {
                        self.updates.checked = true;
                        self.updates.failed = false;
                        let found = self.apply_releases(&releases);
                        if manual && found == 0 {
                            self.toast("Ya tienes la última versión.", Tone::Good);
                        }
                    }
                    // Al arrancar no se molesta a nadie: solo se ve en Ajustes.
                    Err(error) => {
                        self.updates.failed = true;
                        if manual {
                            self.updates.trouble = Some(Trouble::update(&error));
                        }
                    }
                }
            }
            Msg::AppUpdated(result) => match result {
                Ok(()) => {
                    self.updates.app_state = AppUpdate::Ready;
                    self.updates.restart = true;
                }
                Err(error) => {
                    self.updates.app_state = AppUpdate::Idle;
                    self.updates.trouble = Some(Trouble::update(&error));
                }
            },
            Msg::SelfInstalled(result) => match result {
                Ok(()) => {
                    self.installed_here = true;
                    self.toast("Instalado. Ya puedes abrir PokePeer desde su acceso directo.", Tone::Good);
                }
                Err(error) => self.toast(
                    format!("No se pudo instalar en este equipo: {error}. Puedes seguir usándolo desde aquí."),
                    Tone::Bad,
                ),
            },
            Msg::ToastExpired(id) => {
                if self.toast.as_ref().is_some_and(|t| t.id == id) {
                    self.toast = None;
                }
            }
        }
    }

    /// El asistente pasa al final cuando no queda nada en marcha ni fallos.
    fn advance_wizard(&mut self) {
        let Some(w) = &self.wizard else { return };
        if w.step != WizardStep::Install {
            return;
        }
        let chosen = w.chosen.clone();
        let settled = self
            .games
            .iter()
            .enumerate()
            .filter(|(i, _)| chosen.get(*i) == Some(&true))
            .all(|(_, g)| g.task.is_none() && g.trouble.is_none());
        if settled && let Some(w) = &mut self.wizard {
            w.step = WizardStep::Done;
        }
    }
}

pub fn color_scheme(theme: Theme) -> ColorScheme {
    match theme {
        Theme::Dark => ColorScheme::Dark,
        Theme::Light => ColorScheme::Light,
        Theme::System => ColorScheme::System,
    }
}

fn plural(n: usize, one: &str, many: &str) -> String {
    if n == 1 { one.to_string() } else { many.replace("{}", &n.to_string()) }
}
