//! Actualizaciones desde las Releases publicas del repositorio.
//!
//! Dos cosas se actualizan por separado: la aplicacion (releases `vX`) y
//! el kit del mod (`pokepeer-kit-vX.zip`). Nada se instala sin que su SHA-256
//! coincida con el que declara GitHub.

use std::borrow::Cow;
use std::fs;
use std::io::{self, Cursor, Read};
use std::path::{Path, PathBuf};
use std::time::Duration;

use serde::Deserialize;

use crate::games::Game;
use crate::install::safe_kit_name;
use crate::payload::{Payload, PayloadFile};
use crate::store::Store;
use crate::util::{sha256_hex, write_atomic};
use crate::version::Version;

pub const REPOSITORY_URL: &str = "https://github.com/regueiroangel/pokepeer";
const RELEASES_API: &str = "https://api.github.com/repos/regueiroangel/pokepeer/releases?per_page=40";
const LATEST_PAGE: &str = "https://github.com/regueiroangel/pokepeer/releases/latest";
const APP_TAG: &str = "desktop-v";
const MAX_KIT: u64 = 16 * 1024 * 1024;
const MAX_APP: u64 = 120 * 1024 * 1024;
const AGENT: &str = "PokePeer-Desktop";

/// Sufijo del paquete de la aplicacion para esta plataforma.
pub const PLATFORM: &str = if cfg!(windows) { "windows-x64" } else { "linux-x64" };
pub const EXECUTABLE: &str = if cfg!(windows) { "pokepeer.exe" } else { "pokepeer" };

#[derive(Clone, Debug, Deserialize)]
pub struct Asset {
    pub name: String,
    #[serde(rename = "browser_download_url")]
    pub url: String,
    /// 0 si no se sabe (ver `latest_from_page`).
    #[serde(default)]
    pub size: u64,
    /// `sha256:...`, calculado por GitHub.
    #[serde(default)]
    pub digest: Option<String>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct Release {
    pub tag_name: String,
    #[serde(default)]
    pub draft: bool,
    #[serde(default)]
    pub prerelease: bool,
    #[serde(default)]
    pub assets: Vec<Asset>,
}

#[derive(Clone, Debug)]
pub struct Available {
    pub version: Version,
    pub asset: Asset,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum UpdateError {
    Offline(String),
    Busy,
    Server(String),
    Untrusted(&'static str),
    BadPackage(String),
    Disk(String),
}

impl UpdateError {
    pub fn title(&self) -> &'static str {
        match self {
            UpdateError::Offline(_) => "No hay conexión con GitHub",
            UpdateError::Busy => "GitHub pide esperar un rato",
            UpdateError::Server(_) => "GitHub no ha respondido bien",
            UpdateError::Untrusted(_) => "La descarga no es de fiar",
            UpdateError::BadPackage(_) => "El paquete descargado no es válido",
            UpdateError::Disk(_) => "No se pudo guardar la actualización",
        }
    }

    pub fn advice(&self) -> &'static str {
        match self {
            UpdateError::Offline(_) => "Revisa tu conexión a Internet y vuelve a intentarlo.",
            UpdateError::Busy => "Vuelve a probar dentro de una hora. Puedes seguir jugando con la versión actual.",
            UpdateError::Server(_) => "Vuelve a probar más tarde. Puedes seguir jugando con la versión actual.",
            UpdateError::Untrusted(_) | UpdateError::BadPackage(_) => {
                "No se ha instalado nada. Vuelve a intentarlo; si se repite, avisa en el repositorio."
            }
            UpdateError::Disk(_) => "Libera espacio o revisa los permisos de la carpeta de PokePeer.",
        }
    }

