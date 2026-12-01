# Auditoría Fase 1.5 — fallos demostrados y parches

**Fecha:** 01/12/2026 · **Rama:** `audit/f15-conexion` (sale de `goal/f15` e7b10a7) · sin push.
**Alcance:** `src/`, `dist/`, tests. No se ha tocado nada del juego (`Scripts.rxdata`, assets, DLL, PBS, partidas).

Los números de línea de la columna «Dónde» son del código **original** (`git show e7b10a7:<archivo>`).
Los scripts del juego se citan como `NNN - Nombre.rb:línea` (extraídos en `~/work/games/pokemon-z/analysis/scripts`).
mkxp-z se cita contra el tag **v1.3.0** de `github.com/mkxp-z/mkxp-z`.

## Herramientas reales usadas (no simulaciones)

| Herramienta | Para qué |
|---|---|
| **Ruby 1.8.7-p358** (paquete Debian `ruby1.8_1.8.7.358-7.1+deb7u3`, extraído en el scratchpad) | Ejecutar fuentes y tests con el intérprete de la versión del juego |
| Ruby 3.3.14 portable (el de `ESTADO.md`) | Suite principal |
| **PowerShell 7.4.6** para Linux | Ejecutar el bloque PowerShell real de los `.bat` |
| Código fuente de mkxp-z v1.3.0 (`binding/binding-mri.cpp`, `src/graphics.cpp`, `src/config.mm`) | Comprobar el comportamiento del motor |

PowerShell 7 no es el 5.1 de Windows: la regla de parseo de `if` y de comillas simples es la misma en los dos, pero hay que repetirlo en Windows (abajo).

## Tabla de fallos

