# Registro de cambios

Todas las versiones publicadas son **pruebas** (prerelease). Formato inspirado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/).

## [Sin publicar]

### Cambiado
- **El menú Online se abre hablando con la recepcionista de los Centros Pokémon** (sprite `campesinaw`, la de «Recordar movimiento / Niveles de los líderes / Exportar equipo», en los 23 Centros de v2.18). Entre sus opciones aparece **Online**, que abre el menú de siempre; al salir se vuelve al Centro. Sus otras opciones funcionan igual.
- La opción se añade en memoria enganchando `Interpreter#command_101`: no se modifica ningún mapa, `Scripts.rxdata` ni asset. El menú se abre en el siguiente frame del mapa, con el evento ya terminado y las mismas guardas que antes.
- **F7 / Ctrl+O ya no abren el menú en una partida normal**; solo con `$DEBUG` (modo prueba), para depurar.
- `P2P\p2p.log` registra el enganche, cuándo se ofrece y se elige «Online» y si el menú se abre o se descarta (y por qué).

### Pruebas
- 119 tests en verde (nuevo `test_npc.rb`; `test_preload.rb` cubre el recorrido completo NPC → menú y F7 solo con `$DEBUG`).

## [0.2.0-beta.2] - 2026-12-01

Corrige la primera prueba en Windows de beta.1.

### Corregido
- **Cuelgue de «Crear sala online»:** el `Win32API` de mkxp-z 1.3.0 (MiniFFI) devuelve enteros sin signo, así que el `-1` de Winsock llegaba como `4294967295` y provocaba `RangeError` en cada frame. Ahora todas las llamadas de red convierten el resultado a entero con signo. También afectaba a «Crear sala LAN / Unirse por IP».
- **Menú:** los comandos usan su ancho real (ya no se cortan) y la barra de estado tiene tamaño fijo. Mientras busca la IP pública muestra «Preparando la conexión…». Si una opción falla, el menú no se cierra y el error queda en `P2P\p2p.log` con su traza.

### Pruebas
- 110 tests en verde, y la suite de red con Ruby 1.8.7 de 32 bits y un `Win32API` sin signo, como el del juego.

## [0.2.0-beta.1] - 2026-12-01

### Añadido
- **Enlace directo por código:** conexión por Internet sin instalar nada más, sin abrir puertos, sin escribir IPs y sin servidores propios. STUN público, hole punching UDP y ChaCha20-Poly1305 en Ruby puro (vectores del RFC 8439), con entrega fiable sobre UDP.
- Menú **Crear sala online / Unirse online** con códigos que se copian y pegan por el portapapeles.

### Corregido (auditoría de la Fase 1.5)
- Menú visible, sesión que late también en menús y diálogos, guardas de F7, detección de caídas en Ruby 1.8.7, instalador robusto (apóstrofos y comentarios en `mkxp.json`).
- Integra lo de v0.1.1 (Ctrl+O, flush, instrumentación del menú).

### Estado
- 108 tests en verde. Sin probar todavía en Windows dentro del juego. Sin relay: con algunas redes 4G/5G o ciertos routers puede no conectar; alternativa LAN o Tailscale.

## [0.1.1] - 2026-11-30

### Corregido
- `instalar.bat`: usa `LastIndexOf` para encontrar el bloque PowerShell embebido. En v0.1.0 encontraba la propia línea del comando y abortaba sin modificar `mkxp.json`.
- `desinstalar.bat`: mismo arreglo y `choice` con `/T 15` para que `/D N` sea válido.

### Pruebas
- Instalación, backup, edición de `mkxp.json` y desinstalación (con y sin backup) probadas en Windows. 80 tests en verde.

## [0.1.0] - 2026-11-30

### Añadido
- Primer kit de prueba: `instalar.bat`, `desinstalar.bat` y carpeta `P2P\` (sesión con handshake y latido, menú Online con F7, sala LAN / unirse por IP:puerto en el puerto 45690, log en `P2P\p2p.log`).
- Instalación sin Ruby mediante `preloadScript` de `mkxp.json`, con copia de seguridad.

> Esta versión tenía un fallo en el instalador; usa v0.1.1 o posterior.