    pub fn detail(&self) -> &str {
        match self {
            UpdateError::Offline(d) | UpdateError::Server(d) | UpdateError::BadPackage(d) | UpdateError::Disk(d) => d,
            UpdateError::Untrusted(d) => d,
            UpdateError::Busy => "",
        }
    }
}

fn call(url: &str, timeout: Duration, redirects: u32) -> Result<ureq::http::Response<ureq::Body>, UpdateError> {
    let agent: ureq::Agent = ureq::Agent::config_builder()
        .timeout_global(Some(timeout))
        .timeout_connect(Some(Duration::from_secs(8)))
        .https_only(true)
        .max_redirects(redirects)
        .build()
        .into();
    agent
        .get(url)
        .header("User-Agent", AGENT)
        .header("Accept", "application/vnd.github+json, application/octet-stream")
        .call()
        .map_err(|error| match error {
            ureq::Error::StatusCode(403 | 429) => UpdateError::Busy,
            ureq::Error::StatusCode(code) => UpdateError::Server(format!("HTTP {code}")),
            other => UpdateError::Offline(other.to_string()),
        })
}

fn request(url: &str, limit: u64, timeout: Duration) -> Result<Vec<u8>, UpdateError> {
    let mut response = call(url, timeout, 10)?;
    response.body_mut().with_config().limit(limit).read_to_vec().map_err(|e| UpdateError::Offline(e.to_string()))
}

/// Las versiones publicadas. La API de GitHub admite 60 consultas por hora e IP
/// (y una IP puede ser de mucha gente): si no contesta, se mira la pagina publica.
pub fn fetch_releases() -> Result<Vec<Release>, UpdateError> {
    request(RELEASES_API, 4 * 1024 * 1024, Duration::from_secs(20))
        .and_then(|json| parse_releases(&json))
        .or_else(|error| latest_from_page().map(|release| vec![release]).map_err(|_| error))
}

/// La ultima version sin usar la API: la pagina `releases/latest` redirige a su
/// etiqueta y la huella sale del `.sha256` publicado junto al paquete.
pub fn latest_from_page() -> Result<Release, UpdateError> {
    let response = call(LATEST_PAGE, Duration::from_secs(15), 0)?;
    let location = response.headers().get("location").and_then(|v| v.to_str().ok()).unwrap_or_default();
    let tag = tag_of(location).ok_or_else(|| UpdateError::Server("sin la etiqueta de la última versión".into()))?;
    let base = format!("{REPOSITORY_URL}/releases/download/{tag}/pokepeer-{tag}-{PLATFORM}");
    let sums = request(&format!("{base}.sha256"), 4096, Duration::from_secs(15))?;
    release_of(tag, &format!("{base}.zip"), &String::from_utf8_lossy(&sums))
        .ok_or_else(|| UpdateError::Server("la huella publicada no se entiende".into()))
}

/// `v1.2.3` de `https://github.com/.../releases/tag/v1.2.3`.
fn tag_of(location: &str) -> Option<&str> {
    let tag = location.strip_prefix(REPOSITORY_URL)?.strip_prefix("/releases/tag/")?;
    let plain = tag.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-'));
    (plain && tag.starts_with('v') && Version::parse(tag).is_some()).then_some(tag)
}

/// `sums` es la salida de `sha256sum`: la huella y el nombre del paquete.
fn release_of(tag: &str, url: &str, sums: &str) -> Option<Release> {
    let name = url.rsplit('/').next()?;
    let hash = sums.lines().find_map(|line| {
        let (hash, file) = line.split_once(char::is_whitespace)?;
        (file.trim_start().trim_start_matches('*').trim_end() == name).then_some(hash)
    })?;
    if hash.len() != 64 || !hash.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let asset = Asset { name: name.into(), url: url.into(), size: 0, digest: Some(format!("sha256:{hash}")) };
    Some(Release { tag_name: tag.into(), draft: false, prerelease: false, assets: vec![asset] })
}

pub fn parse_releases(json: &[u8]) -> Result<Vec<Release>, UpdateError> {
    serde_json::from_slice(json).map_err(|e| UpdateError::Server(e.to_string()))
}

fn newest(
    releases: &[Release],
    include_betas: bool,
    current: &Version,
    version_of: impl Fn(&Release, &Asset) -> Option<Version>,
) -> Option<Available> {
    let version_of = &version_of;
    releases
        .iter()
        .filter(|r| !r.draft)
        .flat_map(|r| r.assets.iter().filter_map(move |a| Some((r, a, version_of(r, a)?))))
        .filter(|(r, _, v)| include_betas || !(r.prerelease || v.is_prerelease()))
        .filter(|(_, _, v)| v > current)
        .max_by(|a, b| a.2.cmp(&b.2))
        .map(|(_, asset, version)| Available { version, asset: asset.clone() })
}

/// Version nueva de la aplicacion para esta plataforma.
///
/// Acepta el nombre nuevo (`pokepeer-vX-plataforma.zip`, tag `vX`) y el
/// historico (`pokepeer-desktop-vX-plataforma.zip`, tag `desktop-vX`) para que
/// las builds antiguas sigan pudiendo actualizarse.
pub fn app_update(releases: &[Release], current: &Version, include_betas: bool) -> Option<Available> {
    newest(releases, include_betas, current, |release, asset| {
        let etiqueta = release.tag_name.strip_prefix(APP_TAG).or_else(|| release.tag_name.strip_prefix('v'))?;
        let version = Version::parse(etiqueta)?;
        let nuevo = format!("pokepeer-v{version}-{PLATFORM}.zip");
        let viejo = format!("pokepeer-desktop-v{version}-{PLATFORM}.zip");
        (asset.name == nuevo || asset.name == viejo).then_some(version)
    })
}

/// Kit del mod mas nuevo que `current`.
pub fn kit_update(releases: &[Release], prefix: &str, current: &Version, include_betas: bool) -> Option<Available> {
    newest(releases, include_betas, current, |_, asset| {
        Version::parse(asset.name.strip_prefix(prefix)?.strip_suffix(".zip")?.strip_prefix('v')?)
    })
}

pub fn download(asset: &Asset, limit: u64) -> Result<Vec<u8>, UpdateError> {
    if asset.size > limit {
        return Err(UpdateError::Untrusted("el archivo es demasiado grande"));
    }
    if !asset.url.starts_with("https://github.com/") {
        return Err(UpdateError::Untrusted("la dirección no es de GitHub"));
    }
    let bytes = request(&asset.url, limit, Duration::from_secs(180))?;
    verify(asset, &bytes)?;
    Ok(bytes)
}

pub fn verify(asset: &Asset, bytes: &[u8]) -> Result<(), UpdateError> {
    let expected = asset
        .digest
        .as_deref()
        .and_then(|d| d.strip_prefix("sha256:"))
        .ok_or(UpdateError::Untrusted("GitHub no publica su huella"))?;
    // El tamano ya lo cubre la huella.
    if !sha256_hex(bytes).eq_ignore_ascii_case(expected) {
        return Err(UpdateError::Untrusted("la huella no coincide"));
    }
    Ok(())
}

fn bad(error: impl std::fmt::Display) -> UpdateError {
    UpdateError::BadPackage(error.to_string())
}

/// Lee un `pokepeer-kit-vX.zip`: solo los archivos del mod bajo `P2P/`.
pub fn unpack_kit(zip: &[u8]) -> Result<Payload, UpdateError> {
    let mut archive = zip::ZipArchive::new(Cursor::new(zip)).map_err(bad)?;
    let mut files = Vec::new();
    let mut total = 0;
    for i in 0..archive.len() {
        let mut entry = archive.by_index(i).map_err(bad)?;
        let path = entry.name().replace('\\', "/");
        let Some(at) = path.find("P2P/").filter(|&at| at == 0 || path[..at].ends_with('/')) else { continue };
        let name = path[at + 4..].to_string();
        if name.is_empty() || name.ends_with('/') {
            continue;
        }
        if !safe_kit_name(&name) {
            return Err(UpdateError::BadPackage(format!("archivo inesperado: {path}")));
        }
        let mut bytes = Vec::new();
        (&mut entry).take(MAX_KIT).read_to_end(&mut bytes).map_err(bad)?;
        total += bytes.len() as u64;
        if total > MAX_KIT {
            return Err(UpdateError::BadPackage("el kit es demasiado grande".into()));
        }
        files.push(PayloadFile { name: Cow::Owned(name), bytes: Cow::Owned(bytes) });
    }
    Payload::from_files(files).map_err(UpdateError::BadPackage)
}

/// Descarga un kit, lo comprueba y lo guarda para instalarlo.
pub fn fetch_kit(store: &Store, game: &Game, update: &Available) -> Result<Payload, UpdateError> {
    let bytes = download(&update.asset, MAX_KIT)?;
    save_kit(store, game, &bytes)
}

pub fn save_kit(store: &Store, game: &Game, zip: &[u8]) -> Result<Payload, UpdateError> {
    let payload = unpack_kit(zip)?;
    let path = store.kits_dir(game.id).join(format!("{}.zip", payload.version));
    write_atomic(&path, zip).map_err(|e| UpdateError::Disk(e.to_string()))?;
    Ok(payload)
}

/// El kit mas nuevo disponible: el que trae la app o uno descargado.
pub fn best_payload(store: &Store, game: &Game) -> Payload {
    let embedded = (game.payload)();
    let cached = fs::read_dir(store.kits_dir(game.id))
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| {
            let path = e.path();
            let version = Version::parse(path.file_name()?.to_str()?.strip_suffix(".zip")?)?;
            Some((version, path))
        })
        .filter(|(v, _)| *v > embedded.version)
        .max_by(|a, b| a.0.cmp(&b.0));
    cached
        .and_then(|(_, path)| unpack_kit(&fs::read(path).ok()?).ok())
        .filter(|p| p.version > embedded.version)
        .unwrap_or(embedded)
}

