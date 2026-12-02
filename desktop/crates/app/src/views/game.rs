//! Ficha de un juego.

use pokepeer_core::install::{Problem, Step};
use rune::{El, col, el, icon, row, text};
use rune_kit::Loader;

use super::{artwork, home};
use crate::icons;
use crate::state::{Dialog, Page, Slot, State, Status, Task};
use crate::theme::{Look, Tone, type_};
use crate::widgets::{Kind, button, card, line, notice, panel, para, progress, step};

pub fn view(s: &State, look: &Look, i: usize) -> El {
    let slot = &s.games[i];
    let mut page = col()
        .w_full()
        .gap(18.0)
        .child(row().child(button("back", "Inicio").ghost().icon(&icons::BACK).on(look, |s, _| s.page = Page::Home)));
    page = page.child(hero(s, look, i));
    if let Some(task) = &slot.task {
        page = page.child(task_card(look, task));
    }
    if let Some(t) = &slot.trouble {
        let mut actions = Vec::new();
        if slot.path().is_some() && slot.task.is_none() {
            actions.push(button("retry", "Reintentar").icon(&icons::REFRESH).on(look, move |s, _| s.retry(i)));
        }
        actions.push(button("copy-report", "Copiar detalles").ghost().icon(&icons::COPY).on(look, move |s, tx| {
            let report = s.report(i);
            s.copy(report, "Informe", tx);
        }));
        page = page.child(notice(look, Tone::Bad, &t.title, &t.advice, actions).key("trouble").role("alert"));
    }
    if slot.task.is_none()
        && slot.trouble.is_none()
        && let Some(n) = state_notice(s, look, i)
    {
        page = page.child(n);
    }
    if let Some(compat) = &slot.compat
        && !compat.verified
    {
        let have = compat.version.as_ref().map(|v| format!(" Tienes la {v}.")).unwrap_or_default();
        page = page.child(notice(
            look,
            Tone::Warn,
            "Tu versión del juego no está comprobada",
            &format!(
                "PokePeer se ha probado con la {}.{have} Puede funcionar igual, pero no está garantizado.",
                slot.def.tested_version
            ),
            Vec::new(),
        ));
    }
    page.child(
        row()
            .w_full()
            .gap(18.0)
            .items_start()
            .child(col().grow(1.15).min_w(0.0).gap(18.0).child(how_to(look, slot)).child(folder_panel(s, look, i)))
            .child(col().grow(1.0).min_w(0.0).gap(18.0).child(features(look, slot))),
    )
}

fn hero(s: &State, look: &Look, i: usize) -> El {
    let slot = &s.games[i];
    let installed = match slot.installed_version() {
        Some(v) if slot.status() != Status::NotInstalled => format!("PokePeer {v} instalado"),
        _ => format!("PokePeer {} listo para instalar", slot.payload.version),
    };
    let subtitle = match slot.status() {
        Status::NotFound => "Aún no sé dónde está este juego".to_string(),
        Status::FolderGone => "La carpeta guardada ya no está".to_string(),
        _ => installed,
    };
    let mut actions = row().gap(10.0).items_center();
    if slot.status() == Status::UpdateAvailable {
        actions = actions.child(
            button("hero-play-old", "Jugar").large().enabled(slot.task.is_none()).on(look, move |s, _| s.play(i)),
        );
    }
    actions = actions.child(home::main_action(s, look, i, "hero", true));
    card(look).key("hero").w_full().child(artwork(s, look, i, 224.0, [18.0, 18.0, 0.0, 0.0])).child(
        row()
            .w_full()
            .padding(18.0)
            .gap(16.0)
            .items_center()
            .child(col().grow(1.0).shrink().gap(2.0).child(line(slot.def.name, type_::TITLE, look.text)).child(line(
                subtitle,
                type_::BODY,
                look.muted,
            )))
            .child(actions),
    )
}

