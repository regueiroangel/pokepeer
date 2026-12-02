//! Identidad visual: colores y tipografia. Inspirada en el logo propio de
//! PokePeer (rojo, blanco y tinta), sin copiar marcas oficiales.

use rune::{Color, TextStyle};
use rune_kit::{Kit, PaletteSeed};

fn rgb(value: u32) -> Color {
    rune::color::hex(&format!("#{value:06x}")).unwrap_or(Color::WHITE)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Tone {
    Good,
    Warn,
    Bad,
    Info,
    Idle,
}

pub struct Look {
    pub kit: Kit,
    pub bg: Color,
    pub side: Color,
    pub card: Color,
    pub raised: Color,
    pub line: Color,
    pub text: Color,
    pub muted: Color,
    pub faint: Color,
    pub accent: Color,
    pub on_accent: Color,
    pub hover: Color,
    good: Color,
    warn: Color,
    bad: Color,
    info: Color,
}

impl Look {
    pub fn new(dark: bool) -> Look {
        let pick = |d: u32, l: u32| rgb(if dark { d } else { l });
        // El negro de OpenCode: un solo fondo, plano.
        let bg = pick(0x121212, 0xffffff);
        let text = pick(0xededed, 0x161616);
        let accent = text;
        let mut kit = Kit::from_palette(PaletteSeed { bg, fg: text, accent: pick(0x6e6e6e, 0x8a8a8a) });
        let card = bg;
        kit.c.layer_01 = card;
        Look {
            kit,
            bg,
            side: bg,
            card,
            raised: pick(0x232323, 0xf0f0f0),
            line: text.alpha(0.12),
            text,
            muted: pick(0xa0a0a0, 0x5c5c5c),
            faint: pick(0x808080, 0x777777),
            accent,
            on_accent: bg,
            hover: text.alpha(0.06),
            good: pick(0x42d195, 0x12804f),
            warn: pick(0xf6bb52, 0x9a6200),
            bad: pick(0xff7b72, 0xc22f2f),
            info: pick(0xa0a0a0, 0x5c5c5c),
        }
    }

    pub fn tone(&self, tone: Tone) -> Color {
        match tone {
            Tone::Good => self.good,
            Tone::Warn => self.warn,
            Tone::Bad => self.bad,
            Tone::Info => self.info,
            Tone::Idle => self.faint,
        }
    }
}

pub mod type_ {
    use super::TextStyle;

    pub const DISPLAY: TextStyle = TextStyle::new(28.0, 600.0).lh(34.0).tracking(-0.5);
    pub const TITLE: TextStyle = TextStyle::new(22.0, 600.0).lh(28.0).tracking(-0.3);
    pub const HEADING: TextStyle = TextStyle::new(15.0, 600.0).lh(20.0);
    pub const BODY: TextStyle = TextStyle::new(13.5, 400.0).lh(20.0);
    pub const STRONG: TextStyle = TextStyle::new(13.5, 600.0).lh(20.0);
    pub const SMALL: TextStyle = TextStyle::new(12.0, 400.0).lh(17.0);
    pub const LABEL: TextStyle = TextStyle::new(12.0, 600.0).lh(16.0);
}