/// Saca el ejecutable de un paquete de la aplicacion.
pub fn unpack_app(zip: &[u8]) -> Result<Vec<u8>, UpdateError> {
    let mut archive = zip::ZipArchive::new(Cursor::new(zip)).map_err(bad)?;
    for i in 0..archive.len() {
        let mut entry = archive.by_index(i).map_err(bad)?;
        if entry.name().rsplit('/').next() != Some(EXECUTABLE) || entry.is_dir() {
            continue;
        }
        let mut bytes = Vec::new();
        (&mut entry).take(MAX_APP).read_to_end(&mut bytes).map_err(bad)?;
        let magic: &[u8] = if cfg!(windows) { b"MZ" } else { b"\x7fELF" };
        if !bytes.starts_with(magic) {
            return Err(UpdateError::BadPackage("no es un programa para este sistema".into()));
        }
        return Ok(bytes);
    }
    Err(UpdateError::BadPackage(format!("no contiene {EXECUTABLE}")))
}

fn old_name(exe: &Path) -> PathBuf {
    let mut name = exe.as_os_str().to_os_string();
    name.push(".anterior");
    PathBuf::from(name)
}

/// Sustituye el ejecutable en marcha. La version nueva arranca la proxima vez.
pub fn replace_executable(exe: &Path, bytes: &[u8]) -> io::Result<()> {
    let mut staged = exe.as_os_str().to_os_string();
    staged.push(".nuevo");
    let staged = PathBuf::from(staged);
    fs::write(&staged, bytes)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&staged, fs::Permissions::from_mode(0o755))?;
    }
    let old = old_name(exe);
    let _ = fs::remove_file(&old);
    // Windows permite renombrar un programa en marcha, pero no sobrescribirlo.
    fs::rename(exe, &old)?;
    if let Err(error) = fs::rename(&staged, exe) {
        fs::rename(&old, exe)?;
        return Err(error);
    }
    Ok(())
}

