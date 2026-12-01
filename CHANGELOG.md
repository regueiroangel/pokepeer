# Registro de cambios

Todas las versiones publicadas son **pruebas** (prerelease). Formato inspirado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/).

## [Sin publicar]

### Añadido
- **Pokémon Añil v4.1.1 (Essentials v21.1, mkxp-z 2.4.2) como segundo juego soportado**, sin cambiar el núcleo de red. `P2P::Game` (`src/p2p/game.rb`) detecta el juego en tiempo de ejecución: lee `Settings::GAME_VERSION` para el handshake y adapta `$player`/`trainer_type` (v21) frente a `$Trainer`/`trainertype` (v16). En Añil el menú Online se abre con **F7** (no hay recepcionista); en Z sigue abriéndose desde la recepcionista y F7 queda para `$DEBUG`. El menú usa un helper para `pbMessage`/`pbMessageFreeText`, que en v21 son métodos privados de `Object` y no de `Kernel`. Ver [`docs/analysis-pokemon-anil.md`](docs/analysis-pokemon-anil.md).
- **Z y Añil no se pueden conectar entre sí**: el handshake rechaza la versión de juego distinta con el motivo correspondiente.

### Corregido
- **Ctrl+V no pegaba el código del amigo.** La caja de texto del juego (`Kernel.pbMessageFreeText` → `Window_TextEntry_Keyboard`, `054 - TextEntry.rb:754-785`) solo lee `Input.gets`, que en mkxp-z 1.3.0 son eventos `SDL_TEXTINPUT`; Ctrl+V no genera ninguno. El único camino era el pre-relleno al abrir la caja, y solo si el portapapeles tenía **exactamente** el código. Ahora, mientras está abierta una caja de PokePeer, **Ctrl+V** y **Mayús+Insert** leen el portapapeles y ponen el código limpio. El resto de cajas del juego no cambian.
- **El código dentro de un mensaje no se aceptaba.** Se busca el código aunque venga con el mensaje de WhatsApp/Discord alrededor, comillas, espacios duros, caracteres invisibles, `\r\n` o partido en dos líneas (`LinkCode.scan`). Vale tanto al pegar como al escribirlo.
- **Portapapeles:** se lee primero con `Input.clipboard` de mkxp-z (Unicode, sin Win32API), después `CF_UNICODETEXT` y por último `CF_TEXT`; tamaño por `GlobalSize` y sin el tope de 256 caracteres. Handles y punteros sin signo de MiniFFI se pasan siempre como número. Cada fallo queda en `P2P\p2p.log` con el paso que falló.
- **Mensajes claros** al pegar: portapapeles vacío o ilegible, ningún código en lo copiado, **tu propio código** (el juego recuerda los que ha generado) y código del tipo equivocado (de sala cuando se espera el de vuelta, o al revés). Enter con la caja vacía usa el código del portapapeles si es el del amigo.
- **La caja deja escribir** aunque otra pantalla del juego haya apagado la entrada de texto (`Input.text_input = false` al cerrar el buscador de la mochila, `234 - DP Scripting Utilities.rb:84`): se activa mientras está abierta y se restaura después.
- **«Online» que no hacía nada:** si el menú no podía abrirse (pedido caducado, escena sin definir o error al crear el menu), antes solo quedaba en el log; ahora se dice en pantalla. Si el menú se cierra por un error, también. Si la lista de la recepcionista ya trae «Online» (p. ej. guardada así en una partida), se sigue atendiendo en vez de ignorarla.
- **Unirse con tu propio código (visto en un `p2p.log` real):** tras «Crear sala online» el código propio queda en el portapapeles; «Unirse online» lo ponía en la caja, lo aceptaba, cerraba **sin avisar** la sala propia y el juego intentaba conectar consigo mismo. Ahora el código propio no se pre-rellena, se rechaza con «ese es tu propio código…» y la sala sigue abierta. Unirse a otra sala con la propia esperando la cancela y lo registra (`enlace host cerrado (estado wait_code): …`).
- **Log de lo que queda abierto:** al salir del menú se registra qué sigue en segundo plano (`al salir sigue en segundo plano: …`); cada enlace que se cierra deja su estado y el motivo. La recepcionista registra también cuando se elige otra opción, cuando había otro mensaje abierto y por qué no ofrece «Online» (otra NPC, otro mapa, cancelar coincide).
- **Sala abierta sin salida:** con la sala esperando el código de vuelta, **Crear sala online** ahora pregunta: pegar el código de vuelta, crear una sala nueva, copiar otra vez tu código o cancelar.

