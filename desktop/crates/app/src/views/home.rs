//! Inicio: los juegos como tarjetas.

use rune::tok::motion;
use rune::{Cursor, El, col, el, icon, row, text};
use rune_kit::Loader;

use super::artwork;
use crate::icons;
use crate::state::{AppUpdate, Page, State, Status, Task};
use crate::theme::{Look, Tone, type_};
use crate::widgets::{Button, button, card, line, notice, page_header, para, progress};

pub fn view(s: &State, look: &Look) -> El {
    let mut page = col().w_full().gap(20.0).child(page_header(
        look,
        "Tus juegos",
        "Elige un juego para prepararlo o empezar a jugar.",
        vec![
            button("home-scan", "Buscar juegos")
                .icon(&icons::SEARCH)
                .enabled(!s.searching())
                .on(look, |s, _| s.start_scan()),
            button("home-add", "Añadir carpeta").icon(&icons::PLUS).on(look, |s, tx| s.choose_folder(None, tx)),
        ],
    ));
    if let Some(scan) = &s.scan {
        page = page.child(searching(look, scan.folders, &scan.current));
    }
    if s.updates.app.is_some() && s.updates.app_state == AppUpdate::Idle {
        page = page.child(notice(
            look,
            Tone::Info,
            "Hay una versión nueva de PokePeer",
            "Se instala en un momento y conserva tus juegos, amigos y ajustes.",
            vec![button("home-update", "Ver actualización").on(look, |s, _| s.page = Page::Settings)],
        ));
    }
    if !s.searching() && s.games.iter().all(|g| g.status() == Status::NotFound) {
        page = page.child(notice(
            look,
            Tone::Warn,
            "Todavía no he encontrado tus juegos",
            "Pulsa «Buscar juegos», elige la carpeta que contiene Game.exe o arrástrala a esta ventana. Si la descargaste en .zip, descomprímela antes.",
            Vec::new(),
        ));
    }
    page.child(
        el().key("game-grid")
            .w_full()
            .gap(20.0)
            .auto_fill_columns(330.0)
            .children((0..s.games.len()).map(|i| game_card(s, look, i))),
    )
    .child(how_it_works(look))
    .child(para(
        "Consejo: también puedes arrastrar la carpeta de un juego a esta ventana.",
        type_::SMALL,
        look.faint,
    ))
}

fn how_it_works(look: &Look) -> El {
    let steps = [
        (&icons::DOWNLOAD, "1. Instala PokePeer", "Un clic. Tu amigo tiene que hacer lo mismo."),
        (&icons::PLAY, "2. Abre el juego", "La ficha de cada juego explica cómo abrir el menú Online."),
        (&icons::LINK, "3. Conectad desde el juego", "Todo se hace en el menú Online, con dos códigos por chat."),
    ];
    el().key("how-it-works").w_full().gap(14.0).auto_fill_columns(220.0).children(steps.into_iter().map(
        |(glyph, head, body)| {
            row()
                .padding(14.0)
                .gap(12.0)
                .items_start()
                .radius(14.0)
                .border(1.0, look.line)
                .child(
                    el().size(30.0, 30.0)
                        .radius(9.0)
                        .center()
                        .fill(look.accent.alpha(0.14))
                        .child(icon(glyph, 16.0).color(look.accent)),
                )
                .child(col().grow(1.0).shrink().gap(2.0).child(para(head, type_::STRONG, look.text)).child(para(
                    body,
                    type_::SMALL,
                    look.muted,
                )))
        },
    ))
}

pub fn searching(look: &Look, folders: usize, current: &str) -> El {
    card(look).key("searching").w_full().padding(14.0).child(
        row()
            .w_full()
            .gap(14.0)
            .items_center()
            .child(Loader::new().size(18.0).color(look.accent).build(&look.kit))
            .child(
                col()
                    .grow(1.0)
                    .shrink()
                    .child(line(format!("Buscando juegos… {folders} carpetas revisadas"), type_::STRONG, look.text))
                    .child(text(current.to_string()).font(type_::SMALL).color(look.faint).truncate_middle().w_full()),
            )
            .child(button("scan-stop", "Parar").ghost().on(look, |s, _| s.stop_scan())),
    )
}

