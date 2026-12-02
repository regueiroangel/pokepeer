# Funciones retiradas de PokePeer Desktop

**Decisión (2026-12-02):** la conexión debe funcionar **dentro del juego**. La
aplicación es solo un hub donde instalar el mod: nada de conexión ni añadidos.

Estas funciones se construyeron y probaron antes de esa decisión. Se documentan
aquí por si algún día interesan. Ninguna está en el código actual. En el equipo
de desarrollo hay una copia del árbol tal como estaba, fuera del repositorio:
`backups/desktop-con-conexion-2026-12-02/` (junto a la carpeta del repo), con
capturas en `capturas/`.

| Función | Qué hacía |
|---|---|
| Puente de estado | Un segundo `preloadScript` que contaba a la aplicación el estado del enlace |
| Estado de la conexión | Indicador permanente: conectado, desconectado o con problemas |
| Diagnóstico de red | STUN antes de jugar, con explicación y soluciones |
| Direcciones LAN y Tailscale | Mostrar y copiar la dirección propia para «Unirse por IP:puerto» |
| Amigos | Libreta rellenada sola con las conexiones, más altas a mano |
| Intercambios recientes | Lectura del historial del mod |
| Copia de la partida | Copiar `*.rxdata` a la carpeta de datos de la aplicación |
| Código de versión | Huella corta de `Scripts.rxdata` para compararla con el amigo |

## Puente de estado (`bridge/pokepeer_desktop.rb`)

- Se instalaba en `P2P\` y se añadía como **segunda** entrada de `preloadScript`.
- No modificaba el mod: usaba `P2P::Runtime.register_extension`, que ya existe, y
  leía `runtime.session`, `runtime.link`, `runtime.mode` y `runtime.server`.
- Escribía `P2P\estado_desktop.txt` (`clave=valor`, al cambiar y cada 2 s):
  `v=1`, `time`, `state`, `mode`, `via` (`code`/`lan`), `peer_id`, `peer_name`
  (hex), `peer_mod`, `latency`, `error` (hex), `end=1`. Sin `end=1` se ignoraba
  (archivo a medio escribir); con más de 8 s de antigüedad, juego cerrado.
- Estados: `offline`, `waiting`, `connecting`, `connected`, `reconnecting`,
  `disconnected`, `rejected`, `failed`.
- Añadía una línea por conexión a `P2P\amigos_desktop.txt`:
  `hora|id_entrenador|nombre_hex|version_mod`.
- No escribía códigos de sala, IPs ni secretos.

**Probado:** 8 pruebas con el código real del mod en Ruby 1.8.7 y 4.0, y dentro de
una copia de Pokémon Z (el registro mostraba `puente de PokePeer Desktop activo` y
el estado se renovaba cada 2 s). El estado «conectado» entre dos juegos reales no
llegó a probarse.

## Estado de la conexión

La aplicación leía los archivos de estado con un hilo que despertaba cada 1,5 s y
solo avisaba si algo cambiaba. El resumen priorizaba: conectado, reconectando,
fallo, esperando/conectando, juego abierto sin conectar; sin juego abierto, el
resultado del diagnóstico de red. Los fallos se traducían a consejos (por ejemplo,
«Tenéis versiones distintas»).

## Diagnóstico de red

- Un solo socket UDP envía un *binding request* STUN a los mismos servidores que
  usa `link.rb` (`stun.l.google.com:19302`, `stun.cloudflare.com:3478`,
  `stun1.l.google.com:19302`) y lee `XOR-MAPPED-ADDRESS`.
- Veredictos: sin DNS → sin Internet; sin respuestas → UDP bloqueado; una →
  probablemente bien; todas iguales → listo; distintas → NAT simétrico (se
  recomendaba Tailscale).
- Dirección de casa y de Tailscale (rango `100.64.0.0/10`) obtenidas con
  `connect` UDP, sin enviar paquetes.

**Probado:** con servidores STUN locales falsos y contra los reales.

## Amigos

- Ficha por juego e id de entrenador; releer el historial no contaba dos veces;
  un nombre puesto a mano se conservaba; una ficha quitada solo volvía tras una
  conexión posterior.
- Altas a mano con IP o nombre de Tailscale (validados) y botón «Copiar
  dirección» con el puerto 45690, para pegarla en el juego con Ctrl+V.
- Se guardaba en `amigos.json`.

## Intercambios recientes

Lectura de `P2P\intercambios\historial.txt`, líneas
`fecha hora id_intercambio resultado con_Nombre`; `hecho` se mostraba como
completado y lo demás como anulado.

## Copia de la partida

Copiaba los `*.rxdata` de `Saved Games\<Title de Game.ini>` (o `AppData\Roaming`)
a `copias\<juego>\AAAA-MM-DD_HH-MM-SS\`, guardando las 20 últimas. Nunca
restauraba ni modificaba la partida. El mod sigue haciendo su propia copia en
`P2P\copias` antes de cada intercambio.

## Código de versión

Los 8 primeros dígitos del SHA-256 de `Data/Scripts.rxdata`, como `0D2F-B0BC`. La
aplicación actual usa la huella completa solo para saber si la versión del juego
está comprobada.

## Si se recuperan

- El puente deja en la carpeta del juego algo que `desinstalar.bat` no conoce
  (restaura `mkxp.json` desde la copia, pero el `.rb` se queda en `P2P\`).
- La comprobación de red al abrir envía la IP del jugador a Google y Cloudflare;
  debe poder desactivarse y estar avisada.
- Una alternativa sin segundo `preloadScript` sería que el propio mod escribiera
  el estado, con sus pruebas en `test/`.
