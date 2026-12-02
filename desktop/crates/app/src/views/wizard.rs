//! Asistente de la primera vez: buscar, elegir, instalar y a jugar.

use rune::{El, ScrollSpec, SurfaceFit, Transition, col, el, icon, row, text};
use rune_kit::{Checkbox, Loader};

use super::dialogs::copy_row;
use super::home::searching;
use crate::art::ready;
use crate::icons;
use crate::state::{State, Status, Task, Wizard, WizardStep};
use crate::theme::{Look, Tone, type_};
use crate::widgets::{button, card, line, notice, para, progress};

const STEPS: [&str; 4] = ["Bienvenida", "Tus juegos", "Instalación", "A jugar"];

pub fn view(s: &State, look: &Look, w: &Wizard) -> El {
    let (content, footer) = match w.step {
        WizardStep::Welcome => welcome(s, look),
        WizardStep::Search => search(s, look, w),
        WizardStep::Install => installing(s, look, w),
        WizardStep::Done => done(s, look, w),
    };
    let at = match w.step {
        WizardStep::Welcome => 0,
        WizardStep::Search => 1,
        WizardStep::Install => 2,
        WizardStep::Done => 3,
    };
    let dots = row()
        .role("status")
        .label(format!("Paso {} de {}: {}", at + 1, STEPS.len(), STEPS[at]))
        .gap(8.0)
        .items_center()
        .justify_center()
        .children((0..STEPS.len()).map(|n| {
            el().key(format!("dot-{n}"))
                .size(if n == at { 26.0 } else { 8.0 }, 8.0)
                .radius(4.0)
                .fill(if n <= at { look.accent } else { look.raised })
                .animate_layout()
        }));
    col().key("wizard").w_full().h_full().items_center().padding(24.0).gap(16.0).child(dots).child(
        card(look)
            .w_full()
            .max_w(660.0)
            .grow(1.0)
            .min_h(0.0)
            .child(
                col()
                    .key(format!("wizard-step-{at}"))
                    .w_full()
                    .grow(1.0)
                    .min_h(0.0)
                    .scroll(ScrollSpec::default())
                    .transition(Transition::offset(24.0, 0.0).combined(Transition::opacity()))
                    .child(col().w_full().padding(30.0).gap(16.0).children(content)),
            )
            .child(
                row()
                    .w_full()
                    .padding(18.0)
                    .gap(10.0)
                    .items_center()
                    .border_sides([1.0, 0.0, 0.0, 0.0], look.line)
                    .children(footer),
            ),
    )
}

type Parts = (Vec<El>, Vec<El>);

fn title(look: &Look, heading: &str, sub: &str) -> El {
    col().w_full().gap(6.0).child(para(heading, type_::DISPLAY, look.text)).child(para(sub, type_::BODY, look.muted))
}

fn welcome(s: &State, look: &Look) -> Parts {
    let mut content = Vec::new();
    if let Some(logo) = ready(Some(&s.art.brand)) {
        content.push(
            row().w_full().justify_center().child(el().size(108.0, 108.0).pixels_fit(logo.pixels(), SurfaceFit::Fit)),
        );
    }
    content.push(title(
        look,
        "Te damos la bienvenida a PokePeer",
        "Prepara tus juegos de Pokémon para intercambiar y combatir con tus amigos, sin tocar archivos.",
    ));
    for (glyph, head, body) in [
        (&icons::SEARCH, "Encuentra tus juegos", "Los busco por tu equipo; si no aparecen, me dices dónde están."),
        (
            &icons::DOWNLOAD,
            "Los prepara con un clic",
            "Con copia de seguridad. No se cambian el juego ni tus partidas.",
        ),
        (&icons::LINK, "Juega con tu amigo", "La conexión se hace dentro del juego, en su menú Online."),
    ] {
        content.push(
            row()
                .w_full()
                .gap(14.0)
                .items_center()
                .child(
                    el().size(40.0, 40.0)
                        .radius(12.0)
                        .center()
                        .fill(look.accent.alpha(0.14))
                        .child(icon(glyph, 20.0).color(look.accent)),
                )
                .child(col().grow(1.0).shrink().child(para(head, type_::STRONG, look.text)).child(para(
                    body,
                    type_::SMALL,
                    look.muted,
                ))),
        );
    }
    content.push(para(
        "Necesitas tu propia copia de cada juego. Proyecto de fans, no oficial. Al terminar se comprueba si hay versiones nuevas (se puede desactivar en Ajustes).",
        type_::SMALL,
        look.faint,
    ));
    let footer = vec![
        button("wizard-skip", "Ahora no").ghost().on(look, |s, _| s.finish_wizard()),
        el().grow(1.0),
        button("wizard-start", "Empezar").primary().large().on(look, |s, _| s.wizard_search()),
    ];
    (content, footer)
}

