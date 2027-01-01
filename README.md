<p align="center">
  <img src="docs/assets/logo-256.png" alt="PokePeer: una Poké Ball con un eslabón de cadena" width="160">
</p>

<h1 align="center">PokePeer</h1>

<p align="center">
  <b>Intercambia y combate online en 12 fangames hispanos de Pokémon pasándoos solo dos códigos por chat.</b><br>
  Sin servidores, sin abrir puertos y sin escribir IPs.
</p>

<p align="center">
  <a href="https://github.com/regueiroangel/pokepeer/releases/tag/v0.7.0-beta.1"><img alt="Versión" src="https://img.shields.io/badge/versi%C3%B3n-0.7.0--beta.1-blue"></a>
  <img alt="Estado: beta" src="https://img.shields.io/badge/estado-beta%20experimental-orange">
  <img alt="Plataforma: Windows y Linux" src="https://img.shields.io/badge/plataforma-Windows%20%7C%20Linux-informational">
  <img alt="Ruby 1.8.7" src="https://img.shields.io/badge/Ruby-1.8.7-red">
  <img alt="Sin servidores" src="https://img.shields.io/badge/servidores-ninguno-brightgreen">
</p>

<p align="center">
  <a href="https://github.com/regueiroangel/pokepeer/releases/tag/v0.7.0-beta.1"><b>Instalación</b></a>
</p>

<p align="center">
  <a href="#jugar-con-un-amigo">Jugar</a> ·
  <a href="#cómo-funciona">Cómo funciona</a> ·
  <a href="#estado">Estado</a> ·
  <a href="#para-desarrolladores">Desarrollo</a> ·
  <a href="CHANGELOG.md">Cambios</a>
</p>

