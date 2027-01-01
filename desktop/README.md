# PokePeer

El **instalador de PokePeer para varios juegos**, con interfaz nativa hecha en
Rust y [Rune](https://github.com/anomalyco/rune). Windows y Linux.

La aplicación solo prepara los juegos: encuentra tu copia, instala o actualiza el
mod, lo repara o lo quita, y abre el juego. **La conexión con tu amigo ocurre por
completo dentro del juego**, en el menú Online del mod. La aplicación no conecta
jugadores, no escribe nada en tus partidas y en la carpeta del juego deja
solo la carpeta `P2P\` y una línea en `mkxp.json`.

| Juego | Kit que instala | Funciones del mod | Versión probada |
|---|---|---|---|
| Pokémon Z | `src/` de este árbol | Intercambios, combates y combate aleatorio | 2.19 |
| Pokémon Añil | `src/` de este árbol | Intercambios, combates y combate aleatorio | 4.1.1 |
| Pokémon Ópalo | `src/` de este árbol | Intercambios y combates (F7) | 2.11 |
| Pokémon Unbreakable Ties | `src/` de este árbol | Intercambios y combates (F7) | 4.9.1 |
| Pokémon Awakening HD | `src/` de este árbol | Intercambios y combates (F7) | 2.0 |
| Pokémon Panteón | `src/` de este árbol | Intercambios y combates (F7) | 2.5.3 |
| Pokémon Reminiscencia | `src/` de este árbol | Intercambios y combates (F7) | 2.3 |
| Pokémon Ilíada | `src/` de este árbol | Intercambios y combates (F7) | 1.2 |
| Pokémon Consonancia | `src/` de este árbol | Intercambios y combates (F7) | 1.0.0 |
| Pokémon Compact | `src/` de este árbol | Intercambios y combates (F7) | 1.2.2 |
| Pokémon Atlas | `src/` de este árbol | Intercambios y combates (F7) | Demo 2 (2.0) |
| Pokémon Azabache | `src/` de este árbol | Intercambios y combates (F7) | 2.06 |

En Linux, Awakening se abre con `Gamemkxp.exe` (el `Game.exe` nuevo falla bajo
Wine) y Reminiscencia con `Reminiscencia.exe`; el instalador elige el ejecutable
correcto. Atlas necesita el script `227_apañoMKhotfix.rb` con un nombre de
archivo válido en UTF-8 (se renombró a `227_apanoMKhotfix.rb`).

Con otra versión del juego la instalación funciona igual, pero la aplicación avisa
de que no está comprobada.

## Usarlo

1. Descarga el paquete de tu sistema desde
   [Releases](https://github.com/regueiroangel/pokepeer/releases) (los `pokepeer-v…`) y descomprímelo.
2. Abre `pokepeer.exe` (Windows) o `./pokepeer` (Linux).
3. El asistente busca tus juegos; marca los que quieras y pulsa **Instalar PokePeer**.
4. Pulsa **Jugar** y abre el menú Online dentro del juego.

No hace falta ser administrador, abrir una terminal ni editar archivos. Si un
juego no aparece, usa **Añadir carpeta** o arrastra su carpeta a la ventana.
Desde el asistente o desde Ajustes se puede **instalar en este equipo** (accesos
en el Escritorio y el menú Inicio en Windows; menú de aplicaciones en Linux).

En Linux los juegos son de Windows: hace falta `wine` para abrirlos (o define
`POKEPEER_WINE` con la ruta de tu Wine).

## Qué hace al instalar un juego

1. Comprueba que la carpeta es del juego, que no está abierto y que se puede escribir.
2. Guarda `mkxp.json.p2p.bak` (si ya existe, se conserva).
3. Copia el mod a `P2P\`.
4. Añade `"P2P/p2p_preload.rb"` a `preloadScript` sin reescribir el resto de `mkxp.json`.
5. Verifica archivo por archivo. Si algo falla, restaura lo que había.

Quitarlo deshace la entrada de `mkxp.json`, borra los archivos del kit y conserva
`p2p.log`, `intercambios\` y `copias\`. Es compatible en los dos sentidos con el
kit histórico.

## Dónde guarda sus datos

`%APPDATA%\PokePeer` en Windows, `~/.config/pokepeer` en Linux (o la carpeta de
`POKEPEER_HOME`): `ajustes.json`, un perfil por juego en `perfiles\` y los kits
descargados en `kits\`. Un archivo dañado se aparta como `.danado` y se usan los
valores por defecto.

## Rendimiento

Dibuja con el renderizador por CPU de Rune (`CpuFirst::Only`). Medido en Windows
con la build publicada: unos 55 MB de memoria (20 MB privados) y 0 ms de CPU en
reposo. `RUNE_CPU_FIRST=auto` vuelve al renderizado por GPU.

## Red

Solo para actualizaciones: consulta las Releases públicas del repositorio en
`api.github.com` (al abrir, si está activado en Ajustes, y nunca antes de
terminar el asistente). GitHub limita esas consultas a 60 por hora y conexión; si
no responde, se mira la página de la última versión y el `.sha256` publicado
junto al paquete. Nada se instala sin que su SHA-256 coincida con el que publica
GitHub.

**Actualizar todo** (Inicio y Ajustes) descarga PokePeer, lo reinicia y pone al
día el mod de los juegos que lo tenían instalado. Nunca corta una instalación a
medias, y si un juego está abierto espera a que se cierre. No se instala nada sin
pulsar el botón.

## Publicar una versión

La aplicación busca sus actualizaciones en releases con etiqueta `vX.Y.Z`
y un archivo `pokepeer-vX.Y.Z-windows-x64.zip` o `…-linux-x64.zip`.
El formato histórico `desktop-vX.Y.Z` + `pokepeer-desktop-…` también se acepta.
Los kits del mod de Pokémon Z se actualizan solos desde los
`pokepeer-kit-vX.Y.Z.zip` ya publicados.

```powershell
pwsh desktop/empaquetar.ps1        # Windows
```

```sh
sh desktop/empaquetar.sh           # Linux, solo para este sistema
desktop/release.sh                 # Linux y Windows a la vez, en un contenedor (podman)
```

`release.sh` es la forma recomendada desde Linux: pasa los tests del instalador,
compila los dos sistemas en paralelo sobre Ubuntu 22.04 (glibc 2.35) y comprueba
que la versión del instalador y la del mod coinciden.

Los paquetes quedan en `desktop/dist/` y se publican en Releases. Las versiones
de prueba llevan sufijo (`vX.Y.Z-beta.N`).

## Desarrollo

```
crates/core   Logica sin interfaz: juegos, instalador, deteccion, ajustes, actualizaciones
crates/app    Interfaz Rune
assets/       Portadas incluidas en la aplicacion
```

```sh
cargo test                 # logica e interfaz (clics sobre el arbol de elementos, sin ventana)
cargo clippy --all-targets
cargo build --release
```

La versión de Rust está fijada en `rust-toolchain.toml`. Rune está fijado a una
revisión de `dev` en `Cargo.toml`; al cambiarla hay que cambiar **a la vez** las
dependencias y todos los `[patch.crates-io]`.

En Linux (Debian/Ubuntu):

```sh
sudo apt-get install build-essential pkg-config libxkbcommon-dev libwayland-dev
```

### Revisar la interfaz sin ventana

Las builds de desarrollo incluyen las herramientas de Rune:

```sh
cargo run -p pokepeer-desktop -- --list-scenes
cargo run -p pokepeer-desktop -- --snap inicio.png --scene home --settle
cargo run -p pokepeer-desktop -- --tree arbol.json --scene game-z --settle
```

Usa `POKEPEER_HOME` para no tocar tus ajustes.

### Probar contra un juego real

Trabaja siempre sobre una **copia** de la carpeta del juego:

```sh
cargo run -p pokepeer-core --example diagnostico -- buscar
cargo run -p pokepeer-core --example diagnostico -- instalar "D:\copia\Pokemon Z"
cargo run -p pokepeer-core --example diagnostico -- quitar "D:\copia\Pokemon Z"
```

### Añadir un juego

1. Crea `crates/core/src/games/<juego>.rs` con un `Game`: cómo reconocerlo, su
   kit, su arte (rutas **dentro de la copia del jugador**: el repositorio no
   admite assets de los juegos, salvo la portada anotada en `assets/ORIGEN.md`),
   cómo abrir el menú y qué funciones tiene.
2. Súmalo a `games::all()`.
3. Todos los juegos comparten el kit de `src/`: lo específico de cada uno se
   decide al arrancar el mod.

## Funciones que no están

La conexión, los amigos y otros añadidos se llegaron a construir y se retiraron a
propósito. Quedan descritos en
[`docs/funciones-retiradas.md`](docs/funciones-retiradas.md).

## Aviso

Proyecto de fans, sin ánimo de lucro y no oficial. Ver el aviso legal del
[README principal](../README.md#aviso-legal).
