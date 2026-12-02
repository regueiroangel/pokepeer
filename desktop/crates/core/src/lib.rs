//! Logica de PokePeer Desktop, sin interfaz: juegos compatibles, instalacion
//! del mod, deteccion, ajustes y actualizaciones.

#![forbid(unsafe_code)]

pub mod detect;
pub mod games;
pub mod install;
pub mod launch;
pub mod mkxp;
pub mod payload;
pub mod process;
pub mod selfinstall;
pub mod store;
pub mod update;
pub mod util;
pub mod version;

#[cfg(test)]
mod testutil;
