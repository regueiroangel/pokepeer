//! Dejar PokePeer instalado para el usuario actual, sin administrador: copia el
//! programa a una carpeta fija y crea los accesos (Escritorio y menu Inicio en
//! Windows; menu de aplicaciones en Linux).

use std::fs;
use std::io;
use std::path::{Path, PathBuf};

use crate::store::home_dir;
use crate::update::EXECUTABLE;

pub const APP_ID: &str = "io.github.regueiroangel.pokepeer";

#[derive(Clone, Debug)]
pub struct Places {
    /// Donde vive el programa instalado.
    pub program_dir: PathBuf,
    /// Raiz de datos XDG (solo Linux).
    pub data_home: PathBuf,
    /// Crear accesos y registrarlo en el sistema. Las pruebas lo desactivan.
    pub integrate: bool,
}

impl Places {
    pub fn for_user() -> Option<Places> {
        let home = home_dir()?;
        let data_home = std::env::var_os("XDG_DATA_HOME")
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
            .unwrap_or_else(|| home.join(".local").join("share"));
        let program_dir = if cfg!(windows) {
            PathBuf::from(std::env::var_os("LOCALAPPDATA")?).join("Programs").join("PokePeer")
        } else {
            data_home.join("pokepeer").join("bin")
        };
        Some(Places { program_dir, data_home, integrate: true })
    }

    pub fn executable(&self) -> PathBuf {
        self.program_dir.join(EXECUTABLE)
    }

    pub fn is_installed_copy(&self, exe: &Path) -> bool {
        crate::detect::same_dir(exe, &self.executable())
    }

    fn desktop_entry(&self) -> PathBuf {
        self.data_home.join("applications").join(format!("{APP_ID}.desktop"))
    }

    fn icon(&self) -> PathBuf {
        self.data_home.join("icons").join("hicolor").join("256x256").join("apps").join(format!("{APP_ID}.png"))
    }
}

/// Copia `exe` a su sitio y crea los accesos. Devuelve el programa instalado.
pub fn install(places: &Places, exe: &Path, icon_png: &[u8]) -> io::Result<PathBuf> {
    let target = places.executable();
    if !places.is_installed_copy(exe) {
        fs::create_dir_all(&places.program_dir)?;
        let bytes = fs::read(exe)?;
        if target.exists() {
            crate::update::replace_executable(&target, &bytes)?;
        } else {
            crate::util::write_atomic(&target, &bytes)?;
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt;
                fs::set_permissions(&target, fs::Permissions::from_mode(0o755))?;
            }
        }
    }
    if cfg!(windows) {
        if places.integrate {
            windows_integration(&target)?;
        }
    } else {
        crate::util::write_atomic(&places.icon(), icon_png)?;
        crate::util::write_atomic(&places.desktop_entry(), desktop_entry(&target).as_bytes())?;
    }
    Ok(target)
}

fn desktop_entry(exe: &Path) -> String {
    // Entrecomillado segun la especificacion de .desktop.
    let quoted: String = exe
        .display()
        .to_string()
        .chars()
        .flat_map(|c| match c {
            '"' | '`' | '$' | '\\' => vec!['\\', c],
            '%' => vec!['%', '%'],
            other => vec![other],
        })
        .collect();
    format!(
        "[Desktop Entry]\nType=Application\nName=PokePeer\nComment=Juega con tus amigos\nExec=\"{quoted}\"\nIcon={APP_ID}\nTerminal=false\nCategories=Game;\nStartupWMClass={APP_ID}\n"
    )
}

/// Quita los accesos y el programa instalado. Los datos del usuario se quedan.
pub fn uninstall(places: &Places) -> io::Result<()> {
    if cfg!(windows) {
        if places.integrate {
            windows_removal(places)?;
        } else {
            remove(&places.executable())?;
        }
    } else {
        remove(&places.desktop_entry())?;
        remove(&places.icon())?;
        remove(&places.executable())?;
    }
    let _ = fs::remove_dir(&places.program_dir);
    Ok(())
}

fn remove(path: &Path) -> io::Result<()> {
    match fs::remove_file(path) {
        Err(error) if error.kind() != io::ErrorKind::NotFound => Err(error),
        _ => Ok(()),
    }
}

/// Ejecuta un guion fijo de PowerShell sin ventana; las rutas viajan por
/// variables de entorno para que nunca se interpreten como codigo.
#[cfg(windows)]
fn powershell(script: &str, vars: &[(&str, &std::ffi::OsStr)]) -> io::Result<()> {
    use std::os::windows::process::CommandExt;
    const NO_WINDOW: u32 = 0x0800_0000;
    let mut command = std::process::Command::new("powershell.exe");
    command.args(["-NoProfile", "-NonInteractive", "-Command", script]).creation_flags(NO_WINDOW);
    command.envs(vars.iter().copied());
    let output = command.output()?;
    if output.status.success() {
        Ok(())
    } else {
        Err(io::Error::other(String::from_utf8_lossy(&output.stderr).trim().to_string()))
    }
}