/// Borra la version anterior que quedo tras actualizar.
pub fn clean_previous(exe: &Path) {
    // Si sigue en uso se borrara en el siguiente arranque.
    let _ = fs::remove_file(old_name(exe));
}

pub fn fetch_app(exe: &Path, update: &Available) -> Result<(), UpdateError> {
    let bytes = unpack_app(&download(&update.asset, MAX_APP)?)?;
    replace_executable(exe, &bytes).map_err(|e| UpdateError::Disk(format!("{}: {e}", exe.display())))
}

#[cfg(test)]
mod tests {
    use std::io::Write;

    use zip::write::SimpleFileOptions;

    use super::*;
    use crate::games::z;
    use crate::testutil::TempDir;

    fn zip_of(files: &[(&str, &[u8])]) -> Vec<u8> {
        let mut writer = zip::ZipWriter::new(Cursor::new(Vec::new()));
        for (name, bytes) in files {
            writer.start_file(*name, SimpleFileOptions::default()).unwrap();
            writer.write_all(bytes).unwrap();
        }
        writer.finish().unwrap().into_inner()
    }

    fn kit(version: &str) -> Vec<u8> {
        let protocol = format!("  MOD_VERSION = \"{version}\"\n");
        zip_of(&[
            ("P2P/p2p_preload.rb", b"a"),
            ("P2P/p2p_loader.rb", b"b"),
            ("P2P/runtime.rb", b"c"),
            ("P2P/protocol.rb", protocol.as_bytes()),
            ("P2P/gfx/sky.png", b"png"),
            ("instalar.bat", b"bat"),
        ])
    }

