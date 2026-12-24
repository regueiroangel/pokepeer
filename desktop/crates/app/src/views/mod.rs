//! Interfaz: marco con barra lateral, paginas, dialogos y avisos.

mod dialogs;
mod game;
mod home;
mod settings;
mod wizard;

use rune::tok::motion;
use rune::{Color, Current, Cursor, Cx, El, Icon, ScrollSpec, SurfaceFit, Transition, col, el, icon, row, text};

use crate::art::ready;
use crate::icons;
use crate::state::{AppUpdate, Page, State, Task};
use crate::theme::{Look, Tone, type_};
use crate::widgets::{badge, button, dot, line, para};

pub const SIDEBAR: f32 = 232.0;

pub fn view(s: &State, cx: &mut Cx<State>) -> El {
    let look = Look::new(s.dark(cx.system_dark()));
    if s.settings.reduce_motion {
        cx.reduced_motion(true);
    }
    cx.foreground(look.text);
    let body = match &s.wizard {
        Some(w) => wizard::view(s, &look, w),
        None => shell(s, &look),
    };
    let mut layer = Vec::new();
    dialogs::build(s, &look, &mut layer);
    if let Some(t) = &s.toast {
        layer.push(toast(&look, &t.text, t.tone));
    }
    if s.dragging {
        layer.push(drop_veil(&look));
    }
    rune_kit::root(body, layer)
        .fill(look.bg)
        .on_drop_files(|s: &mut State, files, _| {
            s.dragging = false;
            let expected = match s.page {
                Page::Game(i) if s.wizard.is_none() => Some(i),
                _ => None,
            };
            if let Some(first) = files.first() {
                s.use_folder(first, expected);
            }
        })
        .on_drop_hover(|s: &mut State, over, _| s.dragging = over)
}

fn shell(s: &State, look: &Look) -> El {
    let page = match s.page {
        Page::Home => home::view(s, look),
        Page::Game(i) => game::view(s, look, i),
        Page::Settings => settings::view(s, look),
    };
    row().w_full().h_full().items_stretch().child(sidebar(s, look)).child(
        // La clave por pagina hace que cada una conserve su propio scroll.
        col()
            .key(format!("page-{:?}", s.page))
            .grow(1.0)
            .min_w(0.0)
            .h_full()
            .min_h(0.0)
            .scroll(ScrollSpec::default())
            .transition(Transition::opacity())
            .child(col().w_full().max_w(1040.0).px(32.0).pt(28.0).pb(40.0).gap(20.0).child(page)),
    )
}

fn sidebar(s: &State, look: &Look) -> El {
    let nav = |key: &'static str, label: &'static str, glyph: &'static Icon, page: Page| {
        let on = s.page == page || (page == Page::Home && matches!(s.page, Page::Game(_)));
        let ink = if on { look.text } else { look.muted };
        let mut item = row()
            .key(key)
            .role("button")
            .label(label)
            .w_full()
            .h(40.0)
            .px(12.0)
            .gap(12.0)
            .items_center()
            .radius(11.0)
            .fill(if on { look.raised } else { Color::TRANSPARENT })
            .hover(look.hover)
            .press_scale(0.98)
            .motion(motion::SNAPPY)
            .focusable(true)
            .cursor(Cursor::Pointer)
            .child(icon(glyph, 18.0).color(if on { look.accent } else { look.faint }))
            .child(text(label).font(type_::STRONG).color(ink))
            .on_press(move |s: &mut State| s.page = page);
        if on {
            item = item.current(Current::Page);
        }
        item
    };

    let mut brand = row().w_full().px(18.0).h(76.0).gap(11.0).items_center();
    if let Some(logo) = ready(Some(&s.art.brand)) {
        brand = brand.child(el().size(32.0, 32.0).pixels_fit(logo.pixels(), SurfaceFit::Fit));
    }
    let head = brand.child(text("PokePeer").font(type_::TITLE).color(look.text));
    let bar = col().w(SIDEBAR).h_full().fill(look.side).border_sides([0.0, 1.0, 0.0, 0.0], look.line).child(head);
    let mut menu = col()
        .w_full()
        .grow(1.0)
        .padding(14.0)
        .gap(4.0)
        .child(nav("nav-home", "Inicio", &icons::HOME, Page::Home))
        .child(nav("nav-settings", "Ajustes", &icons::SETTINGS, Page::Settings))
        .child(el().grow(1.0));

    if let Some(update) = &s.updates.app {
        let ready_to_restart = s.updates.app_state == AppUpdate::Ready;
        let label = if ready_to_restart { "Reinicia para estrenarla" } else { "Nueva versión de PokePeer" };
        menu = menu.child(
            row()
                .key("sidebar-update")
                .role("button")
                .label(label)
                .w_full()
                .padding(12.0)
                .mb(8.0)
                .gap(10.0)
                .items_center()
                .radius(12.0)
                .fill(look.accent.alpha(0.14))
                .hover(look.hover)
                .focusable(true)
                .cursor(Cursor::Pointer)
                .child(icon(&icons::DOWNLOAD, 18.0).color(look.accent))
                .child(col().grow(1.0).shrink().child(line(label, type_::LABEL, look.text)).child(line(
                    format!("Versión {}", update.version),
                    type_::SMALL,
                    look.muted,
                )))
                .on_press(|s: &mut State| s.page = Page::Settings),
        );
    }

    bar.child(menu)
}