fn search(s: &State, look: &Look, w: &Wizard) -> Parts {
    let mut content = vec![title(
        look,
        "Tus juegos",
        "Marca los que quieras preparar. También puedes arrastrar aquí la carpeta de un juego.",
    )];
    if let Some(scan) = &s.scan {
        content.push(searching(look, scan.folders, &scan.current));
        // Lo que ya ha aparecido, mientras sigue la busqueda.
        for found in &scan.found {
            content.push(
                row()
                    .w_full()
                    .gap(10.0)
                    .items_center()
                    .child(icon(&icons::CHECK, 16.0).color(look.tone(Tone::Good)))
                    .child(
                        text(format!("{} · {}", found.game.name, found.path.display()))
                            .font(type_::SMALL)
                            .color(look.muted)
                            .truncate_middle()
                            .grow(1.0),
                    ),
            );
        }
    } else {
        for (i, slot) in s.games.iter().enumerate() {
            content.push(found_game(s, look, w, i, slot.status()));
        }
        if s.games.iter().all(|g| g.status() == Status::NotFound) {
            content.push(notice(
                look,
                Tone::Warn,
                "No he encontrado ningún juego",
                "Si lo descargaste en .zip, descomprímelo primero. Después elige la carpeta que contiene Game.exe.",
                vec![button("wizard-again", "Buscar otra vez").icon(&icons::REFRESH).on(look, |s, _| s.start_scan())],
            ));
        }
    }
    let chosen = w.chosen.iter().enumerate().any(|(i, c)| *c && s.games[i].status() != Status::NotFound);
    let label = if s.wizard_pending().is_empty() { "Continuar" } else { "Instalar PokePeer" };
    let footer = vec![
        button("wizard-skip", "Saltar").ghost().on(look, |s, _| s.finish_wizard()),
        el().grow(1.0),
        button("wizard-folder", "Elegir carpeta").icon(&icons::FOLDER).on(look, |s, tx| s.choose_folder(None, tx)),
        button("wizard-next", label)
            .primary()
            .large()
            .enabled(s.scan.is_none() && chosen)
            .on(look, |s, _| s.wizard_install()),
    ];
    (content, footer)
}

fn found_game(s: &State, look: &Look, w: &Wizard, i: usize, status: Status) -> El {
    let slot = &s.games[i];
    let present = !matches!(status, Status::NotFound | Status::FolderGone);
    let checked = present && w.chosen.get(i) == Some(&true);
    let (badge_text, tone) = status.badge();
    let mut head = row().w_full().gap(12.0).items_center();
    if present {
        head = head.child(
            Checkbox::new(checked)
                .label(format!("Preparar {}", slot.def.name))
                .hide_label()
                .on_toggle(move |s: &mut State| {
                    if let Some(c) = s.wizard.as_mut().and_then(|w| w.chosen.get_mut(i)) {
                        *c = !*c;
                    }
                })
                .build(&look.kit)
                .key(format!("choose-{}", slot.def.id)),
        );
    }
    head = head
        .child(col().grow(1.0).shrink().child(line(slot.def.name, type_::HEADING, look.text)).child(line(
            slot.def.tagline,
            type_::SMALL,
            look.muted,
        )))
        .child(crate::widgets::badge(look, badge_text, tone));
    let mut body =
        card(look).key(format!("found-{}", slot.def.id)).w_full().padding(16.0).gap(8.0).fill(look.raised).child(head);
    if present {
        let copies = slot.copies();
        let several = copies.len() > 1;
        for (n, path) in copies.into_iter().enumerate() {
            if several {
                let target = path.clone();
                body = body.child(copy_row(
                    look,
                    slot.def,
                    &format!("wizard-copy-{}-{n}", slot.def.id),
                    &path,
                    n == 0,
                    move |s| {
                        s.use_copy(i, target.clone());
                    },
                ));
            } else {
                body = body.child(
                    text(path.display().to_string()).font(type_::SMALL).color(look.faint).truncate_middle().w_full(),
                );
            }
        }
    }
    body
}