    fn releases() -> Vec<Release> {
        // La forma real de la API de GitHub, recortada.
        let json = r#"[
          {"tag_name":"v0.9.0","draft":true,"prerelease":false,"assets":[{"name":"pokepeer-kit-v0.9.0.zip","browser_download_url":"https://github.com/x","size":1}]},
          {"tag_name":"v0.5.0-beta.1","draft":false,"prerelease":true,"assets":[{"name":"pokepeer-kit-v0.5.0-beta.1.zip","browser_download_url":"https://github.com/y","size":1,"digest":"sha256:00"}]},
          {"tag_name":"v0.4.0","draft":false,"prerelease":false,"assets":[{"name":"pokepeer-kit-v0.4.0.zip","browser_download_url":"https://github.com/z","size":1}]},
          {"tag_name":"v0.3.0","assets":[{"name":"pokepeer-v0.3.0-windows-x64.zip","browser_download_url":"https://github.com/n","size":1},{"name":"pokepeer-v0.3.0-linux-x64.zip","browser_download_url":"https://github.com/m","size":1}]},
          {"tag_name":"desktop-v0.2.0","assets":[{"name":"pokepeer-desktop-v0.2.0-windows-x64.zip","browser_download_url":"https://github.com/w","size":1},{"name":"pokepeer-desktop-v0.2.0-linux-x64.zip","browser_download_url":"https://github.com/l","size":1}]}
        ]"#;
        parse_releases(json.as_bytes()).unwrap()
    }

    #[test]
    fn picks_the_newest_kit_respecting_drafts_and_betas() {
        let current = Version::parse("0.3.0").unwrap();
        let pick = |betas| kit_update(&releases(), "pokepeer-kit-", &current, betas).map(|a| a.version.to_string());
        assert_eq!(pick(true).as_deref(), Some("0.5.0-beta.1"));
        assert_eq!(pick(false).as_deref(), Some("0.4.0"));
        assert!(kit_update(&releases(), "pokepeer-kit-", &Version::parse("0.5.0").unwrap(), true).is_none());
    }

    #[test]
    fn app_updates_accept_the_old_and_new_asset_names() {
        let found = app_update(&releases(), &Version::parse("0.1.0").unwrap(), false).unwrap();
        assert_eq!(found.asset.name, format!("pokepeer-v0.3.0-{PLATFORM}.zip"));
        let viejo = app_update(&releases(), &Version::parse("0.2.0").unwrap(), true).unwrap();
        assert_eq!(viejo.asset.name, format!("pokepeer-v0.3.0-{PLATFORM}.zip"));
        assert!(app_update(&releases(), &Version::parse("0.3.0").unwrap(), true).is_none());
        // El formato historico sigue aceptandose.
        let solo_viejo = releases().into_iter().filter(|r| r.tag_name.starts_with("desktop-")).collect::<Vec<_>>();
        let antiguo = app_update(&solo_viejo, &Version::parse("0.1.0").unwrap(), false).unwrap();
        assert_eq!(antiguo.asset.name, format!("pokepeer-desktop-v0.2.0-{PLATFORM}.zip"));
    }

    #[test]
    fn a_download_must_match_its_published_digest() {
        let bytes = b"contenido";
        let mut asset =
            Asset { name: "a".into(), url: "https://github.com/a".into(), size: bytes.len() as u64, digest: None };
        assert!(matches!(verify(&asset, bytes), Err(UpdateError::Untrusted(_))));
        asset.digest = Some(format!("sha256:{}", sha256_hex(bytes)));
        assert_eq!(verify(&asset, bytes), Ok(()));
        assert!(verify(&asset, b"contenidO").is_err());
        asset.url = "https://example.com/a".into();
        assert!(matches!(download(&asset, 100), Err(UpdateError::Untrusted(_))));
    }

    #[test]
    fn the_latest_page_replaces_the_api_when_it_is_busy() {
        let page = |tag: &str| format!("{REPOSITORY_URL}/releases/tag/{tag}");
        assert_eq!(tag_of(&page("v0.5.0-beta.11")), Some("v0.5.0-beta.11"));
        for bad in [
            page("v1/../../otro"),
            page("otra"),
            page(""),
            "https://example.com/releases/tag/v1.0.0".into(),
            String::new(),
        ] {
            assert_eq!(tag_of(&bad), None, "{bad}");
        }
        let name = format!("pokepeer-v9.0.0-{PLATFORM}.zip");
        let url = format!("{REPOSITORY_URL}/releases/download/v9.0.0/{name}");
        let hash = sha256_hex(b"paquete");
        let release = release_of("v9.0.0", &url, &format!("{hash}  {name}\n")).unwrap();
        let found = app_update(&[release], &Version::parse("0.5.0-beta.10").unwrap(), true).unwrap();
        assert_eq!(found.version.to_string(), "9.0.0");
        assert_eq!(verify(&found.asset, b"paquete"), Ok(()));
        assert!(verify(&found.asset, b"otra cosa").is_err());
        assert!(release_of("v9.0.0", &url, &format!("{hash}  otro.zip")).is_none());
        assert!(release_of("v9.0.0", &url, &format!("abc  {name}")).is_none());
    }

    #[test]
    fn a_downloaded_kit_replaces_the_embedded_one_only_if_newer() {
        let tmp = TempDir::new("kits");
        let store = Store::new(tmp.path());
        let embedded = (z::GAME.payload)().version;
        save_kit(&store, &z::GAME, &kit("0.0.1")).unwrap();
        assert_eq!(best_payload(&store, &z::GAME).version, embedded);
        let payload = save_kit(&store, &z::GAME, &kit("99.0.0")).unwrap();
        assert_eq!(payload.files.len(), 5, "los .bat no se instalan");
        assert_eq!(best_payload(&store, &z::GAME).version.to_string(), "99.0.0");
    }

    #[test]
    fn hostile_archives_are_rejected() {
        for name in ["P2P/../fuera.rb", "P2P/x.exe", "P2P/a/b.rb"] {
            let zip = zip_of(&[(name, b"x")]);
            assert!(matches!(unpack_kit(&zip), Err(UpdateError::BadPackage(_))), "{name}");
        }
        assert!(unpack_kit(b"no es un zip").is_err());
        assert!(unpack_app(&zip_of(&[(EXECUTABLE, b"#!/bin/sh")])).is_err());
    }

    #[test]
    fn replacing_the_executable_keeps_the_old_one_until_cleanup() {
        let tmp = TempDir::new("selfupdate");
        let exe = tmp.path().join("pokepeer");
        fs::write(&exe, "vieja").unwrap();
        replace_executable(&exe, b"nueva").unwrap();
        assert_eq!(fs::read(&exe).unwrap(), b"nueva");
        assert_eq!(fs::read(old_name(&exe)).unwrap(), b"vieja");
        clean_previous(&exe);
        assert!(!old_name(&exe).exists());
    }
}
