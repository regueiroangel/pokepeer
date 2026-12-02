//! Trabajo en segundo plano. Los hilos mandan mensajes y despiertan la
//! ventana; el estado solo se toca en el hilo de la interfaz.

use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

use pokepeer_core::detect::Found;
use pokepeer_core::install::{InstallError, Progress};
use pokepeer_core::update::{Release, UpdateError};
use rune::Waker;

pub enum Msg {
    ScanProgress { folders: usize, current: String },
    ScanFound(Found),
    ScanDone,
    Progress { game: usize, progress: Progress },
    Installed { game: usize, result: Result<(), InstallError> },
    Removed { game: usize, result: Result<(), InstallError> },
    KitReady { game: usize, result: Result<(), UpdateError> },
    Releases { manual: bool, result: Result<Vec<Release>, UpdateError> },
    AppUpdated(Result<(), UpdateError>),
    SelfInstalled(Result<(), String>),
    ToastExpired(u64),
}

#[derive(Clone)]
pub struct Post {
    tx: Sender<Msg>,
    waker: Arc<Mutex<Option<Waker>>>,
}

impl Post {
    /// Falla en silencio si la aplicacion ya se esta cerrando.
    pub fn send(&self, msg: Msg) {
        if self.tx.send(msg).is_ok()
            && let Ok(waker) = self.waker.lock()
            && let Some(wake) = waker.as_ref()
        {
            wake();
        }
    }
}

pub struct Bus {
    post: Post,
    rx: Receiver<Msg>,
}

impl Bus {
    pub fn new() -> Bus {
        let (tx, rx) = channel();
        Bus { post: Post { tx, waker: Arc::default() }, rx }
    }

    pub fn set_waker(&self, waker: Waker) {
        if let Ok(mut slot) = self.post.waker.lock() {
            *slot = Some(waker);
        }
    }

    /// Un despertador que sirve aunque la ventana aun no exista.
    pub fn waker(&self) -> Waker {
        let slot = self.post.waker.clone();
        Arc::new(move || {
            if let Ok(guard) = slot.lock()
                && let Some(wake) = guard.as_ref()
            {
                wake();
            }
        })
    }

    pub fn next(&self) -> Option<Msg> {
        self.rx.try_recv().ok()
    }

    /// Espera el siguiente mensaje (pruebas sin ventana).
    #[cfg(test)]
    pub fn wait(&self, timeout: Duration) -> Option<Msg> {
        self.rx.recv_timeout(timeout).ok()
    }

    pub fn spawn(&self, name: &str, work: impl FnOnce(Post) + Send + 'static) {
        let post = self.post.clone();
        // Sin hilos disponibles no hay nada util que hacer: se ignora.
        let _ = thread::Builder::new().name(name.to_string()).spawn(move || work(post));
    }

    pub fn after(&self, delay: Duration, msg: Msg) {
        self.spawn("pokepeer-timer", move |post| {
            thread::sleep(delay);
            post.send(msg);
        });
    }
}