/// Portada de un juego, en vertical (3:4).
pub fn artwork(s: &State, look: &Look, i: usize, width: f32) -> El {
    let slot = &s.games[i];
    let height = width * 4.0 / 3.0;
    let full = || el().absolute(0.0, 0.0).w_full().h_full();
    let mut stage = el().size(width, height).clip_rounded(12.0).fill(look.raised);
    let art = s.art.game(i);
    let background = art.and_then(|a| ready(a.background.as_ref()));
    let logo = art.and_then(|a| ready(a.logo.as_ref()));
    if let Some(cover) = ready(s.art.cover(i)) {
        stage = stage.child(full().pixels_fit(cover.pixels(), SurfaceFit::Fill));
    } else if let Some(image) = background {
        stage = stage.child(full().pixels_fit(image.pixels(), SurfaceFit::Fill));
        if let Some(logo) = logo {
            stage = stage.child(
                el().absolute(width * 0.04, height * 0.04)
                    .size(width * 0.92, height * 0.5)
                    .pixels_fit(logo.pixels(), SurfaceFit::Fit),
            );
        }
    } else {
        stage = stage.child(full().center().child(text(slot.def.name).font(type_::TITLE).color(look.muted)));
    }
    let (label, tone) = match &slot.task {
        Some(Task::Installing { .. }) => ("Instalando…", Tone::Info),
        Some(Task::Removing) => ("Quitando…", Tone::Info),
        Some(Task::Downloading) => ("Descargando…", Tone::Info),
        Some(Task::Waiting) => ("Esperando", Tone::Warn),
        _ => slot.status().badge(),
    };
    stage.child(
        col()
            .absolute(0.0, 0.0)
            .w_full()
            .h_full()
            .padding(10.0)
            .justify_end()
            .items_start()
            .child(badge(look, label, tone)),
    )
}

fn toast(look: &Look, message: &str, tone: Tone) -> El {
    row().key("toast-layer").absolute(0.0, 0.0).w_full().h_full().padding(20.0).justify_end().items_end().child(
        row()
            .key("toast")
            .role("status")
            .label(message.to_string())
            .max_w(440.0)
            .padding(14.0)
            .gap(12.0)
            .items_center()
            .radius(14.0)
            .fill(look.raised)
            .border(1.0, look.tone(tone).alpha(0.45))
            .shadow(10.0, 30.0, Color::BLACK.alpha(0.35))
            .transition(Transition::offset(0.0, 14.0).combined(Transition::opacity()))
            .child(dot(look.tone(tone)))
            .child(col().shrink().child(para(message, type_::BODY, look.text)))
            .child(button("toast-close", "Cerrar").ghost().on(look, |s, _| s.toast = None)),
    )
}

fn drop_veil(look: &Look) -> El {
    col().key("drop-veil").absolute(0.0, 0.0).w_full().h_full().padding(18.0).child(
        col()
            .w_full()
            .grow(1.0)
            .center()
            .gap(12.0)
            .radius(22.0)
            .fill(look.bg.alpha(0.92))
            .border(2.0, look.accent)
            .child(icon(&icons::FOLDER, 44.0).color(look.accent))
            .child(text("Suelta aquí la carpeta del juego").font(type_::TITLE).color(look.text)),
    )
}
