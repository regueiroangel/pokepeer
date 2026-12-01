<p align="center">
  <img src="docs/assets/logo-256.png" alt="PokePeer: una Poké Ball con un eslabón de cadena" width="200">
</p>

<h1 align="center">PokePeer</h1>

<p align="center">
  <b>Juega online con un amigo en <i>Pokémon Z</i> o <i>Pokémon Añil</i> pasándoos solo dos códigos por chat.<br>Sin servidores, sin abrir puertos y sin escribir IPs.</b>
</p>

<p align="center">
  <img alt="Estado: beta" src="https://img.shields.io/badge/estado-beta%20experimental-orange">
  <img alt="Plataforma: Windows" src="https://img.shields.io/badge/plataforma-Windows%2010%2F11-blue">
  <img alt="Ruby 1.8.7 / 3.x" src="https://img.shields.io/badge/Ruby-1.8.7%20%2F%203.x-red">
  <img alt="Tests: 177" src="https://img.shields.io/badge/tests-177%20en%20verde-brightgreen">
</p>

> **Proyecto de fans, no oficial.** No incluye el juego: necesitas tu propia copia
> de *Pokémon Z v2.18* o *Pokémon Añil v4.1.1*. Lee el [aviso legal](#aviso-legal).
>
> **Beta:** el menú ya funciona en Windows y la conexión está probada en
> simulación y con red real, pero **falta confirmarla entre dos PCs con Windows**,
> y **el intercambio y el combate todavía no están hechos**. Ver
> [Estado y hoja de ruta](#estado-y-hoja-de-ruta).

## Qué es

PokePeer es una capa online para los fan games **Pokémon Z v2.18** (Essentials v16,
mkxp-z 1.3.0) y **Pokémon Añil v4.1.1** (Essentials v21.1, mkxp-z 2.4.2). Añade un
menú dentro del juego con el que dos jugadores se conectan **directamente entre sus
PCs** (peer a peer). La meta es que puedan **intercambiar Pokémon y luchar**, sin
depender de ningún servidor de juego.

Los dos jugadores deben tener **el mismo juego**: una partida de Z no conecta con
una de Añil (el handshake rechaza la versión distinta). Ver
[`docs/analysis-pokemon-anil.md`](docs/analysis-pokemon-anil.md).

Se instala con un kit de dos `.bat`: no hace falta Ruby, no se modifica
`Scripts.rxdata` ni ningún asset del juego, y se puede desinstalar.

## Para jugadores

Necesitas: Windows 10/11, tu copia de **Pokémon Z v2.18** o **Pokémon Añil v4.1.1**
funcionando y la **misma versión e instalación** que tu amigo (si los datos difieren,
la conexión se rechaza).

1. **Descarga el kit** (`.zip`) desde [Releases](../../releases) y descomprímelo en cualquier carpeta.
2. **Instala:** doble clic en `instalar.bat` y arrastra la carpeta del juego sobre la ventana. Verás `INSTALADO`. (Hace una copia de seguridad de `mkxp.json`.)
3. **Abre `Game.exe`** y carga tu partida.
4. **En Pokémon Z:** entra en cualquier **Centro Pokémon** y habla con la **recepcionista** de pelo castaño rojizo (la del mostrador de la izquierda, junto a las flores; la que ofrece «Recordar movimiento»). Entre sus opciones aparece **Online**: elígela y se abre el menú **Online**. Si no hay nadie en el Centro (un tramo de la historia vacía los Centros), lee el **Tablón de Misiones**: después del texto pregunta si quieres abrir el menú Online. **En Pokémon Añil:** no hay recepcionista; pulsa **F7** en el mapa.
5. **Anfitrión:** elige **Crear sala online**. Tu código se copia solo: pégaselo a tu amigo por WhatsApp, Discord, etc.
6. **Invitado:** copia ese código y elige **Unirse online**; aparece ya pegado, pulsa Enter. Te sale **tu código de vuelta**: mándaselo al anfitrión, que lo pega y pulsa Enter.

En unos segundos el menú dice `Estado: conectado (enlace directo)` con el nombre del otro entrenador, la latencia y su versión de PokePeer. La primera línea de la ventana muestra **tu versión** de PokePeer: los dos tenéis que tener la misma (si no, el rechazo dice cuál tiene cada uno).

Si la conexión se corta un momento (Wi-Fi que parpadea), el menú dice `reconectando...` y lo reintenta solo durante 25 s; si vuelve, todo sigue. Si alguno cambia de red (por ejemplo de Wi-Fi a datos), hacen falta códigos nuevos.

> **Tu código lleva tu IP pública** (y un secreto de un solo uso). Compártelo solo
> con la persona con la que vas a jugar.

Si algo falla, abre un [issue](../../issues) y adjunta el archivo `P2P\p2p.log`
de **los dos** jugadores.

¿LAN o Tailscale en vez de códigos? Usa **Crear sala LAN / Unirse por IP:puerto**
(puerto 45690). Esa guía, la resolución de problemas y cómo desinstalar están en
[`dist/README.md`](dist/README.md).

## Cómo funciona

Casi todos los PCs están detrás de un router (NAT) que bloquea las conexiones que
llegan de fuera. PokePeer usa la misma idea que Tailscale, pero en pequeño y sin
servidores propios:

- **Dos códigos, en lugar de un servidor.** Cada código contiene la dirección pública del jugador y un secreto aleatorio. Os los pasáis por chat: ese chat hace de «servidor de coordinación».
- **STUN público** (Google y Cloudflare) solo sirve para que cada juego descubra su IP y puerto públicos. Por ahí no pasa nada de la partida.
- **Hole punching UDP:** los dos juegos se envían paquetes a la vez; así cada router abre un «agujero» para el otro y la conexión queda establecida.
- **Cifrado:** cada paquete va cifrado y autenticado con **ChaCha20-Poly1305** (implementado en Ruby puro y validado con los vectores del RFC 8439). Las claves salen de **los dos** secretos: con solo un código no se puede entrar.
- **Entrega fiable:** sobre UDP hay acuses (dentro de los propios paquetes de datos) y retransmisión, y encima la sesión del juego (`HELLO` / `WELCOME` / latido cada 2 s).
- **Reconexión:** si en 3,5 s no llega nada, el enlace pasa a «reconectando» y durante 25 s reintenta con las mismas claves hacia la última dirección y las del código, sin perder ni duplicar mensajes.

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

Detalle técnico y pruebas: [`docs/enlace-directo.md`](docs/enlace-directo.md).

## Limitaciones

- **Sin relay:** si los dos jugadores tienen un NAT «difícil» (algunas redes 4G/5G, CG-NAT o ciertos routers), no conecta. El menú avisa tras 30 s. Alternativas: LAN o [Tailscale](https://tailscale.com/download) con **Crear sala LAN**.
- **Aún no hay intercambio ni combate.** Hoy solo hay sesión: conectar, ver al otro entrenador y mantener la conexión.
- **Falta probar dos PCs en Windows reales.** El menú abre en Windows (confirmado), pero la conexión entre dos PCs distintos no se ha confirmado todavía.
- **Reconexión limitada:** solo en el enlace por código y si al menos uno conserva su dirección; por LAN/IP un corte de más de 4,5 s cierra la sesión.
- **Criptografía propia sin auditar,** y sin secreto hacia adelante. Más en [`SECURITY.md`](SECURITY.md).
- Solo Windows, y solo **Pokémon Z v2.18** o **Pokémon Añil v4.1.1** (no conectan entre sí). Android no está soportado.

## Estado y hoja de ruta

**Beta / experimental.** Las [releases](../../releases) están marcadas como prueba (prerelease). La última es **v0.2.0-beta.3**; el soporte de Añil está en la rama `feat/pokemon-anil`, sin publicar.

| Fase | Contenido | Estado |
|---|---|---|
| 1 | Sesión: handshake, latido, desconexión, menú Online, log | Hecha |
| 1.5 | Kit sin Ruby (`instalar.bat`) y sala LAN / Tailscale | Hecha |
| Enlace directo | Códigos + STUN + hole punching + cifrado | Implementado; falta confirmar entre dos PCs en Windows |
| Pokémon Añil | Perfil v21.1 + menú con F7 (sin recepcionista) | Código y tests hechos; falta probar en Windows |
| 2 | Intercambio de Pokémon | Pendiente |
| 3 | Combate link (singles) | Pendiente |
| 4 | Pulido: objetos, dobles, reconexión | Pendiente |

Plan completo en [`docs/roadmap.md`](docs/roadmap.md). Cambios por versión en [`CHANGELOG.md`](CHANGELOG.md).

## Para desarrolladores

```
src/            # código del mod (fuente de verdad)
  p2p_preload.rb, p2p_loader.rb   # entrada por preloadScript y loader
  p2p/game.rb       # perfil del juego: Z v2.18 / Añil v4.1.1, entrenador y tecla
  p2p/core.rb       # sockets TCP no bloqueantes y framing
  p2p/protocol.rb   # mensajes con lista blanca (sin Marshal)
  p2p/transport.rb  # interfaz de transporte
  p2p/session.rb    # handshake, latido, desconexión
  p2p/link.rb       # enlace directo: códigos, STUN, hole punching, entrega fiable
  p2p/crypto.rb     # ChaCha20-Poly1305 en Ruby puro
  p2p/runtime.rb    # crear sala / unirse / bucle / log
  p2p/menu.rb       # menú Online (RGSS)
  p2p/npc.rb        # opción «Online» en la recepcionista (solo Pokémon Z)
dist/           # kit para jugadores (P2P/ es copia exacta de src/ + .bat)
test/           # suite sin gems (177 tests)
tools/          # utilidades (extraer/inyectar scripts, pruebas de red)
docs/           # documentación técnica (ver docs/README.md)
```

**Tests** (necesitan Ruby 3.x; sin gems, sin el juego):

```
ruby test/run_all.rb
```

Comprobaciones opcionales con los intérpretes reales (si los tienes):
`P2P_RUBY18=/ruta/ruby1.8` (lógica con Ruby 1.8.7), `P2P_UNSIGNED=1` (imita el
`Win32API` de mkxp-z, que devuelve enteros sin signo), `P2P_PWSH=/ruta/pwsh` (el
instalador real) y `ruby tools/link_real_check.rb` (STUN y UDP reales).

**Restricciones del runtime** (el código corre dentro de `Game.exe`):

- Ruby **1.8.7** de 32 bits en Z y **3.x** en Añil: sin `require_relative`, sin argumentos con nombre, sin gems.
- Sin hilos para la lógica del juego: nada bloquea; todo se bombea una vez por frame desde un gancho en `Graphics.update` (así la sesión sigue viva también en menús, diálogos y combates).
- `Win32API` (MiniFFI en mkxp-z) devuelve enteros **sin signo**: hay que convertir los resultados de Winsock.
- Si cambias `src/`, copia los `.rb` a `dist/P2P/`: un test comprueba que son idénticos byte a byte.

Más: [`CONTRIBUTING.md`](CONTRIBUTING.md), [`docs/architecture.md`](docs/architecture.md), [`docs/auditoria-f15.md`](docs/auditoria-f15.md).

## Aviso legal

PokePeer es un **proyecto de fans, sin ánimo de lucro y no oficial**. **No está afiliado
ni respaldado por** Nintendo, Game Freak, Creatures Inc., The Pokémon Company ni por
los autores de *Pokémon Z* ni de *Pokémon Añil*.

- **Pokémon** y sus nombres, personajes y marcas pertenecen a sus propietarios.
- **Pokémon Z** pertenece a sus autores (EricLostie y colaboradores; ver los créditos del juego). **Pokémon Añil** pertenece a los suyos (ver los créditos del juego).
- Este repositorio **no contiene el juego, ni assets, ni scripts originales del juego**: solo código propio. **Necesitas tu propia copia legal** de Pokémon Z v2.18 o de Pokémon Añil v4.1.1.
- No se redistribuye el juego. Úsalo bajo tu responsabilidad y respeta las normas de sus autores.

Más detalle en [`NOTICE.md`](NOTICE.md).
