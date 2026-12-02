//! Ventanas de confirmacion y formularios.

use pokepeer_core::games;
use rune::{El, col, el, row, text};
use rune_kit::Dialog;

use crate::icons;
use crate::state::{Dialog as Open, State};
use crate::theme::{Look, type_};
use crate::widgets::{Kind, button, line, para};

pub fn build(s: &State, look: &Look, layer: &mut Vec<El>) {
    let Some(dialog) = &s.dialog else { return };
    let close = |s: &mut State| s.dialog = None;
    let cancel = || button("dialog-cancel", "Cancelar").ghost().on(look, |s, _| s.dialog = None);
    let footer = |buttons: [El; 2]| row().w_full().pt(6.0).gap(8.0).justify_end().children(buttons);
    let body = || col().w_full().px(24.0).pb(20.0).gap(14.0);
    let confirm = |key: &str, title: String, text_: String, action: El, layer: &mut Vec<El>| {
        Dialog::new(key, title)
            .open(true)
            .fit()
            .width(440.0)
            .close_label("Cerrar")
            .on_close(close)
            .child(body().child(para(text_, type_::BODY, look.muted)).child(footer([cancel(), action])))
            .build(&look.kit, layer);
    };
    match dialog {
        Open::Remove { game } => {
            let i = *game;
            confirm(
                "remove",
                format!("¿Quitar PokePeer de {}?", s.games[i].def.name),
                "El juego volverá a estar como antes. Tus partidas, el historial de intercambios y las copias de seguridad se conservan.".into(),
                button("confirm-remove", "Quitar PokePeer").kind(Kind::Danger).on(look, move |s, _| s.remove(i)),
                layer,
            );
        }
        Open::Downgrade { game } => {
            let i = *game;
            let slot = &s.games[i];
            confirm(
                "downgrade",
                "¿Volver a una versión anterior?".into(),
                format!(
                    "El juego tiene PokePeer {} y esta aplicación trae la {}. Solo hazlo si tu amigo usa la versión anterior.",
                    slot.installed_version().map_or("?".into(), |v| v.to_string()),
                    slot.payload.version
                ),
                button("confirm-downgrade", "Instalar la anterior").primary().on(look, move |s, _| s.run_install(i)),
                layer,
            );
        }
        Open::SelfRemove => confirm(
            "self-remove",
            "¿Quitar PokePeer de este equipo?".into(),
            "Se borran el programa instalado y sus accesos. Los juegos siguen como están y tus ajustes y copias se conservan.".into(),
            button("confirm-self-remove", "Quitar").kind(Kind::Danger).on(look, |s, tx| s.remove_self(tx)),
            layer,
        ),
        Open::Folders { game } => folders(s, look, *game, layer),
    }
}

fn folders(s: &State, look: &Look, i: usize, layer: &mut Vec<El>) {
    let slot = &s.games[i];
    let mut body = col().w_full().px(24.0).pb(20.0).gap(10.0);
    for (n, path) in slot.copies().into_iter().enumerate() {
        body = body.child(copy_row(look, slot.def, &format!("copy-{n}"), &path, n == 0, {
            let path = path.clone();
            move |s: &mut State| {
                s.dialog = None;
                s.use_copy(i, path.clone());
            }
        }));
    }
    body = body.child(
        row()
            .w_full()
            .pt(4.0)
            .gap(8.0)
            .justify_end()
            .child(button("dialog-cancel", "Cancelar").ghost().on(look, |s, _| s.dialog = None))
            .child(button("folders-other", "Elegir otra carpeta").icon(&icons::FOLDER).on(look, move |s, tx| {
                s.dialog = None;
                s.choose_folder(Some(i), tx);
            })),
    );
    Dialog::new("folders", format!("Copias de {}", slot.def.name))
        .open(true)
        .fit()
        .width(560.0)
        .close_label("Cerrar")
        .on_close(|s: &mut State| s.dialog = None)
        .child(body)
        .build(&look.kit, layer);
}

/// Una copia del juego que se puede elegir.
pub fn copy_row(
    look: &Look,
    def: &games::Game,
    key: &str,
    path: &std::path::Path,
    selected: bool,
    pick: impl Fn(&mut State) + 'static,
) -> El {
    let note = match games::compatibility(def, path) {
        Some(c) => {
            let version = c.version.map(|v| format!(" {v}")).unwrap_or_default();
            format!("Versión{version} {}", if c.verified { "comprobada" } else { "sin comprobar" })
        }
        None => "No se puede leer".into(),
    };
    row()
        .key(key.to_string())
        .role("radio")
        .label(format!("{} — {note}", path.display()))
        .checked(selected)
        .w_full()
        .padding(12.0)
        .gap(12.0)
        .items_center()
        .radius(12.0)
        .fill(if selected { look.accent.alpha(0.10) } else { look.raised })
        .border(1.0, if selected { look.accent.alpha(0.55) } else { look.line })
        .hover(look.hover)
        .focusable(true)
        .cursor(rune::Cursor::Pointer)
        .child(
            el().size(18.0, 18.0)
                .radius(9.0)
                .center()
                .border(2.0, if selected { look.accent } else { look.faint })
                .child(el().size(8.0, 8.0).radius(4.0).fill(if selected {
                    look.accent
                } else {
                    rune::Color::TRANSPARENT
                })),
        )
        .child(
            col()
                .grow(1.0)
                .shrink()
                .child(text(path.display().to_string()).font(type_::BODY).color(look.text).truncate_middle().w_full())
                .child(line(note, type_::SMALL, look.faint)),
        )
        .on_press(pick)
}