fn task_card(look: &Look, task: &Task) -> El {
    let mut body = card(look).key("task").w_full().padding(20.0).gap(12.0);
    match task {
        Task::Installing { step: current, fraction } => {
            body = body
                .child(
                    row()
                        .w_full()
                        .justify_between()
                        .child(text("Instalando PokePeer").font(type_::HEADING).color(look.text))
                        .child(text(format!("{:.0} %", fraction * 100.0)).font(type_::STRONG).color(look.muted)),
                )
                .child(progress(look, "install-progress", *fraction, current.label()))
                .child(steps(look, Some(*current)));
        }
        other => {
            let label = match other {
                Task::Removing => "Quitando PokePeer…",
                _ => "Descargando y comprobando la última versión…",
            };
            body = body.child(
                row()
                    .gap(12.0)
                    .items_center()
                    .child(Loader::new().size(18.0).color(look.accent).build(&look.kit))
                    .child(text(label).font(type_::STRONG).color(look.text)),
            );
        }
    }
    body
}

pub fn steps(look: &Look, current: Option<Step>) -> El {
    let at = current.and_then(|c| Step::ALL.iter().position(|s| *s == c));
    col().w_full().gap(8.0).children(Step::ALL.iter().enumerate().map(|(n, s)| {
        let (mark, ink) = match at {
            Some(a) if n < a => (
                el().size(18.0, 18.0).center().child(icon(&icons::CHECK, 15.0).color(look.tone(Tone::Good))),
                look.muted,
            ),
            Some(a) if n == a => (
                el().size(18.0, 18.0).center().child(Loader::new().size(14.0).color(look.accent).build(&look.kit)),
                look.text,
            ),
            _ => (el().size(18.0, 18.0).center().child(el().size(6.0, 6.0).radius(3.0).fill(look.faint)), look.faint),
        };
        row().gap(10.0).items_center().child(mark).child(text(s.label()).font(type_::BODY).color(ink))
    }))
}

fn state_notice(s: &State, look: &Look, i: usize) -> Option<El> {
    let slot = &s.games[i];
    let notice_ = match slot.status() {
        Status::NotFound | Status::FolderGone => notice(
            look,
            Tone::Info,
            "Indícame dónde está el juego",
            "Necesitas tu propia copia. Elige la carpeta que contiene Game.exe, arrástrala aquí o deja que la busque.",
            vec![
                button("find", "Buscar en mi equipo")
                    .icon(&icons::SEARCH)
                    .enabled(!s.searching())
                    .on(look, |s, _| s.start_scan()),
                button("pick", "Elegir carpeta")
                    .ghost()
                    .icon(&icons::FOLDER)
                    .on(look, move |s, tx| s.choose_folder(Some(i), tx)),
            ],
        ),
        Status::NotInstalled => notice(
            look,
            Tone::Info,
            "Un clic y listo",
            "Se copia PokePeer junto al juego y se guarda una copia de su configuración. No se modifican el juego ni tus partidas, y puedes quitarlo cuando quieras.",
            Vec::new(),
        ),
        Status::NeedsRepair(problem) => notice(
            look,
            Tone::Bad,
            "La instalación está incompleta",
            match problem {
                Problem::ConfigUnreadable => {
                    "El archivo mkxp.json del juego está dañado. Cópialo de nuevo desde la descarga original y pulsa Reparar."
                }
                Problem::MissingFiles => "Faltan archivos de PokePeer (quizá los apartó el antivirus). Pulsa Reparar.",
                Problem::ModifiedFiles => {
                    "Hay archivos de PokePeer cambiados. Pulsa Reparar para volver a la versión correcta."
                }
            },
            Vec::new(),
        ),
        Status::Newer => notice(
            look,
            Tone::Info,
            "Este juego tiene un PokePeer más nuevo",
            "Puedes jugar con normalidad. Actualiza la aplicación para gestionarlo desde aquí.",
            vec![button("downgrade", "Volver a la versión de la app").ghost().on(look, move |s, _| s.install(i))],
        ),
        Status::UpdateAvailable => notice(
            look,
            Tone::Warn,
            "Hay una versión nueva de PokePeer para este juego",
            "Tú y tu amigo necesitáis la misma versión para jugar juntos.",
            Vec::new(),
        ),
        Status::Ready if slot.just_installed => {
            notice(look, Tone::Good, "¡Listo para jugar!", slot.def.open_menu, Vec::new())
        }
        Status::Ready => return None,
    };
    Some(notice_.key("state-notice"))
}