| # | Sev. | Dónde (original) | Qué falla y por qué | Cómo se reproduce | Parche |
|---|---|---|---|---|---|
| 1 | **Bloqueante** | `dist/instalar.bat:55`, `dist/desinstalar.bat:45` | `$t.IndexOf('P2PPSBEGIN')` encuentra el marcador **dentro de la propia línea de PowerShell** (el carácter 2024 de 7674), no en `rem P2PPSBEGIN` (línea 126). `Invoke-Expression` recibe código batch empezando por `if errorlevel 1 goto :psfail` → error de parseo → `:psfail`. **El instalador no instala nunca**; el desinstalador sin backup tampoco. | PowerShell real sobre una copia del `mkxp.json` real: `Invoke-Expression: Missing '(' after 'if' in if statement.` exit 1, archivo sin cambios. Test: `TestAuditoria#test_bats_extraen_el_bloque_powershell_correcto`. | `LastIndexOf` (`instalar.bat:57`, `desinstalar.bat:47`) |
| 2 | **Bloqueante** | `src/p2p/menu.rb:82-90` | `P2POnlineMenu#main` no hace `Graphics.transition`. `Scene_Map#main` hace `Graphics.freeze` al salir del bucle (`057 - Scene_Map.rb:73`) y en mkxp-z `Graphics::update` **retorna sin dibujar mientras hay freeze** (`src/graphics.cpp:598`), y sin pasar por el limitador de FPS. Resultado: al pulsar F7 la imagen se queda congelada (parece que el juego se ha colgado), el menú es invisible y el bucle gira al 100 % de CPU hasta pulsar B a ciegas. | `TestAuditoria#test_menu_hace_transition_y_freeze` con un `Graphics` que reproduce la semántica de `graphics.cpp:589-627`: 0 frames dibujados. | `Graphics.transition` al entrar y `Graphics.freeze` al salir, como el resto de escenas (`menu.rb:86-96`) |
| 3 | **Grave** | `src/p2p/session.rb:99` | `seconds.round(2)`: en Ruby 1.8.7 `Float#round` no admite argumentos → `ArgumentError (1 for 0)` en el camino del timeout. La excepción sale de `Session#update` antes de `disconnect`, la recoge `Runtime#update` (`runtime.rb:139`) y la sesión **no pasa nunca a `:disconnected`**: la caída silenciosa (cable, NAT, crash) no se detecta jamás y se escribe una línea de error en `p2p.log` **en cada frame**. Los tests pasaban porque se ejecutan con Ruby 3.3. | Ruby 1.8.7 real: `estado tras 3 frames = :handshaking`, tres `ArgumentError: wrong number of arguments (1 for 0)`; con el parche, `:disconnected`. `test_session.rb` falla con 1.8.7 en `test_caida_se_detecta_en_menos_de_cinco_segundos`. | `((s.to_f * 100).round / 100.0)` (`session.rb:98-100`) + test estático de `round(`) |
| 4 | **Grave** | `src/p2p_loader.rb:96`, `src/p2p/menu.rb:94` | La sesión solo se bombea en `Scene_Map#update` y en el menú. El juego pasa mucho tiempo fuera de ahí: el menú de pausa es síncrono (`057 - Scene_Map.rb:186-194`), los mensajes solo llaman a `miniupdate` (`053 - Messages.rb:142-145`) y los combates tienen su propio bucle. Con `TIMEOUT = 4.0` (`session.rb:6`), **leer un diálogo o abrir la mochila más de 4 s corta la sesión** en el otro PC (y en este al volver). | Probe en subproceso (`test_preload.rb`, también con 1.8.7): con el loader original, `Graphics.update no bombea la sesion (esperado 3, obtenido 0)`. | `P2P::Loader.frame` en el hook de `Graphics.update` (todos los bucles pasan por ahí); el hook se instala también en modo inyección; `Runtime#update` no reentra (`p2p_loader.rb:117-134`, `runtime.rb:141-172`) |
| 5 | **Grave** | `src/p2p/runtime.rb:131` | `if @mode == :host && !@session` → tras **cualquier** sesión fallida (versión distinta, cierre, timeout) `@session` queda en estado terminal y la sala **deja de aceptar**. El siguiente invitado completa el TCP contra el backlog de `listen`, ve «conectado, esperando WELCOME» y muere por timeout. Además el socket fallido no se cerraba (ver #7). | `TestAuditoria#test_la_sala_sigue_aceptando_tras_una_sesion_fallida`: «la sala no volvio a llamar a accept». | La sala descarta la sesión terminada, guarda su motivo y vuelve a aceptar; el estado muestra el último intento; el anfitrión cierra el transporte tras mandar `REJECT` (`runtime.rb:148-157`, `192-195`, `session.rb:147-151`) |
| 6 | Menor | `src/p2p_loader.rb:97-98` | F7 abre el menú sin ninguna de las condiciones con las que el juego deja abrir el suyo (`057 - Scene_Map.rb:137`: evento en curso, menú desactivado, jugador moviéndose) ni las de salida temprana (`:128` mensaje abierto, transferencia, transición). Se puede cambiar de escena en mitad de una cinemática o con el menú desactivado por el juego. | Probe: con el loader original, «F7 abrio el menu con un mensaje abierto». | `P2P::Loader.menu_blocked_reason` + motivo en `p2p.log` (`p2p_loader.rb:75-117`) |
| 7 | Menor | `src/p2p/core.rb:376-377` | Si el peer cierra o hay error, `pump_incoming`/`flush` ponen `@closed = true`; luego `Connection#close` hace `return if @closed` y **no llama a `closesocket`**. Cada sesión caída deja un SOCKET en CLOSE_WAIT hasta cerrar el juego. | `TestAuditoria#test_cierre_del_peer_libera_el_socket`. | `close` siempre cierra el socket (`core.rb:380-386`) |
| 8 | Menor | `src/p2p/core.rb:176-177` | `connect` no bloqueante espera con `select` solo en `writefds`. En Winsock el **fallo** de un connect no bloqueante se notifica en `exceptfds` (documentación de `select`, MS Learn). Un «connection refused» no despierta el `select` y se espera el timeout entero (5 s) para acabar mostrando «timeout». | `TestAuditoria#test_connect_vigila_exceptfds` (comprueba que se pasa `exceptfds`). La semántica de Winsock **no** se ha podido ejecutar aquí: evidencia documental. | `exceptfds` con el mismo fd; `check_connect_error` lee `SO_ERROR` y distingue (`core.rb:170-180`) |
| 9 | Menor | `src/p2p/runtime.rb:49`, `116` | El comentario dice que el bombeo evita congelar el juego, pero `Runtime.instance` se crea sin `:pump` → `proc { }`. Mientras `connect` espera (hasta 5 s) la ventana no se redibuja. | Lectura directa: `menu.rb:65` usa `Runtime.instance`, que llama a `new` sin opciones. | El loader pone `pump = proc { Graphics.update }` (`p2p_loader.rb:147-151`); `pump` es `attr_accessor` |
| 10 | Menor | `src/p2p/session.rb:132-166` | `on_hello`/`on_welcome` no comprueban el estado: un segundo `HELLO` con la sesión ya conectada reenvía `WELCOME` y **sustituye la identidad del peer** sin avisar. | `TestAuditoria#test_hello_duplicado_no_reabre_el_handshake`. | Fuera de `:handshaking` se desconecta con motivo (`session.rb:137-140`, `166-169`) |
| 11 | Menor | `dist/instalar.bat:55`, `desinstalar.bat:45` | La ruta del `.bat` va dentro de un literal `'%~f0'` de PowerShell: si la carpeta contiene un apóstrofo (`C:\Users\O'Brien\...`) el comando no parsea. | Parser de PowerShell real: `The string is missing the terminator: '.` | Ruta por variable de entorno `P2P_SELF` (`instalar.bat:56-57`) |
| 12 | Menor | `dist/instalar.bat:178` (bloque PS) | Al poner la coma en la última línea con valor, si esa línea tiene un comentario `//` final la coma queda **dentro del comentario** → JSON inválido. mkxp-z captura el error y **descarta todo `mkxp.json`** en silencio (`src/config.mm:107-126`): ni preload ni ajustes del juego. | PowerShell real: `"vsync": false // sin vsync,` seguido de `"preloadScript"`. | Función `Add-Comma` que coloca la coma antes del comentario (fuera de comillas) |
| 13 | Menor | `dist/desinstalar.bat:56` | `choice ... /D N` sin `/T`: `choice.exe` exige `/T` cuando hay `/D` (MS Learn: «/d … after waiting the number of seconds specified by /t»). Falla con error de sintaxis (errorlevel 255 → se trata como «N»): nunca pregunta. | Evidencia documental; **confirmar en Windows**. Test estático `test_choice_no_usa_D_sin_T`. | `/T 30 /D N` |
| 14 | Menor (latente) | `src/p2p/core.rb:280`, `332` | `MAX_INPUT_BUFFER = MAX_FRAME` se comprueba **antes** de partir frames: un frame legal de `MAX_FRAME` bytes (4 + 1 MiB en el buffer) cierra la conexión. Hoy ningún mensaje se acerca; con trades/batallas sí podría. | `TestAuditoria#test_frame_de_tamano_maximo_no_cierra_la_conexion`. | Tope `MAX_FRAME + 4` comprobado después de `split_frames` |
| 15 | Menor | `src/p2p/runtime.rb:98-101`, `114-116` | «Crear sala» con una sesión activa la abandona sin cerrarla; «Unirse» con una sala abierta deja el servidor escuchando. Sockets vivos sin dueño. | Lectura directa (no hay `close` de la sesión/servidor previos). | `host` cierra la sesión previa; `join` cierra sesión y sala previas |

### Hallazgo posterior, tras la primera prueba en Windows (01/12/2026)

| # | Sev. | Dónde | Qué falla y por qué | Cómo se reproduce | Parche |
|---|---|---|---|---|---|
| 16 | **Bloqueante** | `src/p2p/core.rb:11-24` (todas las llamadas a ws2_32) | El `Win32API` de mkxp-z 1.3.0 es MiniFFI y devuelve los enteros **sin signo**: `return ULONG2NUM(ret)` (`binding/miniffi-binding.cpp:330-332`). El `-1` de Winsock (error, `WSAEWOULDBLOCK`) llega como `4294967295` y todas las comprobaciones `< 0` fallan. En el Ruby de 32 bits del juego además es un Bignum: `buf[0, n]` lanza `RangeError` en cada frame. En el juego: «Crear sala online» se colgaba unos 8 s y fallaba sin enviar STUN; la sesión TCP (LAN/IP) también estaba rota. Los tests no lo veían porque el `Win32API` falso devolvía `-1` con signo. | `P2P_UNSIGNED=1` (el falso imita a MiniFFI) con **Ruby 1.8.7 de 32 bits real**: antes, `51 tests, 10 fallos` (`RangeError: bignum too big to convert into 'long'`, `link_host fallo: sin respuesta de STUN`, sesión TCP desconectada); después, `61 tests, 0 fallos`. | `P2P::Win32::Api` envuelve cada función y convierte el resultado a entero con signo (`Win32.signed`) |

 (no demostrable o no aplica)

- **Doble disparo de F7:** `Input.trigger?` es verdadero un solo frame y no hay ningún segundo llamador de `Scene_Map#update` en el mismo frame (`pbUpdateSceneMap` usa `miniupdate`, `053 - Messages.rb:142-148`). Aun así el parche solo abre el menú si `$scene` es ese mismo mapa (probe: «un segundo update con F7 creo otro menu» no ocurre).
- **Ctrl+O:** no existe en el código; solo F7.
- **F7 en batalla:** los combates de Essentials corren dentro de `Scene_Map#update` con su propio bucle; el parche de F7 no se ejecuta durante el combate.
- **F7 contra el juego:** `171 - PSystem_System.rb:156` usa F7 (`pbDebugF7`, solo con `$DEBUG`), pero `229 - TurboNuevo.rb:94` redefine `Input.update` sin F7: en la cadena final F7 está libre.
- **Hook de `Graphics.update` frente a 062/229:** el orden es correcto (nuestro wrapper queda dentro; el turbo lo llama solo en frames renderizados, suficiente porque el tiempo es de reloj). Probado con 1.8.7 en el probe `deferred_turbo`.
- **Ruta relativa en `load`:** con `rubyLoadpath` vacío mkxp-z añade `getcwd()` a `$:` (`binding-mri.cpp:771-783`); el `mkxp.json` real no define `rubyLoadpath`.
- **`$!` tras el preload:** mkxp-z aborta los scripts si `$!` no es nil tras los preloads (`binding-mri.cpp:582-584`); con 1.8.7 real `$!` vuelve a `nil` tras un `rescue`, así que las excepciones capturadas del loader no lo disparan.
- **`SO_REUSEADDR` en Windows:** MS documenta que permite a otro socket enlazar el mismo puerto aunque esté escuchando (dos instancias en el mismo PC podrían «robarse» la sala). No se ha podido reproducir aquí y cambiarlo por `SO_EXCLUSIVEADDRUSE` tiene su propio coste (no se puede reabrir mientras haya conexiones en TIME_WAIT). No se toca: con el relay (docs/conexion-sin-friccion.md) el cliente deja de escuchar en el camino normal. Queda en la lista de Windows.
- **PowerShell ausente:** `where powershell` lo detecta antes de tocar nada y da instrucciones manuales; correcto por lectura, no ejecutado.
- **Rutas con espacios y acentos:** probado el bloque PowerShell en `carpeta con espacios y O'Brien acentuada á`. El `set /p` con `chcp 65001` y acentos depende de la versión de Windows: pendiente.
- **Frames partidos y heartbeats perdidos:** ya cubiertos por `test_frames_parciales_se_acumulan` y por el timeout (que ahora sí funciona en 1.8.7, #3).

## Pruebas ejecutadas (salida real)

Suite principal (Ruby 3.3), `ruby test/run_all.rb`:

    94 tests, 0 fallos
    TODO EN VERDE

Antes de los parches, los tests nuevos de `TestAuditoria` fallaban (11 de los 13 iniciales; los 2 opcionales no se ejecutan sin variables de entorno). Después se añadió `test_anfitrion_cierra_tras_rechazar`, que también falla con el código original. Mensajes, entre otros:

    F TestAuditoria#test_bats_extraen_el_bloque_powershell_correcto: instalar.bat: Invoke-Expression recibiria "if errorlevel 1 goto :psfail"
    F TestAuditoria#test_menu_hace_transition_y_freeze: el menu nunca se dibujo (pantalla congelada)
    F TestAuditoria#test_la_sala_sigue_aceptando_tras_una_sesion_fallida: la sala no volvio a llamar a accept
    F TestAuditoria#test_fuentes_sin_round_con_argumento: .../src/p2p/session.rb usa round con argumento (no existe en 1.8.7)
    ...
    82 tests, 11 fallos

Y el probe de preload con el loader original:

    FALLO deferred: RuntimeError: Graphics.update no bombea la sesion (esperado 3, obtenido 0)
    FALLO deferred: RuntimeError: F7 abrio el menu con un mensaje abierto   (con la comprobacion de bombeo quitada)

Suite completa con los extras reales:

    P2P_PWSH=pwsh P2P_RUBY18=ruby1.8.7 P2P_PROBE_RUBY=ruby1.8.7 ruby test/run_all.rb
    94 tests, 0 fallos
    TODO EN VERDE

- `P2P_RUBY18`: `test_core`, `test_protocol`, `test_transport`, `test_session`, `test_runtime_menu` y `test_menu_api` con **Ruby 1.8.7 real** → `47 tests, 0 fallos`.
- `P2P_PROBE_RUBY`: los subprocesos de `test_preload` (preload diferido, turbo, inyección, bombeo, guardas de F7) con **Ruby 1.8.7 real**.
- `P2P_PWSH`: 15 ejecuciones reales de los `.bat` (instalar ×2 para comprobar que no duplica la entrada, y desinstalar) sobre 7 `mkxp.json`: el real del juego, sin preload, preload en una línea, multilínea, vacío, con comentario final y multilínea con comentario. Ruta con espacios, apóstrofo y acento. El resultado se valida como JSON tras quitar comentarios y comas finales.
- `ruby1.8.7 -c` sobre los 8 `.rb` de `src/`: `Syntax OK`.
- Relay de referencia: `python3 -I tools/relay/test_relay.py` → `RELAY: 5 comprobaciones en verde`.

## Qué queda por probar en Windows (no se puede aquí)

1. `instalar.bat` y `desinstalar.bat` en Windows 10/11 con **PowerShell 5.1**: carpeta con espacios, con apóstrofo, con acentos tecleados con `set /p`, y doble ejecución. Confirmar que `choice /T 30 /D N` pregunta.
2. Que mkxp-z de esta build lee `preloadScript` y escribe en `P2P\p2p.log` «modo preload (instalacion diferida)» y luego «Scene_Map#update parcheado».
3. **F7:** el menú se ve (fondo negro con las dos ventanas) y vuelve al mapa con B; F7 con un diálogo abierto o durante una cinemática no hace nada y deja `F7 ignorado: …` en el log.
4. Dos instancias en el mismo PC: sesión establecida; abrir el menú de pausa / leer un diálogo **más de 10 s** sin que se corte; matar un proceso y ver `desconectado: sin respuesta por 4.xs` o `transporte cerrado` en < 5 s.
5. Unirse a un puerto cerrado: error inmediato con `connect fallo: 10061` (no tras 5 s). Unirse a una IP inexistente: la ventana sigue redibujándose durante los 5 s.
6. Rechazo por versión y, sin reiniciar la sala, un segundo intento correcto que conecta.
7. `SO_REUSEADDR`: dos instancias creando sala en el mismo puerto (comportamiento a documentar).
8. Rendimiento: el hook añade una llamada a `Runtime#update` por frame; comprobar que el turbo (`ALT`/`L`) sigue igual.