> **Proyecto de fans, no oficial.** No incluye los juegos: necesitas tu propia copia
> instalada de cada fangame (la misma versión en los dos PCs). Lee el
> [aviso legal](#aviso-legal).

### Juegos compatibles

| Juego | Versión probada | Motor | Abrir Online |
|---|---|---|---|
| Pokémon Z | 2.19 | Essentials v16 | Recepcionista del Centro Pokémon |
| Pokémon Añil | 4.1.1 | Essentials v21.1 | F7 |
| Pokémon Ópalo | 2.11 | Essentials clásica | F7 |
| Pokémon Unbreakable Ties | 4.9.1 | Essentials v19.1 | F7 |
| Pokémon Awakening HD | 2.0 | Essentials clásica | F7 |
| Pokémon Panteón | 2.5.3 | Essentials v21.1 | F7 |
| Pokémon Reminiscencia | 2.3 | Essentials clásica | F7 |
| Pokémon Ilíada | 1.2 | Essentials v21.1 (Base de Sky) | F7 |
| Pokémon Consonancia | 1.0.0 | Essentials v21.1 | F7 |
| Pokémon Compact | 1.2.2 | Essentials v21.1 | F7 |
| Pokémon Atlas | Demo 2 (2.0) | Essentials clásica | F7 |
| Pokémon Azabache | 2.06 | Essentials clásica | F7 |

En los juegos nuevos, carga tu partida y pulsa **F7** en el mapa para abrir el
menú Online. El combate aleatorio solo está disponible en los juegos que traen
generador de equipos aleatorios (Z y Añil).

## Qué es

PokePeer es una capa online para **12 fangames hispanos de Pokémon**: **Pokémon Z**
(Essentials v16), **Pokémon Añil** (Essentials v21.1) y diez juegos recientes
(Ópalo, Unbreakable Ties, Awakening HD, Panteón, Reminiscencia, Ilíada,
Consonancia, Compact, Atlas y Azabache). Añade una pantalla **Online** dentro del
juego con la que dos jugadores se conectan **directamente entre sus PCs** (peer a
peer), sin depender de ningún servidor de juego. Los dos deben tener el **mismo
juego y la misma versión**; juegos distintos no conectan entre sí.

| | |
|---|---|
| **Intercambiar** | Cada uno elige un Pokémon con la pantalla del equipo del juego, revisa el del otro y aceptáis. Se guarda la partida (con copia previa) y sale la animación de intercambio, con evolución por intercambio incluida. Si la conexión se corta a mitad, el intercambio se completa o se anula solo. |
| **Combatir** | Combate individual con la pantalla de combate del juego y nivel a elegir (como están, 50 o 100) o modo **Aleatorio**: 6 Pokémon al azar para cada uno, a nivel 50, en su última evolución y con movimientos y objetos coherentes; los dos equipos los deciden los dos juegos a la vez y se enseñan antes de empezar. **Tu partida no cambia:** sin EXP, dinero ni objetos gastados. Megaevolución, rendirse con «Huir», pausa si se corta la conexión, temporizador visible en cada elección y las Poké Balls que le quedan al rival. |
| **Conectar** | Por **códigos** de ida y vuelta por WhatsApp/Discord (conexión directa y cifrada), o por **LAN / IP:puerto** y Tailscale. |

La pantalla Online tiene fondo pixel animado, tarjetas de opciones con el estilo
del menú de pausa del juego y una tarjeta con tu entrenador y el de tu amigo.

> **Cómo abrir Online:** en **Z** se entra hablando con la recepcionista del
> Centro Pokémon; en **Añil** y en los **10 juegos nuevos**, pulsa **F7** en el
> mapa. En Añil y los juegos v21/v19 el combate usa `battle_anil.rb` y cada
> jugador ve su Pokémon abajo. El **modo aleatorio** solo está en Z y Añil.
> Intercambio y combate están probados de principio a fin con dos instancias en
> un mismo PC para los 10 juegos nuevos, Añil y Z; falta probarlos entre dos PCs.

PokePeer **no modifica `Scripts.rxdata` ni ningún asset del juego**: solo copia
la carpeta `P2P\` junto a `Game.exe` y añade `P2P/p2p_preload.rb` a
`preloadScript` en `mkxp.json`. No hace falta Ruby y se puede desinstalar.

## Instalación

Necesitas una copia **legal** de los juegos compatibles que ya funcione en tu
PC. Los dos jugadores deben tener el **mismo juego y la misma versión del juego
y de PokePeer** (por ejemplo, los dos Z v2.19 o los dos Ópalo 2.11). Juegos
distintos no conectan entre sí.

Todo está en la [release v0.7.0-beta.1](https://github.com/regueiroangel/pokepeer/releases/tag/v0.7.0-beta.1).

| Sistema | Archivo de la release |
|---|---|
| Windows 10/11 (64 bits) | `pokepeer-v0.7.0-beta.1-windows-x64.zip` |
| Linux (64 bits, glibc 2.35 o posterior) | `pokepeer-v0.7.0-beta.1-linux-x64.zip` |

1. Descarga el ZIP de tu sistema y descomprímelo.
2. Windows: abre `pokepeer.exe`. Linux: `chmod +x ./pokepeer && ./pokepeer`.
3. Pulsa **Instalar PokePeer** sobre los juegos que detecte (o añade la carpeta
   a mano) y después **Jugar**.
4. Abre el juego, carga tu partida y abre el menú Online. En **Z**, entra en un
   **Centro Pokémon** y habla con la **recepcionista** (la del mostrador de la
   izquierda, la que ofrece «Recordar movimiento»); elige **Online**. Si no hay
   nadie, lee el **Tablón de Misiones**. En **Añil** y en los **10 juegos
   nuevos**, pulsa **F7** en el mapa.

En **Linux** el juego es de Windows: PokePeer necesita **Wine** para abrir el
ejecutable (o define `POKEPEER_WINE` con la ruta de tu Wine). La aplicación se
instala y funciona de forma nativa; solo el juego se ejecuta con Wine. Más
detalles: [`desktop/README.md`](desktop/README.md).

### Actualizar

Los dos jugadores tienen que llevar **la misma versión**. Cuando hay una nueva,
PokePeer lo avisa en Inicio: pulsa **Actualizar todo** y se descarga, se reinicia
y actualiza los juegos instalados. Si tienes un juego abierto, espera a que lo
cierres. El botón existe desde la 0.5.0-beta.11; desde una anterior, actualiza
PokePeer desde su aviso y después pulsa **Actualizar** en cada juego.

### Si algo falla

Cada instalación deja `P2P\p2p.log`. Abre un
[issue](https://github.com/regueiroangel/pokepeer/issues) adjuntando el log de
**los dos** jugadores y la línea `NAT: ...` si no conecta.

## Jugar con un amigo

En el menú Online elige **Combatir** o **Intercambiar**. Si aún no hay conexión, el menú pregunta cómo conectar:

1. **Anfitrión:** *Crear sala online*. Tu código se copia solo: pásaselo a tu amigo por chat.
2. **Invitado:** *Unirse online*, pega el código (Ctrl+V) y pulsa Enter. Te sale **tu código de vuelta**: mándaselo al anfitrión.
3. **Anfitrión:** pega el código de vuelta y Enter.

En unos segundos el menú dice `Estado: conectado` con el nombre del otro entrenador, la
latencia y su versión de PokePeer, y sigue solo con el combate o el intercambio. Si el
enlace parpadea y vuelve a oír al otro con la dirección o el puerto cambiados, se
recupera solo (hay 25 s); si el otro jugador desaparece, cambia de red o pasan esos
25 s, hay que hacer **códigos nuevos**.

> **Tu código lleva tu IP pública** y un secreto de un solo uso. Compártelo solo con
> la persona con la que vas a jugar.

¿LAN o Tailscale? Usa **Crear sala LAN / Unirse por IP:puerto** (puerto 45690).
Si algo falla, abre un [issue](https://github.com/regueiroangel/pokepeer/issues) y adjunta el `P2P\p2p.log` de **los dos**.

## Cómo funciona

Casi todos los PCs están detrás de un router (NAT) que bloquea las conexiones de
fuera. PokePeer usa la idea de Tailscale, pero en pequeño y sin servidores propios:

- **Dos códigos, en lugar de un servidor.** Cada código lleva la dirección pública del jugador y un secreto aleatorio; vuestro chat hace de «servidor de coordinación».
- **STUN público** (Google, Cloudflare) solo sirve para que cada juego descubra su IP y puerto públicos. Por ahí no pasa nada de la partida.
- **Hole punching UDP:** los dos juegos se envían paquetes a la vez y cada router abre un «agujero» para el otro.
- **Cifrado:** cada paquete va cifrado y autenticado con **ChaCha20-Poly1305** (en Ruby puro, validado con los vectores del RFC 8439). Las claves salen de **los dos** secretos: con un solo código no se entra.
- **Entrega fiable y reconexión** sobre UDP, con latido cada 2 s.
- **Combate en lockstep:** los dos juegos simulan la misma batalla con un PRNG compartido y solo viajan las elecciones; un hash del estado en cada turno detecta cualquier desincronización.

```mermaid
sequenceDiagram
    participant A as Anfitrión
    participant S as STUN público
    participant B as Invitado
    A->>S: ¿cuál es mi IP:puerto público?
    S-->>A: tu IP:puerto
    A-->>B: código 1 (por chat)
    B->>S: ¿cuál es mi IP:puerto público?
    S-->>B: tu IP:puerto
    B-->>A: código 2 (por chat)
    A-->>B: paquetes cifrados (hole punching)
    B-->>A: paquetes cifrados (hole punching)
    Note over A,B: conexión directa y cifrada
```

Detalle técnico: [`enlace-directo`](docs/enlace-directo.md), [`intercambio`](docs/intercambio.md), [`combate`](docs/combate.md) y [`architecture`](docs/architecture.md). Seguridad y qué no protege: [`SECURITY.md`](SECURITY.md).

## Estado

**Beta experimental.** Última versión: **v0.7.0-beta.1**.

| Función | Estado |
|---|---|
| Sesión (handshake, latido, reconexión) y kit sin Ruby | Hecho; la reconexión tras un corte está probada con NAT real en laboratorio; falta verla en una partida entre dos casas |
| Conexión por códigos (STUN, hole punching, cifrado) | Hecho; probado entre dos redes con NAT real en laboratorio (`tools/nat_lab.rb`); pendiente confirmar entre dos casas |
| Intercambio de Pokémon | Hecho en Z v2.19, Añil v4.14 y los 10 juegos nuevos; probado completo entre dos instancias en un mismo PC (en Z también con un corte a mitad) |
| Combate individual | Hecho en Z, Añil y los 10 juegos nuevos (con espejo de escena para el invitado); probado con dos instancias en un mismo PC |
| 10 juegos nuevos (Ópalo, Unbreakable Ties, Awakening HD, Panteón, Reminiscencia, Ilíada, Consonancia, Compact, Atlas y Azabache) | Detectados, instalados, verificados y probados de extremo a extremo en modo online |
| Pantalla Online con fondo animado | Hecho |
| Combate Aleatorio (6 Pokémon al azar a nivel 50) | Hecho en Z; en Añil cada juego genera el equipo de su jugador con el Modo Random del propio juego y se lo manda al otro |
| Objetos en batalla, combates dobles, anti-trampas | Pendiente |

**Limitaciones**

- **Sin relay:** si los dos jugadores tienen un NAT «difícil» (algunas redes 4G/5G, CG-NAT o ciertos routers), no conecta. El menú avisa a los 30 s; la alternativa es LAN o [Tailscale](https://tailscale.com/download).
- La reconexión automática solo vale para el enlace por código, y solo mientras los dos sigan conectados y cambie la dirección o el puerto: si el otro desaparece, cambia de red o pasan 25 s, hacen falta códigos nuevos (el registro real de un corte termina con «se perdió la conexión y no volvió en 25s… haced códigos nuevos»). Por LAN/IP un corte de más de 4,5 s cierra la sesión, y el modo LAN/IP no va cifrado.
- **Criptografía propia sin auditar** y sin secreto hacia adelante. No protege de un rival con el juego modificado.
- **Windows 10/11** o **Linux** (en Linux los juegos de Windows se abren con Wine). Juegos compatibles: los 12 de la tabla superior, todos en la misma versión en ambos PCs; juegos distintos no conectan entre sí. Android no está soportado.
- En Añil y en los juegos v21/v19 el **combate normal** está adaptado con `battle_anil.rb`, y cada jugador ve lo suyo abajo. El **modo aleatorio** solo está en Z y Añil: en Añil cada juego genera el equipo de su jugador y se lo manda al otro; en Z los dos equipos los deciden los dos juegos a la vez. En los juegos nuevos, el combate aleatorio aparece como no disponible. Intercambio y combate están probados entre dos instancias en un mismo PC; falta una partida entre dos PCs. Un Pokémon por encima del tope de nivel del otro jugador no se puede intercambiar: perdería niveles.

## Para desarrolladores

```
src/              Código del mod (fuente de verdad)
  p2p_preload.rb, p2p_loader.rb   Entrada por preloadScript y loader diferido
  p2p/
    core.rb         Sockets no bloqueantes y framing
    protocol.rb     Mensajes con lista blanca (sin Marshal)
    link.rb         Enlace directo: códigos, STUN, hole punching, entrega fiable
    crypto.rb       ChaCha20-Poly1305 en Ruby puro
    session.rb      Handshake, latido, desconexión, blobs por trozos
    runtime.rb      Crear sala / unirse / bucle / log
    menu.rb, ui.rb  Menú Online y pantalla con fondo animado
    npc.rb          Opción «Online» en la recepcionista de los Centros Pokémon
    pokemon_codec.rb  Pokémon por la red con lista blanca de campos
    trade.rb, trade_ui.rb       Intercambio
    battle.rb, battle_engine.rb Combate link (lockstep)
    battle_hud.rb   Temporizador y Poké Balls del rival en el combate
  gfx/            Arte de la pantalla Online (generado por tools/gen_ui_art.rb)
desktop/          Instalador (Rust); incrusta src/ al compilar
test/             Suite sin gems
tools/            Utilidades y pruebas dentro del juego
docs/             Documentación técnica
```

**Tests** (Ruby 3.x, sin gems y sin el juego):

```
ruby test/run_all.rb
```

Opcionales con los intérpretes reales: `P2P_RUBY18=/ruta/ruby1.8` (lógica con Ruby 1.8.7),
`P2P_UNSIGNED=1` (imita el `Win32API` de mkxp-z), `P2P_PWSH=/ruta/pwsh` (el instalador real)
y `ruby tools/link_real_check.rb` (STUN y UDP reales).

**Restricciones del runtime** (el código corre dentro de `Game.exe`):

- Ruby **1.8.7** de 32 bits: sin `require_relative`, sin argumentos con nombre, sin gems.
- Sin hilos para la lógica del juego: todo se bombea una vez por frame desde un gancho en `Graphics.update`.
- `Win32API` (MiniFFI) devuelve enteros **sin signo**: hay que convertir los resultados de Winsock.

Guía para jugadores: [`docs/jugadores.md`](docs/jugadores.md). Guía de contribución, herramientas y cómo probar dentro del juego: [`CONTRIBUTING.md`](CONTRIBUTING.md).

## Aviso legal

PokePeer es un **proyecto de fans, sin ánimo de lucro y no oficial**. **No está afiliado
ni respaldado por** Nintendo, Game Freak, Creatures Inc., The Pokémon Company ni por
los autores de los juegos compatibles.

- **Pokémon** y sus nombres, personajes y marcas pertenecen a sus propietarios.
- **Pokémon Z** es un fan game de EricLostie y colaboradores; **Pokémon Añil** y los 10 juegos nuevos pertenecen a sus respectivos autores (ver los créditos de cada juego). Su código, assets, mapas, música y datos pertenecen a sus autores.
- Este repositorio **no contiene los juegos, ni assets, ni scripts originales**: solo código propio, su documentación y utilidades. El arte de la pantalla Online es propio.
- **Necesitas tu propia copia legal** de cada juego compatible. El kit solo añade archivos junto al ejecutable del juego y una línea en `mkxp.json`, y se puede desinstalar.
- Las utilidades de `tools/` sirven para trabajar sobre una copia local que ya posees; no las uses para redistribuir material ajeno.
- Software «tal cual», sin garantías: úsalo bajo tu responsabilidad y haz copia de tu partida antes de probarlo.

El **código propio** de PokePeer está bajo licencia **MIT** (ver [`LICENSE`](LICENSE)).
Los juegos, sus assets, `Scripts.rxdata` y el arte de terceros quedan **excluidos**
de esa licencia: siguen perteneciendo a sus autores y no se redistribuyen aquí.