#[cfg(windows)]
const CREATE: &str = r#"$ErrorActionPreference='Stop'
$shell = New-Object -ComObject WScript.Shell
foreach ($folder in 'Desktop','Programs') {
  $link = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath($folder)) 'PokePeer.lnk'))
  $link.TargetPath = $env:PP_EXE
  $link.WorkingDirectory = Split-Path -LiteralPath $env:PP_EXE
  $link.Description = 'Juega con tus amigos'
  $link.Save()
}
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\PokePeer'
New-Item -Path $key -Force | Out-Null
$values = @{ DisplayName='PokePeer'; Publisher='PokePeer (proyecto de fans)'; DisplayVersion=$env:PP_VERSION
  DisplayIcon=$env:PP_EXE; InstallLocation=(Split-Path -LiteralPath $env:PP_EXE); UninstallString=('"' + $env:PP_EXE + '" --desinstalar') }
foreach ($name in $values.Keys) { New-ItemProperty -Path $key -Name $name -Value $values[$name] -PropertyType String -Force | Out-Null }
foreach ($name in 'NoModify','NoRepair') { New-ItemProperty -Path $key -Name $name -Value 1 -PropertyType DWord -Force | Out-Null }"#;

#[cfg(windows)]
const REMOVE: &str = r#"$ErrorActionPreference='SilentlyContinue'
foreach ($folder in 'Desktop','Programs') { Remove-Item -LiteralPath (Join-Path ([Environment]::GetFolderPath($folder)) 'PokePeer.lnk') }
Remove-Item -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\PokePeer' -Recurse
exit 0"#;

#[cfg(windows)]
fn windows_integration(exe: &Path) -> io::Result<()> {
    powershell(CREATE, &[("PP_EXE", exe.as_os_str()), ("PP_VERSION", env!("CARGO_PKG_VERSION").as_ref())])
}

#[cfg(windows)]
fn windows_removal(places: &Places) -> io::Result<()> {
    use std::os::windows::process::CommandExt;
    const NO_WINDOW: u32 = 0x0800_0000;
    powershell(REMOVE, &[])?;
    // Un programa en marcha no puede borrarse: lo hace `cmd` al cabo de unos
    // segundos, solo con los dos archivos conocidos y la carpeta si queda vacia.
    std::process::Command::new("cmd.exe")
        .raw_arg(
            r#"/d /c ping -n 4 127.0.0.1 >nul & del /q "%PP_EXE%" "%PP_EXE%.anterior" 2>nul & rmdir "%PP_DIR%" 2>nul"#,
        )
        .env("PP_EXE", places.executable())
        .env("PP_DIR", &places.program_dir)
        .creation_flags(NO_WINDOW)
        .current_dir(std::env::temp_dir())
        .spawn()
        .map(drop)
}

#[cfg(not(windows))]
fn windows_integration(_: &Path) -> io::Result<()> {
    Ok(())
}

#[cfg(not(windows))]
fn windows_removal(_: &Places) -> io::Result<()> {
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::TempDir;

    #[test]
    fn installs_into_the_user_folder_and_removes_cleanly() {
        let tmp = TempDir::new("selfinstall");
        let exe = tmp.path().join("descargas").join(EXECUTABLE);
        fs::create_dir_all(exe.parent().unwrap()).unwrap();
        fs::write(&exe, b"programa").unwrap();
        let places =
            Places { program_dir: tmp.path().join("programa"), data_home: tmp.path().join("share"), integrate: false };
        assert!(!places.is_installed_copy(&exe));
        let installed = install(&places, &exe, b"png").unwrap();
        assert_eq!(fs::read(&installed).unwrap(), b"programa");
        assert!(places.is_installed_copy(&installed));
        install(&places, &exe, b"png").unwrap();
        if !cfg!(windows) {
            let entry = fs::read_to_string(places.desktop_entry()).unwrap();
            assert!(entry.contains(&format!("Exec=\"{}\"", installed.display())), "{entry}");
        }
        uninstall(&places).unwrap();
        assert!(!installed.exists() && !places.desktop_entry().exists());
        assert!(exe.exists(), "la descarga original no se toca");
    }

    #[test]
    fn desktop_entry_escapes_awkward_paths() {
        let entry = desktop_entry(Path::new("/home/a b/100%/$x/pokepeer"));
        assert!(entry.contains(r#"Exec="/home/a b/100%%/\$x/pokepeer""#), "{entry}");
    }
}
