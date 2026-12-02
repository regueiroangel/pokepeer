//! Ilustraciones: la portada incluida de un juego (`assets/`, arte de terceros) o,
//! si no la hay, el arte leido de la copia del jugador.

use std::path::{Path, PathBuf};

use pokepeer_core::games::{self, Game};
use rune::{Image, ImageCache, Waker};

pub const BRAND: &[u8] = include_bytes!("../../../../docs/assets/logo-256.png");

#[derive(Default)]
pub struct GameArt {
    from: Option<PathBuf>,
    pub background: Option<Image>,
    pub logo: Option<Image>,
}

pub struct Art {
    cache: ImageCache,
    pub brand: Image,
    covers: Vec<Option<Image>>,
    games: Vec<GameArt>,
}

impl Art {
    pub fn new(waker: Waker, count: usize, wait: bool) -> Art {
        let cache = ImageCache::new(waker);
        let brand = cache.load(BRAND);
        if wait {
            // Las capturas sin ventana necesitan la imagen ya decodificada.
            let _ = brand.wait();
        }
        let covers: Vec<Option<Image>> = games::all().iter().map(|g| g.cover.map(|bytes| cache.load(bytes))).collect();
        if wait {
            for image in covers.iter().flatten() {
                let _ = image.wait();
            }
        }
        Art { cache, brand, covers, games: (0..count).map(|_| GameArt::default()).collect() }
    }

    pub fn cover(&self, i: usize) -> Option<&Image> {
        self.covers.get(i)?.as_ref()
    }

    pub fn game(&self, i: usize) -> Option<&GameArt> {
        self.games.get(i)
    }

    pub fn load_game(&mut self, i: usize, def: &Game, path: Option<&Path>, wait: bool) {
        let Some(slot) = self.games.get_mut(i) else { return };
        if slot.from.as_deref() == path {
            return;
        }
        slot.from = path.map(Path::to_path_buf);
        let load = |list: &[&str]| -> Option<Image> {
            let file = games::first_existing(path?, list)?;
            let image = self.cache.file(file, 640.0, 2.0);
            if wait {
                // Un fallo deja la ilustracion de reserva.
                let _ = image.wait();
            }
            Some(image)
        };
        slot.background = load(def.backgrounds);
        slot.logo = load(def.logos);
    }
}

/// Una imagen ya decodificada.
pub fn ready(image: Option<&Image>) -> Option<&Image> {
    image.filter(|i| i.size().is_some())
}