fn installing(s: &State, look: &Look, w: &Wizard) -> Parts {
    let mut content = vec![title(look, "Preparando tus juegos", "Tarda solo unos segundos.")];
    let mut working = false;
    for (i, slot) in s.games.iter().enumerate() {
        if w.chosen.get(i) != Some(&true) {
            continue;
        }
        let mut body =
            card(look).key(format!("installing-{}", slot.def.id)).w_full().padding(16.0).gap(10.0).fill(look.raised);
        body = body.child(line(slot.def.name, type_::HEADING, look.text));
        match &slot.task {
            Some(task) => {
                working = true;
                let (label, fraction) = match task {
                    Task::Installing { step, fraction } => (step.label(), *fraction),
                    Task::Downloading => ("Descargando la última versión…", 0.0),
                    _ => ("Un momento…", 0.0),
                };
                body = body
                    .child(
                        row()
                            .gap(10.0)
                            .items_center()
                            .child(Loader::new().size(16.0).color(look.accent).build(&look.kit))
                            .child(text(label).font(type_::BODY).color(look.muted)),
                    )
                    .child(progress(look, &format!("wizard-progress-{}", slot.def.id), fraction, label));
            }
            None => match &slot.trouble {
                Some(t) => {
                    body = body.child(
                        notice(
                            look,
                            Tone::Bad,
                            &t.title,
                            &t.advice,
                            vec![
                                button(format!("wizard-retry-{}", slot.def.id), "Reintentar")
                                    .icon(&icons::REFRESH)
                                    .on(look, move |s, _| s.install(i)),
                            ],
                        )
                        .role("alert"),
                    );
                }
                None => {
                    body = body.child(
                        row()
                            .gap(10.0)
                            .items_center()
                            .child(icon(&icons::CHECK, 18.0).color(look.tone(Tone::Good)))
                            .child(text("Listo").font(type_::BODY).color(look.muted)),
                    );
                }
            },
        }
        content.push(body);
    }
    let footer = vec![
        el().grow(1.0),
        button("wizard-continue", "Continuar").primary().large().enabled(!working).on(look, |s, _| {
            if let Some(w) = &mut s.wizard {
                w.step = WizardStep::Done;
            }
        }),
    ];
    (content, footer)
}

fn done(s: &State, look: &Look, w: &Wizard) -> Parts {
    let ready_games: Vec<usize> =
        (0..s.games.len()).filter(|&i| w.chosen.get(i) == Some(&true) && s.games[i].status().playable()).collect();
    let mut content = vec![if ready_games.is_empty() {
        title(look, "Casi está", "Puedes preparar tus juegos cuando quieras desde Inicio.")
    } else {
        title(look, "¡Todo listo!", "Así se abre el menú Online en cada juego:")
    }];
    for i in ready_games {
        let slot = &s.games[i];
        content.push(
            card(look).key(format!("done-{}", slot.def.id)).w_full().padding(16.0).fill(look.raised).child(
                row()
                    .w_full()
                    .gap(14.0)
                    .items_center()
                    .child(
                        col()
                            .grow(1.0)
                            .shrink()
                            .gap(3.0)
                            .child(para(slot.def.name, type_::HEADING, look.text))
                            .child(para(slot.def.open_menu, type_::SMALL, look.muted)),
                    )
                    .child(button(format!("done-play-{}", slot.def.id), "Jugar").icon(&icons::PLAY).on(
                        look,
                        move |s, _| {
                            s.finish_wizard();
                            s.play(i);
                        },
                    )),
            ),
        );
    }
    if !s.installed_here {
        content.push(notice(
            look,
            Tone::Info,
            "¿Lo dejamos a mano?",
            if cfg!(windows) {
                "Instala PokePeer en este equipo para tenerlo en el Escritorio y en el menú Inicio."
            } else {
                "Instala PokePeer en este equipo para tenerlo en el menú de aplicaciones."
            },
            vec![
                button("wizard-self-install", "Instalar en este equipo")
                    .icon(&icons::DOWNLOAD)
                    .on(look, |s, _| s.install_self()),
            ],
        ));
    }
    let footer = vec![
        el().grow(1.0),
        button("wizard-finish", "Ir al inicio").primary().large().on(look, |s, _| s.finish_wizard()),
    ];
    (content, footer)
}