/// Como se usa el mod: todo ocurre dentro del juego.
fn how_to(look: &Look, slot: &Slot) -> El {
    panel(look, "Dentro del juego")
        .child(step(look, 1, "Tú y tu amigo necesitáis el mismo juego y la misma versión de PokePeer."))
        .child(step(look, 2, slot.def.open_menu))
        .child(step(look, 3, "Uno elige «Crear sala online»: su código se copia solo. Que lo envíe por chat."))
        .child(step(look, 4, "El otro elige «Unirse online», pega el código con Ctrl+V y devuelve el suyo. Al pegarlo, quedáis conectados."))
}

fn features(look: &Look, slot: &Slot) -> El {
    panel(look, "Qué añade al juego").children(slot.def.features.iter().map(|f| {
        let (glyph, color) =
            if f.available { (&icons::CHECK, look.tone(Tone::Good)) } else { (&icons::MINUS, look.faint) };
        row()
            .w_full()
            .gap(10.0)
            .items_start()
            .child(el().size(20.0, 20.0).center().child(icon(glyph, 16.0).color(color)))
            .child(
                col()
                    .grow(1.0)
                    .shrink()
                    .child(para(f.name, type_::STRONG, if f.available { look.text } else { look.muted }))
                    .child(para(f.note, type_::SMALL, look.faint)),
            )
    }))
}

fn folder_panel(s: &State, look: &Look, i: usize) -> El {
    let slot = &s.games[i];
    let Some(path) = slot.path().map(|p| p.to_path_buf()) else {
        return panel(look, "Carpeta del juego").child(para("Sin elegir.", type_::BODY, look.muted));
    };
    let mut body = panel(look, "Carpeta del juego").child(
        text(path.display().to_string())
            .font(type_::SMALL)
            .color(look.muted)
            .truncate_middle()
            .w_full()
            .selectable(true),
    );
    if let Some(c) = &slot.compat {
        let version = c.version.as_ref().map(|v| format!(" {v}")).unwrap_or_default();
        let note = if c.verified { "comprobada" } else { "sin comprobar" };
        body = body.child(para(format!("Versión del juego{version}: {note}."), type_::SMALL, look.faint));
    }
    let installed = !matches!(slot.status(), Status::NotInstalled | Status::NotFound | Status::FolderGone);
    let open = path.clone();
    let copies = slot.copies().len();
    let mut actions = row()
        .gap(8.0)
        .flex_wrap()
        .child(button("open-folder", "Abrir").icon(&icons::FOLDER).on(look, move |s, tx| s.open_path(&open, tx)))
        .child(button("change-folder", "Cambiar carpeta").ghost().enabled(slot.task.is_none()).on(
            look,
            move |s, tx| {
                if copies > 1 {
                    s.dialog = Some(Dialog::Folders { game: i });
                } else {
                    s.choose_folder(Some(i), tx);
                }
            },
        ));
    if installed {
        actions = actions
            .child(
                button("repair", "Reinstalar").ghost().enabled(slot.task.is_none()).on(look, move |s, _| s.install(i)),
            )
            .child(
                button("remove", "Quitar PokePeer")
                    .kind(Kind::Danger)
                    .icon(&icons::TRASH)
                    .enabled(slot.task.is_none())
                    .on(look, move |s, _| s.dialog = Some(Dialog::Remove { game: i })),
            );
    }
    body.child(actions)
}
