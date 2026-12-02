//! Piezas comunes de la interfaz.

use rune::tok::motion;
use rune::{Color, Cursor, El, Icon, TextStyle, Tx, col, el, icon, row, text};

use crate::state::State;
use crate::theme::{Look, Tone, type_};

/// Texto que se ajusta al ancho disponible.
pub fn para(content: impl Into<String>, style: TextStyle, color: Color) -> El {
    text(content).font(style).color(color).wrap().w_full()
}

/// Texto de una linea que se recorta si no cabe.
pub fn line(content: impl Into<String>, style: TextStyle, color: Color) -> El {
    text(content).font(style).color(color).truncate()
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    Primary,
    Secondary,
    Ghost,
    Danger,
}

pub struct Button {
    key: String,
    label: String,
    kind: Kind,
    icon: Option<&'static Icon>,
    enabled: bool,
    large: bool,
}

pub fn button(key: impl Into<String>, label: impl Into<String>) -> Button {
    Button { key: key.into(), label: label.into(), kind: Kind::Secondary, icon: None, enabled: true, large: false }
}

impl Button {
    pub fn kind(mut self, kind: Kind) -> Self {
        self.kind = kind;
        self
    }

    pub fn primary(self) -> Self {
        self.kind(Kind::Primary)
    }

    pub fn ghost(self) -> Self {
        self.kind(Kind::Ghost)
    }

    pub fn icon(mut self, icon: &'static Icon) -> Self {
        self.icon = Some(icon);
        self
    }

    pub fn enabled(mut self, enabled: bool) -> Self {
        self.enabled = enabled;
        self
    }

    pub fn large(mut self) -> Self {
        self.large = true;
        self
    }

    pub fn on(self, look: &Look, action: impl Fn(&mut State, &mut Tx) + 'static) -> El {
        let (fill, ink, border) = match self.kind {
            Kind::Primary => (look.accent, look.on_accent, Color::TRANSPARENT),
            Kind::Secondary => (look.raised, look.text, look.line),
            Kind::Ghost => (Color::TRANSPARENT, look.muted, Color::TRANSPARENT),
            Kind::Danger => (look.tone(Tone::Bad).alpha(0.14), look.tone(Tone::Bad), look.tone(Tone::Bad).alpha(0.35)),
        };
        let height = if self.large { 44.0 } else { 34.0 };
        let mut button = row()
            .key(self.key)
            .role("button")
            .label(self.label.clone())
            .h(height)
            .px(if self.large { 22.0 } else { 14.0 })
            .gap(8.0)
            .center()
            .radius(if self.large { 12.0 } else { 10.0 })
            .fill(fill)
            .border(1.0, border);
        if let Some(i) = self.icon {
            button = button.child(icon(i, if self.large { 18.0 } else { 16.0 }).color(ink));
        }
        button =
            button.child(text(self.label).font(if self.large { type_::HEADING } else { type_::STRONG }).color(ink));
        if !self.enabled {
            return button.disabled(true).opacity(0.45);
        }
        let hover = match self.kind {
            Kind::Primary => Color::WHITE.alpha(0.12),
            _ => look.hover,
        };
        button
            .focusable(true)
            .cursor(Cursor::Pointer)
            .hover(hover)
            .press(Color::BLACK.alpha(0.14))
            .press_scale(0.97)
            .motion(motion::SNAPPY)
            .on_press_tx(action)
    }
}

pub fn card(look: &Look) -> El {
    col().radius(18.0).fill(look.card).border(1.0, look.line).shadow(8.0, 24.0, look.shadow)
}

pub fn panel(look: &Look, title: &str) -> El {
    card(look).padding(20.0).gap(12.0).child(text(title).font(type_::HEADING).color(look.text))
}

pub fn dot(color: Color) -> El {
    el().size(8.0, 8.0).radius(4.0).fill(color)
}

pub fn badge(look: &Look, label: impl Into<String>, tone: Tone) -> El {
    let color = look.tone(tone);
    let label = label.into();
    row()
        .h(24.0)
        .px(10.0)
        .gap(7.0)
        .items_center()
        .radius(12.0)
        // Fondo solido para leerse sobre cualquier ilustracion.
        .fill(look.card.mix(color, 0.16))
        .border(1.0, color.alpha(0.4))
        .child(dot(color))
        .child(text(label).font(type_::LABEL).color(look.text))
}

/// Cuadro de aviso con icono, titulo, explicacion y acciones.
pub fn notice(look: &Look, tone: Tone, title: &str, body: &str, actions: Vec<El>) -> El {
    let color = look.tone(tone);
    let glyph = match tone {
        Tone::Good => &crate::icons::CHECK,
        Tone::Info | Tone::Idle => &crate::icons::LINK,
        Tone::Warn | Tone::Bad => &crate::icons::ALERT,
    };
    let mut words = col().grow(1.0).shrink().gap(3.0).child(para(title, type_::STRONG, look.text)).child(para(
        body,
        type_::SMALL,
        look.muted,
    ));
    if !actions.is_empty() {
        words = words.child(row().mt(9.0).gap(8.0).flex_wrap().children(actions));
    }
    row()
        .w_full()
        .padding(14.0)
        .gap(12.0)
        .items_start()
        .radius(14.0)
        .fill(color.alpha(0.10))
        .border(1.0, color.alpha(0.32))
        .child(el().size(30.0, 30.0).radius(9.0).center().fill(color.alpha(0.18)).child(icon(glyph, 17.0).color(color)))
        .child(words)
}

pub fn progress(look: &Look, key: &str, fraction: f32, label: &str) -> El {
    let fraction = fraction.clamp(0.0, 1.0);
    el().key(key.to_string())
        .role("progressbar")
        .label(format!("{label}: {:.0} %", fraction * 100.0))
        .w_full()
        .h(8.0)
        .radius(4.0)
        .fill(look.raised)
        .child(
            el().key(format!("{key}-fill"))
                .w_frac(fraction.max(0.02))
                .h(8.0)
                .radius(4.0)
                .fill(look.accent)
                .motion(motion::SMOOTH),
        )
}

/// Cabecera de pagina: titulo, subtitulo y acciones a la derecha.
pub fn page_header(look: &Look, title: &str, subtitle: &str, actions: Vec<El>) -> El {
    row()
        .w_full()
        .gap(16.0)
        .items_center()
        .child(col().grow(1.0).shrink().gap(4.0).child(para(title, type_::DISPLAY, look.text)).child(para(
            subtitle,
            type_::BODY,
            look.muted,
        )))
        .children(actions)
}

/// Numero en circulo seguido de un paso.
pub fn step(look: &Look, number: usize, body: &str) -> El {
    row()
        .w_full()
        .gap(12.0)
        .items_start()
        .child(
            el().size(22.0, 22.0)
                .radius(11.0)
                .center()
                .fill(look.accent.alpha(0.16))
                .child(text(number.to_string()).font(type_::LABEL).color(look.text)),
        )
        .child(col().grow(1.0).shrink().child(para(body, type_::BODY, look.muted)))
}
