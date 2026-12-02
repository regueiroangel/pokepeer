//! Identidad visual: colores y tipografia. Inspirada en el logo propio de
//! PokePeer (rojo, blanco y tinta), sin copiar marcas oficiales.

use rune::{Color, TextStyle};
use rune_kit::{Kit, PaletteSeed};

fn rgb(value: u32) -> Color {
    rune::color::hex(&format!("#{value:06x}")).unwrap_or(Color::WHITE)
}

pub fn from_rgb([r, g, b]: [u8; 3]) -> Color {
    rgb(u32::from(r) << 16 | u32::from(g) << 8 | u32::from(b))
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
    pub shadow: Color,
    pub hover: Color,
    good: Color,
    warn: Color,
    bad: Color,
    info: Color,
}

impl Look {
    pub fn new(dark: bool) -> Look {
        let pick = |d: u32, l: u32| rgb(if dark { d } else { l });
        let bg = pick(0x0f1118, 0xf3f4f8);
        let text = pick(0xf2f3f8, 0x171a26);
        let accent = pick(0xe8414f, 0xd6293a);
        let mut kit = Kit::from_palette(PaletteSeed { bg, fg: text, accent });
        let card = pick(0x191d29, 0xffffff);
        kit.c.layer_01 = card;
        Look {
            kit,
            bg,
            side: pick(0x141722, 0xffffff),
            card,
            raised: pick(0x232838, 0xeceef5),
            line: if dark { Color::WHITE.alpha(0.075) } else { rgb(0x171a26).alpha(0.10) },
            text,
            muted: pick(0xabb1c4, 0x4f566b),
            faint: pick(0x7d849a, 0x767d92),
            accent,
            on_accent: Color::WHITE,
            shadow: Color::BLACK.alpha(if dark { 0.32 } else { 0.08 }),
            hover: if dark { Color::WHITE.alpha(0.06) } else { rgb(0x171a26).alpha(0.05) },
            good: pick(0x42d195, 0x12804f),
            warn: pick(0xf6bb52, 0x9a6200),
            bad: pick(0xff7b72, 0xc22f2f),
            info: pick(0x69adff, 0x1f68c9),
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