/// El boton principal de un juego segun su situacion.
pub fn main_action(s: &State, look: &Look, i: usize, key: &str, large: bool) -> El {
    let slot = &s.games[i];
    let make = |label: &str| -> Button {
        let b = button(format!("{key}-{}", slot.def.id), label);
        if large { b.large() } else { b }
    };
    let busy = slot.task.is_some();
    match slot.status() {
        Status::NotFound | Status::FolderGone => {
            make("Elegir carpeta").primary().icon(&icons::FOLDER).on(look, move |s, tx| s.choose_folder(Some(i), tx))
        }
        Status::NotInstalled => {
            make("Instalar PokePeer").primary().icon(&icons::DOWNLOAD).enabled(!busy).on(look, move |s, _| s.install(i))
        }
        Status::UpdateAvailable => {
            make("Actualizar").primary().icon(&icons::DOWNLOAD).enabled(!busy).on(look, move |s, _| s.install(i))
        }
        Status::NeedsRepair(_) => {
            make("Reparar").primary().icon(&icons::REFRESH).enabled(!busy).on(look, move |s, _| s.install(i))
        }
        Status::Ready | Status::Newer => {
            make("Jugar").primary().icon(&icons::PLAY).enabled(!busy).on(look, move |s, _| s.play(i))
        }
    }
}

fn game_card(s: &State, look: &Look, i: usize) -> El {
    let slot = &s.games[i];
    let open = move |s: &mut State| s.page = Page::Game(i);
    let art = artwork(s, look, i, 172.0, [18.0, 18.0, 0.0, 0.0])
        .key(format!("art-{}", slot.def.id))
        .role("button")
        .label(format!("Ver {}", slot.def.name))
        .focusable(true)
        .cursor(Cursor::Pointer)
        .hover_brightness(1.08)
        .motion(motion::SNAPPY)
        .on_press(open);

    let mut footer = col().w_full().padding(16.0).gap(12.0).child(
        col().w_full().gap(2.0).child(line(slot.def.name, type_::HEADING, look.text)).child(line(
            slot.def.tagline,
            type_::SMALL,
            look.muted,
        )),
    );
    footer = match &slot.task {
        Some(task) => footer.child(task_line(look, slot.def.id, task)),
        None => {
            let mut actions = row().w_full().gap(8.0).items_center().child(main_action(s, look, i, "card", false));
            if slot.status() == Status::UpdateAvailable {
                actions = actions
                    .child(button(format!("card-play-{}", slot.def.id), "Jugar").on(look, move |s, _| s.play(i)));
            }
            actions = actions.child(el().grow(1.0)).child(
                button(format!("details-{}", slot.def.id), "Detalles")
                    .ghost()
                    .on(look, move |s, _| s.page = Page::Game(i)),
            );
            footer.child(actions)
        }
    };
    if slot.trouble.is_some() {
        footer = footer.child(
            row()
                .w_full()
                .gap(8.0)
                .items_center()
                .child(icon(&icons::ALERT, 15.0).color(look.tone(Tone::Bad)))
                .child(line("Algo ha fallado: entra en Detalles.", type_::SMALL, look.muted)),
        );
    }
    card(look).key(format!("tile-{}", slot.def.id)).w_full().child(art).child(footer)
}

fn task_line(look: &Look, id: &str, task: &Task) -> El {
    let (label, fraction) = match task {
        Task::Installing { step, fraction } => (step.label(), Some(*fraction)),
        Task::Removing => ("Quitando PokePeer…", None),
        Task::Downloading => ("Descargando la última versión…", None),
    };
    let row_ = row()
        .w_full()
        .gap(10.0)
        .items_center()
        .child(Loader::new().size(16.0).color(look.accent).build(&look.kit))
        .child(line(label, type_::SMALL, look.muted));
    let mut out = col().w_full().h(34.0).justify_center().gap(6.0).child(row_);
    if let Some(f) = fraction {
        out = out.child(progress(look, &format!("card-progress-{id}"), f, label));
    }
    out
}
