//! Ajustes: pocos y en palabras corrientes.

use pokepeer_core::store::Theme;
use pokepeer_core::update::REPOSITORY_URL;
use rune::{El, col, row};
use rune_kit::{Loader, SegmentedControl, Switch};

use crate::icons;
use crate::state::{APP_VERSION, AppUpdate, State};
use crate::theme::{Look, Tone, type_};
use crate::widgets::{button, line, notice, page_header, panel, para};

const THEMES: [(Theme, &str); 3] =
    [(Theme::Dark, "Oscuro"), (Theme::Light, "Claro"), (Theme::System, "Como el sistema")];

pub fn view(s: &State, look: &Look) -> El {
    col()
        .w_full()
        .gap(18.0)
        .child(page_header(look, "Ajustes", "Todo se guarda solo.", Vec::new()))
        .child(appearance(s, look))
        .child(updates(s, look))
        .child(games(s, look))
        .child(this_computer(s, look))
        .child(about(s, look))
}

fn setting(look: &Look, title: &str, detail: &str, control: El) -> El {
    row()
        .w_full()
        .gap(16.0)
        .items_center()
        .child(col().grow(1.0).shrink().child(para(title, type_::STRONG, look.text)).child(para(
            detail,
            type_::SMALL,
            look.muted,
        )))
        .child(control)
}

fn toggle(look: &Look, key: &str, label: &str, on: bool, flip: fn(&mut State)) -> El {
    Switch::new(on).label(label).hide_label().on_toggle(flip).build(&look.kit).key(key.to_string())
}

fn appearance(s: &State, look: &Look) -> El {
    let selected = THEMES.iter().position(|(t, _)| *t == s.settings.theme);
    let names: Vec<&str> = THEMES.iter().map(|(_, n)| *n).collect();
    panel(look, "Apariencia")
        .child(setting(
            look,
            "Tema",
            "Colores de la aplicación.",
            SegmentedControl::new(&names, selected)
                .label("Tema")
                .fit()
                .on_pick(|s: &mut State, i, tx| {
                    if let Some((theme, _)) = THEMES.get(i) {
                        s.set_theme(*theme, tx);
                    }
                })
                .build(&look.kit),
        ))
        .child(setting(
            look,
            "Reducir animaciones",
            "Cambios de pantalla sin movimiento.",
            toggle(look, "reduce-motion", "Reducir animaciones", s.settings.reduce_motion, |s| {
                s.settings.reduce_motion = !s.settings.reduce_motion;
                s.save_settings();
            }),
        ))
}

fn updates(s: &State, look: &Look) -> El {
    let mut body = panel(look, "Actualizaciones")
        .child(setting(
            look,
            "Buscar al abrir",
            "Avisa cuando haya una versión nueva.",
            toggle(look, "check-updates", "Buscar actualizaciones al abrir", s.settings.check_updates, |s| {
                s.settings.check_updates = !s.settings.check_updates;
                s.save_settings();
            }),
        ))
        .child(setting(
            look,
            "Incluir versiones de prueba",
            "PokePeer está en beta: casi todas las versiones lo son.",
            toggle(look, "include-betas", "Incluir versiones de prueba", s.settings.include_betas, |s| {
                s.settings.include_betas = !s.settings.include_betas;
                s.save_settings();
            }),
        ));
    let status = match (&s.updates.app, &s.updates.app_state) {
        _ if s.updates.checking => "Buscando…".to_string(),
        (_, AppUpdate::Downloading) => "Descargando y comprobando…".to_string(),
        (_, AppUpdate::Ready) => "Actualización instalada. Falta reiniciar PokePeer.".to_string(),
        (Some(u), _) => format!("Disponible la versión {} (tienes la {APP_VERSION}).", u.version),
        (None, _) if s.updates.failed => {
            format!("No se ha podido comprobar si hay una versión nueva. Tienes la {APP_VERSION}.")
        }
        (None, _) if s.updates.checked => {
            let games = s.games.iter().filter(|g| g.release.is_some()).count();
            if games > 0 {
                "La aplicación está al día. Hay versión nueva para tus juegos: mira Inicio.".to_string()
            } else {
                "Tienes la última versión.".to_string()
            }
        }
        (None, _) => format!("Versión instalada: {APP_VERSION}."),
    };
    let busy = s.updates.checking || s.updates.app_state == AppUpdate::Downloading;
    let mut line_ = row().w_full().gap(12.0).items_center();
    if busy {
        line_ = line_.child(Loader::new().size(16.0).color(look.accent).build(&look.kit));
    }
    line_ = line_.child(rune::col().grow(1.0).shrink().child(para(status, type_::BODY, look.muted)));
    if s.updates.app.is_some() && s.updates.app_state == AppUpdate::Idle {
        line_ = line_.child(
            button("app-update", "Actualizar todo")
                .primary()
                .icon(&icons::DOWNLOAD)
                .enabled(!s.busy())
                .on(look, |s, _| s.update_all()),
        );
    }
    if s.updates.app_state == AppUpdate::Ready {
        line_ = line_.child(
            button("app-restart", "Reiniciar")
                .primary()
                .icon(&icons::REFRESH)
                .enabled(!s.busy())
                .on(look, |s, tx| s.restart(tx)),
        );
    }
    line_ = line_.child(button("check-now", "Buscar ahora").enabled(!busy).on(look, |s, _| s.check_updates(true)));
    body = body.child(line_);
    if let Some(t) = &s.updates.trouble {
        body = body.child(notice(look, Tone::Bad, &t.title, &t.advice, Vec::new()).role("alert"));
    }
    body
}