### Pruebas
- 177 tests en verde (eran 169): `test/test_game.rb` cubre el perfil Z/Añil, `$player` con `trainer_type` simbólico y la identidad del handshake; `test_menu_api.rb` prueba también `pbMessageFreeText` definido en `Object` como en v21. `test/test_pegar.rb` (caja que imita la del juego sin Ctrl+V, Win32API sin signo con `CF_UNICODETEXT`, mensajes con Unicode/espacios/saltos, propio código, tipo equivocado, `Input.text_input`), ciclo guardar → cargar con `Marshal` de la lista de la recepcionista, avisos en pantalla del loader y del menú, y la secuencia del log real: crear sala, unirse con el propio código desde el portapapeles, salir del menú y volver a elegir «Online».

## [0.2.0-beta.3] - 2026-12-01

Versión **0.2.0-beta.3** (`P2P::MOD_VERSION`). No es compatible con beta.1/2: los dos jugadores tienen que actualizar (el mensaje de rechazo dice la versión de cada uno).

### Añadido
- **Reconexión automática en el enlace por código:** si dejan de llegar paquetes 3,5 s, el menú dice «reconectando…» y durante 25 s se reintenta con las mismas claves hacia la última dirección y las del código. Si vuelve, todo sigue sin perder ni duplicar mensajes; si no, se cierra con un mensaje claro. Si alguno cambia de red hacen falta códigos nuevos. Por LAN/IP no hay reconexión (documentado).
- **Menú con más información:** la primera línea muestra la versión de PokePeer; debajo, estado (conectado/reconectando, enlace directo o LAN/IP), nombre e ID del otro entrenador, latencia en ms y su versión de PokePeer.
- **Acceso de respaldo sin recepcionista:** mientras el interruptor 759 «NPCS desaparecidos» vacía los Centros (también se va el anciano del PC), al leer el **Tablón de Misiones** se pregunta si abrir el menú Online. Sin ese interruptor el tablón no cambia. Queda en `P2P\p2p.log`.
- `tools/bench_crypto.rb` y `tools/bench_session.rb`.

### Cambiado
- **Rendimiento (menos tirones):** ChaCha20 en mitades de 16 bits (sin Bignum en el Ruby de 32 bits del juego) y Poly1305 más ligero: cifrar un paquete pasa de 5,1 a 2,3 ms, con el mismo resultado byte a byte.
- **Menos paquetes:** latido cada 2 s (timeout 4,5 s, la caída se sigue detectando en menos de 5 s) y acuses dentro de los paquetes de datos. En una sesión parada, de 7,9 a 2,5 paquetes/s y de ~33 a ~6,5 ms de CPU por segundo.
- **Protocolo 2:** `HELLO`/`WELCOME` llevan la versión del mod; con otra versión se rechaza diciendo «versiones distintas de PokePeer: anfitrión X, invitado Y». El código del enlace lleva la versión de su formato y uno de otra versión se rechaza al pegarlo.

### Corregido
- Dos `PUNCH` podían contestarse entre sí para siempre con más de 125 ms de latencia.

### Cambiado (recepcionista)
- **El menú Online se abre hablando con la recepcionista de los Centros Pokémon** (sprite `campesinaw`, la de «Recordar movimiento / Niveles de los líderes / Exportar equipo», en los 23 Centros de v2.18). Entre sus opciones aparece **Online**, que abre el menú de siempre; al salir se vuelve al Centro. Sus otras opciones funcionan igual.
- La opción se añade en memoria enganchando `Interpreter#command_101`: no se modifica ningún mapa, `Scripts.rxdata` ni asset. El menú se abre en el siguiente frame del mapa, con el evento ya terminado y las mismas guardas que antes.
- **F7 / Ctrl+O ya no abren el menú en una partida normal**; solo con `$DEBUG` (modo prueba), para depurar.
- `P2P\p2p.log` registra el enganche, cuándo se ofrece y se elige «Online» y si el menú se abre o se descarta (y por qué).

### Pruebas
- 141 tests en verde (eran 119): crypto idéntico a la referencia y sin Bignum en 32 bits, acuses dentro de los datos, reconexión (corte breve, corte largo, sin perder ni duplicar, cambio de puerto, corte de un solo sentido), versiones en el handshake y el Tablón de Misiones con stubs y en el recorrido completo de `test_preload.rb`.
- La suite de red pasa también con Ruby 1.8.7 de 32 bits y `Win32API` sin signo (92 tests).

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
