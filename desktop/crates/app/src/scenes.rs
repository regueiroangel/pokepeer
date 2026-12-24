//! Estados con nombre para revisar la interfaz con capturas (`--snap --scene x`).
//! Solo existen para las herramientas de desarrollo: la aplicacion normal nunca
//! los aplica y no escriben nada en disco.

use pokepeer_core::install::Step;
use pokepeer_core::store::Theme;
use pokepeer_core::update::{Asset, Available, UpdateError};
use pokepeer_core::version::Version;

use crate::state::{AppUpdate, Dialog, Page, State, Task, Trouble, Wizard, WizardStep};

#[allow(clippy::type_complexity)]
pub const ALL: &[(&str, fn(&mut State))] = &[
    ("home", |s| home(s)),
    ("light", |s| {
        home(s);
        s.settings.theme = Theme::Light;
    }),
    ("empty", |s| {
        home(s);
        for g in &mut s.games {
            g.profile.path = None;
            g.inspection = None;
            g.compat = None;
        }
        for i in 0..s.games.len() {
            let def = s.games[i].def;
            s.art.load_game(i, def, None, true);
        }
    }),
    ("welcome", |s| s.wizard = Some(Wizard { step: WizardStep::Welcome, chosen: Vec::new() })),
    ("wizard-games", |s| wizard(s, WizardStep::Search)),
    ("wizard-install", |s| {
        wizard(s, WizardStep::Install);
        s.games[0].task = Some(Task::Installing { step: Step::Copy, fraction: 0.62 });
    }),
    ("wizard-done", |s| wizard(s, WizardStep::Done)),
    ("game-z", |s| game(s, 0)),
    ("game-z-light", |s| {
        game(s, 0);
        s.settings.theme = Theme::Light;
    }),
    ("game-anil", |s| game(s, 1)),
    ("installing", |s| {
        game(s, 0);
        s.games[0].task = Some(Task::Installing { step: Step::Copy, fraction: 0.48 });
    }),
    ("install-error", |s| {
        game(s, 0);
        let error = pokepeer_core::install::InstallError::GameRunning;
        s.games[0].trouble = Some(Trouble::new(error.title(), error.advice(), ""));
    }),
    ("update", |s| update(s, AppUpdate::Idle)),
    ("updating", |s| update(s, AppUpdate::Downloading)),
    ("update-restart", |s| update(s, AppUpdate::Ready)),
    ("update-error", |s| {
        update(s, AppUpdate::Idle);
        let error = UpdateError::Offline(String::new());
        s.updates.trouble = Some(Trouble::new(error.title(), error.advice(), ""));
    }),
    ("waiting-game", |s| {
        home(s);
        s.games[0].task = Some(Task::Waiting);
    }),
    ("settings", |s| page(s, Page::Settings)),
    ("confirm-remove", |s| {
        game(s, 0);
        s.dialog = Some(Dialog::Remove { game: 0 });
    }),
];

fn home(s: &mut State) {
    page(s, Page::Home);
}

fn page(s: &mut State, page: Page) {
    s.wizard = None;
    s.toast = None;
    s.page = page;
}

fn update(s: &mut State, state: AppUpdate) {
    home(s);
    let asset = Asset { name: String::new(), url: String::new(), size: 0, digest: None };
    s.updates.app = Version::parse("9.0.0").map(|version| Available { version, asset });
    s.updates.app_state = state;
}

fn game(s: &mut State, i: usize) {
    page(s, Page::Game(i));
}

fn wizard(s: &mut State, step: WizardStep) {
    s.toast = None;
    s.wizard = Some(Wizard { step, chosen: vec![true; s.games.len()] });
}