fn games(s: &State, look: &Look) -> El {
    panel(look, "Juegos").child(
        row()
            .gap(8.0)
            .flex_wrap()
            .child(
                button("settings-scan", "Buscar juegos en mi equipo").icon(&icons::SEARCH).enabled(!s.searching()).on(
                    look,
                    |s, _| {
                        s.page = crate::state::Page::Home;
                        s.start_scan();
                    },
                ),
            )
            .child(button("settings-wizard", "Repetir el asistente").ghost().on(look, |s, _| s.begin_wizard())),
    )
}

fn this_computer(s: &State, look: &Look) -> El {
    let body = panel(look, "PokePeer en este equipo");
    if s.installed_here {
        body.child(para(
            if cfg!(windows) {
                "Instalado: lo tienes en el Escritorio y en el menú Inicio."
            } else {
                "Instalado: lo tienes en el menú de aplicaciones."
            },
            type_::BODY,
            look.muted,
        ))
        .child(
            row().child(
                button("self-remove", "Quitar PokePeer de este equipo")
                    .ghost()
                    .icon(&icons::TRASH)
                    .on(look, |s, _| s.dialog = Some(crate::state::Dialog::SelfRemove)),
            ),
        )
    } else {
        body.child(para(
            if cfg!(windows) {
                "Ahora mismo se está ejecutando desde donde lo descargaste. Instálalo para tenerlo siempre a mano. No hace falta ser administrador."
            } else {
                "Instálalo para tenerlo en el menú de aplicaciones. No hace falta ser administrador."
            },
            type_::BODY,
            look.muted,
        ))
        .child(row().child(
            button("self-install", "Instalar en este equipo").primary().icon(&icons::DOWNLOAD).on(look, |s, _| s.install_self()),
        ))
    }
}

fn about(s: &State, look: &Look) -> El {
    let data = s.store.root().to_path_buf();
    panel(look, "Acerca de")
        .child(line(format!("PokePeer {APP_VERSION}"), type_::STRONG, look.text))
        .child(para(
            "Proyecto de fans, sin ánimo de lucro y no oficial. No está afiliado ni respaldado por Nintendo, Game Freak, Creatures Inc., The Pokémon Company ni los autores de cada juego. No incluye ningún juego: necesitas tu propia copia.",
            type_::SMALL,
            look.muted,
        ))
        .child(
            row()
                .gap(8.0)
                .flex_wrap()
                .child(button("project", "Página del proyecto").ghost().icon(&icons::EXTERNAL).on(look, |s, tx| s.open_url(REPOSITORY_URL, tx)))
                .child(button("data-folder", "Carpeta de datos").ghost().icon(&icons::FOLDER).on(look, move |s, tx| s.open_path(&data, tx))),
        )
}
