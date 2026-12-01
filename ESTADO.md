# Estado de PokePeer — Fases 1 y 1.5

**Fecha:** 30/11/2026 (actualizado el 1/12/2026).
**Juego objetivo:** Pokémon Z **v2.18** (la versión oficial actual; el repo decía v2.19 por error y ya está corregido).
**Rama:** `main`. Todo integrado y publicado.

---

## Actualización 1-dic-2026

- Fase 1 y 1.5 integradas en `main`; `test/run_all.rb` en **80 tests, 0 fallos**.
- Dos releases publicadas: **v0.1.0** (rota) y **v0.1.1** (instalador corregido). Usar siempre la última.
- **Bug encontrado y corregido en el instalador**: el bloque PowerShell buscaba la marca `P2PPSBEGIN` con `IndexOf` y la encontraba dentro de su propio comando, así que no insertaba nada en `mkxp.json`. Con eso, F7 no hacía nada y no se creaba `P2P/p2p.log`.
- Añadidos F7/Ctrl+O, refresco del menú y ajustes de sesión.
- **Sigue sin verificar en Windows**: que el preload se ejecute y que el menú abra. Primer dato a mirar: si existe `P2P/p2p.log` tras arrancar.
- Diseño de conexión sin IP en `docs/conexion-universal.md`; encargo para Claude Code en `docs/brief-claude.md`.

---

# Enlace directo por código — primera parte (01/12/2026, rama `feat/enlace-directo`)

Sin infraestructura propia: STUN público, dos códigos por chat, hole punching UDP y ChaCha20-Poly1305 en Ruby puro. Menú F7: **Crear sala online** / **Unirse online** (además de LAN e IP). Detalles, seguridad y qué falta en [`docs/enlace-directo.md`](docs/enlace-directo.md).

- `ruby test/run_all.rb` → **108 tests, 0 fallos** (también con Ruby 1.8.7 real).
- `tools/link_real_check.rb`: STUN real, conexión cifrada y sesión con latido usando sockets reales → `RESULTADO: OK`.
- Pendiente: ejecutarlo en Windows dentro del juego, y sobre todo entre dos redes distintas.

---

# Auditoría F1.5 (01/12/2026, rama `audit/f15-conexion`)

Detalle completo en [`docs/auditoria-f15.md`](docs/auditoria-f15.md) y decisión de conexión en [`docs/conexion-sin-friccion.md`](docs/conexion-sin-friccion.md).

**Correcciones a lo que este documento daba por probado:**

- El instalador **no funcionaba**: el bloque PowerShell se extraía mal (el marcador aparece en la propia línea de `powershell`). La «simulación equivalente» no ejecutaba el `-Command` real. Ahora se ejecuta con PowerShell 7.4 sobre el `mkxp.json` real y seis variantes.
- La detección de caída en < 5 s **no funcionaba en Ruby 1.8.7** (`Float#round(2)` lanza `ArgumentError`). Los tests pasaban porque se ejecutaban con 3.3. Ahora la suite de lógica también se ejecuta con Ruby 1.8.7-p358 real (`P2P_RUBY18`).
- El menú F7 habría salido **invisible** (pantalla congelada) por no hacer `Graphics.transition` tras el `Graphics.freeze` de `Scene_Map#main`.
- La sesión solo latía en el mapa: un diálogo o un menú de más de 4 s la cortaba. Ahora se bombea desde `Graphics.update`.
- Hay 15 fallos en total, con parche y test de regresión; `ruby test/run_all.rb` → **94 tests, 0 fallos**.

**Conexión sin IP ni puertos:** hace falta un **relay alojado** con código de sala. Hay un prototipo probado en `tools/relay/`; el cliente todavía no lo usa.

---

# Fase 1.5 — instalación sin Ruby y kit para un amigo

**Objetivo:** que un amigo pueda probar PokePeer en su PC Windows sin instalar Ruby y sin repackear los 5 MB de `Data/Scripts.rxdata`.

## Qué cambió

1. **Vía principal: `preloadScript` de `mkxp.json`.** El kit añade
   `"P2P/p2p_preload.rb"` a la clave activa `preloadScript`. mkxp-z ejecuta ese
   archivo después de descodificar `Scripts.rxdata` pero antes de ejecutar sus
   scripts: `Graphics` e `Input` ya existen, pero `Scene_Map` y las ventanas del
   juego todavía no.
2. **Instalación diferida sin hilos ni timers.** `p2p_preload.rb` carga
   `p2p_loader.rb`; el loader carga la lógica pura (`core`, `protocol`,
   `transport`, `session`, `runtime`) y engancha `Graphics.update`. En el primer
   frame en que ya existen `Scene_Map`, `Input`, `Window_CommandPokemon` y
   `Window_UnformattedTextPokemon`, carga `menu.rb` (su guard crea
   `P2POnlineMenu`) y parchea `Scene_Map#update` una sola vez.
3. **La inyección en `Scripts.rxdata` sigue funcionando.** Si el loader se
   ejecuta después de los scripts, `game_ready?` ya es verdadero y se instala
   inmediatamente. `tools/inject_script.rb` no se ha tocado.
4. **No se activa el `preload.rb` dormido del juego.** Ese archivo hace un fix
   de Zlib con `MKXP.zinflate`; activarlo sin necesidad podría romper el juego en
   esta build. El kit solo añade su propia entrada y no lo modifica.
5. **Hallazgo importante: no se puede restaurar `Graphics.update`.** El juego
   reenvuelve ese método después del preload:
   - `062 - Transitions.rb:11` → `alias update_KGC_SpecialTransition update`
   - `229 - TurboNuevo.rb:40` → `alias fast_forward_update update`
   - `229 - TurboNuevo.rb:54` → `def update`

   Restaurar el método original al instalar borraría el wrapper del turbo. El
   hook de PokePeer se queda en la cadena: tras instalar solo cuesta una
   comprobación booleana por frame y el turbo sigue funcionando. Hay una prueba
   de regresión que simula exactamente esos alias.

## Kit `dist/`

    dist/
      instalar.bat          # copia P2P/, backup de mkxp.json, añade preloadScript
      desinstalar.bat       # restaura el backup o quita solo nuestra entrada
      README.md             # pasos para el amigo, LAN y Tailscale
      P2P/
        core.rb  protocol.rb  transport.rb  session.rb
        runtime.rb  menu.rb  p2p_loader.rb  p2p_preload.rb

No contiene assets, gráficos, audio, mapas, PBS, DLL, `.exe`, `Data/`,
`Scripts.rxdata` ni partidas. Los 8 `.rb` son copias byte a byte de `src/`
(comprobado por `TestDistKit`).

## Qué SÍ está probado aquí (evidencia real)

Comando `ruby test/run_all.rb`:

    80 tests, 0 fallos
    TODO EN VERDE

Los 80 incluyen los 47 de la Fase 1 y estos nuevos:

- `TestPreload#test_preload_instalacion_diferida_con_clases_de_juego_falsas`:
  subproceso aislado con `Graphics`, `Input` y `Kernel.pbMessageFreeText`
  falsos. Sin `Scene_Map`/ventanas al cargar el preload no se instala y no hay
  excepción; al definirlas y llamar `Graphics.update` se instala, se sigue
  llamando al `update` original de `Scene_Map`, F7 cambia `$scene` a
  `P2POnlineMenu` y dos frames no duplican el parche.
- `TestPreload#test_preload_no_pierde_el_wrapper_del_turbo`: reproduce los
  alias de `062 - Transitions.rb` y `229 - TurboNuevo.rb`, instala y comprueba
  que el wrapper del turbo se sigue llamando.
- `TestPreload#test_inyeccion_instala_al_momento`: la vía alternativa
  (`p2p_loader.rb` inyectado después de los scripts) instala al momento y define
  `P2POnlineMenu`.
- `TestPreload#test_preload_sin_Graphics_no_lanza_y_no_instala`.
- `TestPreload#test_loader_y_preload_sin_hilos_ni_apis_prohibidas` (sin
  `Thread`, `require_relative`, `JSON.`, `Marshal.load/dump` ni `sleep`).
- `TestApiReal` (24 comprobaciones): lee la línea exacta de los scripts reales
  y verifica cada API que usa PokePeer. Si la carpeta de scripts no existe,
  salta con `[SALTO]` en vez de fallar.
- `TestDistKit` (4 comprobaciones): los 8 `.rb` del kit coinciden con `src/`,
  no hay archivos del juego, los `.bat` están en CRLF y el README explica LAN,
  Tailscale, F7, 45690 y la desinstalación.

### APIs del juego verificadas contra los scripts extraídos

| API / comportamiento | Evidencia real (archivo:línea) | Uso en PokePeer |
|---|---|---|
| Bucle raíz | `255 - Main.rb:75` `Graphics.update`, `:82` `$scene.main` | Punto donde ya están todas las clases; el hook instala en el primer frame |
| `Scene_Map` | `057 - Scene_Map.rb:6` clase, `:62` `main`, `:100` `update` | Parche de `update` y bombeo de la sesión |
| `Graphics.update` / `Input.update` | `057 - Scene_Map.rb:66/67` | Se reenvuelve solo `Graphics.update`; `Input.update` no se toca |
| `Input.trigger?` | `057 - Scene_Map.rb:131` `Input.trigger?(Input::C)` | Mismo patrón para `Input::F7` |
| `Input::F7` / `F8` | `169 - PSystem_Controls.rb:31/32` (`F7=27`, `F8=28`) | F7 abre el menú; F8 se deja para el turbo |
| `Window_CommandPokemon` | `051 - SpriteWindow.rb:3232` clase, `:3235` `initialize(commands,width=nil)` | Menú de tres comandos |
| `Window_UnformattedTextPokemon` | `051 - SpriteWindow.rb:3435` clase, `:3442` `text=`, `:3457` `initialize(text="")` | Ventana de estado |
| `Graphics.width` | `051 - SpriteWindow.rb:3327` | Posicionar las ventanas |
| `Kernel.pbMessageFreeText` | `054 - TextEntry.rb:816` firma completa | Pedir `IP:puerto` |
| Reenvuelto de `Graphics.update` | `062 - Transitions.rb:11`, `229 - TurboNuevo.rb:40/54` | Motivo por el que el hook no se restaura |

### Lógica del instalador

La edición de `mkxp.json` se probó con una simulación equivalente sobre el
`mkxp.json` real (que tiene comentarios `//`) y sobre casos con
`preloadScript` en una línea, en varias líneas y vacío: el resultado es JSON
válido tras quitar comentarios y comas finales, y la entrada no se duplica.
Los `.bat` están en CRLF y validan `Game.exe`, `mkxp.json` y
`Data\Scripts.rxdata` antes de tocar nada.

## Qué NO está probado aquí (pendiente en Windows)

- Ejecutar `instalar.bat` / `desinstalar.bat` en Windows real (PowerShell 5.1,
  xcopy, permisos, SmartScreen). Aquí no hay Windows.
- Que mkxp-z 1.3.0 de esta build lea `preloadScript` y ejecute
  `P2P/p2p_preload.rb` antes de `Scripts.rxdata` (el código de mkxp-z lo
  soporta y el `mkxp.json` lo documenta, pero no se ha ejecutado).
- Que F7 abra `P2POnlineMenu` en el juego real, que las ventanas se vean bien y
  que el parche de `Scene_Map#update` no interfiera con el turbo.
- TCP real con `ws2_32` entre dos ventanas, firewall de Windows, NAT y
  Tailscale.
- Que el juego arranque con el kit instalado en una copia real v2.18.

Los pasos exactos para el amigo están en [`dist/README.md`](dist/README.md).
Si algo falla, el primer sitio a mirar es `P2P\p2p.log`.

## Archivos de esta fase

- `src/p2p_loader.rb` (refactor: preload + inyección, instalación diferida).
- `src/p2p_preload.rb` (nuevo, entrada de `preloadScript`).
- `dist/` (kit completo, `.bat` y README).
- `test/test_preload.rb`, `test/test_api_real.rb`, `test/test_dist_kit.rb`.
- `README.md` (vía principal sin Ruby).

---

# Fase 1 — sesión P2P (histórico)

## Entorno donde se ha trabajado

- Linux. El juego **no se puede ejecutar aquí**: necesita Windows + mkxp-z 1.3.0 (Ruby 1.8.7 + `ws2_32`).
- Ruby portable usado para los tests (sin instalar nada):

      export LD_LIBRARY_PATH=$HOME/work/tools/ruby/usr/lib/x86_64-linux-gnu
      export RUBYLIB=$HOME/work/tools/ruby/usr/lib/ruby/3.3.0:$HOME/work/tools/ruby/usr/lib/x86_64-linux-gnu/ruby/3.3.0
      $HOME/work/tools/ruby/usr/bin/ruby3.3 test/run_all.rb

- Los fuentes están escritos para **Ruby 1.8.7**: sin `require_relative`, sin keyword args, sin gems, sin hilos y sin `json`/`Marshal` en el protocolo. En tests se sustituye `Win32API` por un winsock falso, por lo que **core.rb se ejecuta de verdad** (framing, socket, select, send/recv) aunque no exista Windows.

## Qué SÍ está probado aquí (evidencia real)

Comando `ruby -c` sobre todos los `.rb` del repo (salida real):

    src/p2p/core.rb: Syntax OK
    src/p2p_loader.rb: Syntax OK
    src/p2p/menu.rb: Syntax OK
    src/p2p/protocol.rb: Syntax OK
    src/p2p/runtime.rb: Syntax OK
    src/p2p/session.rb: Syntax OK
    src/p2p/transport.rb: Syntax OK
    test/run_all.rb: Syntax OK
    test/test_core.rb: Syntax OK
    test/test_helper.rb: Syntax OK
    test/test_protocol.rb: Syntax OK
    test/test_runtime_menu.rb: Syntax OK
    test/test_session.rb: Syntax OK
    test/test_transport.rb: Syntax OK
    tools/extract_scripts.rb: Syntax OK
    tools/inject_script.rb: Syntax OK
    tools/net_smoke_test.rb: Syntax OK

Comando `ruby test/run_all.rb` (salida real):

    . TestCore#test_buffer_de_entrada_tope
    . TestCore#test_connect_con_timeout_y_pump
    . TestCore#test_connect_usa_select_y_pump_sin_sleep
    . TestCore#test_frame_invalido_cierra_conexion
    . TestCore#test_frames_parciales_se_acumulan
    . TestCore#test_poll_devuelve_tipo_entero_y_payload
    . TestCore#test_send_frame_envia_bytes_por_el_socket
    . TestCore#test_servidor_activa_reuseaddr_antes_de_bind
    . TestMenuApi#test_b_vuelve_sin_cerrar_la_sesion
    . TestMenuApi#test_constructor_de_comandos_y_ventana_de_estado
    . TestMenuApi#test_loader_usa_f7_y_fuentes_no_usan_apis_inexistentes
    . TestMenuApi#test_main_vuelve_a_la_instancia_anterior_al_salir
    . TestMenuApi#test_prompt_usa_la_firma_de_kernel_pbmessagefreetext
    . TestProtocol#test_frame_malformado
    . TestProtocol#test_generacion_de_frames_y_resto
    . TestProtocol#test_lista_blanca_rechaza_trade
    . TestProtocol#test_nombre_no_ascii_no_rompe_el_codec
    . TestProtocol#test_ping_pong_y_reject
    . TestProtocol#test_roundtrip_hello
    . TestProtocol#test_sin_marshal_ni_json_en_el_protocolo
    . TestProtocol#test_tipos_reservados_solo_constantes
    . TestProtocol#test_version_y_nombres
    . TestRuntimeMenu#test_crear_sala_usa_reuseaddr_y_espera
    . TestRuntimeMenu#test_direccion_ip_puerto
    . TestRuntimeMenu#test_hash_estable_y_cambia_con_los_datos
    . TestRuntimeMenu#test_identidad_de_handshake_completa
    . TestRuntimeMenu#test_loader_y_menu_sin_hilos_ni_marshal
    . TestRuntimeMenu#test_log_escribe_archivo
    . TestRuntimeMenu#test_menu_comandos_y_salida
    . TestRuntimeMenu#test_menu_no_se_unela_con_direccion_vacia
    . TestRuntimeMenu#test_unirse_arranca_handshake_y_bombea_connect
    . TestRuntimeMenu#test_unirse_con_connect_fallido_devuelve_motivo
    . TestSession#test_caida_se_detecta_en_menos_de_cinco_segundos
    . TestSession#test_extremo_a_extremo_sobre_core_con_sockets_falsos
    . TestSession#test_handshake_host_invitado
    . TestSession#test_hash_de_datos_distinto_se_rechaza
    . TestSession#test_heartbeat_ping_pong_cada_segundo
    . TestSession#test_intervalos_de_heartbeat_y_timeout
    . TestSession#test_lista_blanca_en_session
    . TestSession#test_sin_hilos_ni_marshal
    . TestSession#test_transporte_cerrado_desconecta_al_instante
    . TestSession#test_version_de_juego_distinta_se_rechaza
    . TestSession#test_version_de_protocolo_distinta_se_rechaza
    . TestTransport#test_adaptador_sobre_connection_real
    . TestTransport#test_adaptador_usa_connection
    . TestTransport#test_fake_transport_closed
    . TestTransport#test_fake_transport_entrega_frames_al_peer
    ----------------------------------------
    47 tests, 0 fallos
    TODO EN VERDE

En concreto queda demostrado:

1. **Handshake completo entre dos sesiones** con dos transportes falsos enlazados: `HELLO` del invitado -> `WELCOME` del host; ambas terminan en `:connected` y conocen nombre, trainer ID, versión de protocolo y versión del juego del otro (`TestSession#test_handshake_host_invitado`). Además `test_extremo_a_extremo_sobre_core_con_sockets_falsos` repite handshake, `PING`/`PONG` y caída usando **dos `P2P::Connection` reales de core.rb** sobre un par de sockets falsos (equivalente a localhost en Linux: el framing, `poll_frames` y `send_frame` reales pasan por el camino).
2. **Heartbeat cada segundo:** con un reloj simulado, ambas sesiones intercambian `PING`/`PONG` y contabilizan latencia (`test_heartbeat_ping_pong_cada_segundo`).
3. **Detección de caída en menos de 5 s:** timeout configurado de 4 s; al advancear 4.1 s sin respuesta la sesión pasa a `:disconnected` con motivo `sin respuesta por 4.1s` (`test_caida_se_detecta_en_menos_de_cinco_segundos`). Si el transporte se cierra, la detección es inmediata (`test_transporte_cerrado_desconecta_al_instante`).
4. **Rechazo con motivo claro:** versión de protocolo distinta (`local=1 remoto=99`), versión de juego distinta (`2.19` vs `2.18`) y hash distinto producen `REJECT` con ese texto; el invitado también pasa a `:rejected` (`test_version_*`, `test_hash_*`).
5. **Lista blanca:** un frame `TRADE_OFFER` (tipo 20) se descarta antes de decodificar y cierra la sesión; `TRADE_*`/`BATTLE_*` solo existen como constantes (`test_lista_blanca_en_session`, `test_tipos_reservados_solo_constantes`).
6. **Core arreglado:** `SO_REUSEADDR` antes de `bind`; `connect` usa `select` con timeout y llama al callback de bombeo, y se ha verificado que **no llama a `sleep`** (se anula `sleep` en el socket falso); buffer de entrada limitado a 1 MiB, cerrando la conexión si se excede. Se corrigió también la lectura del byte de tipo (`buffer[4]` devolvía un carácter, no un entero).
7. **Integración probada como lógica:** `Runtime#host` crea el servidor con reuseaddr, `Runtime#join` arranca el handshake con callback de bombeo, `MenuModel` despacha los tres comandos y `Log` escribe en archivo.

## Qué NO está probado aquí (pendiente en Windows)

- Ejecutar el juego: **imposible en esta máquina** (Windows + mkxp-z). Por tanto no está verificado:
  - Que `load "P2P/*.rb"` funcione desde el `customScript`/Scripts.rxdata parcheado con `tools/inject_script.rb`.
  - Que el parche de `Scene_Map#update` y la tecla **F7** abran realmente `P2POnlineMenu` (F8 la usa el turbo).
  - Que `Window_CommandPokemon`, `Window_UnformattedTextPokemon`, `Graphics.width/height` y `Kernel.pbMessageFreeText` se comporten como se espera en esta build del juego (firmas verificadas en la tabla anterior, pero ejecutadas solo con stubs aquí).
  - Comunicación TCP real con `ws2_32` entre dos ventanas: `bind`, `accept` y `connect` reales, NAT/f firewall, y latencia real de `PING`/`PONG`.
  - Que `Data/Scripts.rxdata` exista en la ruta usada por `Runtime#data_hash` (si no existe, se usa solo la versión del juego como hash; **ambos jugadores deben tener la misma instalación**).
- No hay prueba de reconexión, código de sala, presence/chat, trade ni batalla: están fuera de Fase 1.
- `Marshal` sigue usándose en `tools/inject_script.rb` para repack de `Scripts.rxdata` (es local, no datos remotos) y en la Fase 0; el protocolo de sesión no lo usa.

## Comprobación de APIs reales de Pokémon Z v2.18

Verificado contra los 255 scripts extraídos en
`/home/regueiroangel/work/games/pokemon-z/analysis/scripts` (mismos números de línea que `docs/analysis-pokemon-z.md`). Ninguna llamada de Fase 1 usa una API inexistente:

| API tocada | Evidencia real en el juego | Uso en PokePeer |
|---|---|---|
| `Window_CommandPokemon` | `051 - SpriteWindow.rb:3232` (clase), `:3235` (`initialize(commands,width=nil)`), `:3252` (`newWithSize`). **No existe `Window_Command`** en el juego. | `menu.rb`: `Window_CommandPokemon.new(comandos, 200)`. |
| `Window_UnformattedTextPokemon` | `051 - SpriteWindow.rb:3435` (clase), `:3442` (`text=`), `:3457` (`initialize(text="")`). | `menu.rb`: ventana de estado con `text=` (reemplaza a `Window_Base`). |
| `Kernel.pbMessageFreeText` | `054 - TextEntry.rb:816`: `def Kernel.pbMessageFreeText(message,currenttext,passwordbox,maxlength,width=240,&block)`. Existe además `pbMessageFreeText(text,startMsg,maxlength)` en `134 - PScreen_Party.rb:816`, pero es un método de esa escena, **no** el de `Kernel`. | `menu.rb` llama al de `Kernel` con 4 argumentos: `(mensaje, "", false, 64)`. |
| `Input::F7` / `Input::F8` | `169 - PSystem_Controls.rb:31` (`F7 = 27`), `:32` (`F8 = 28`). `229 - TurboNuevo.rb:96` usa `Input::F8` para captura/turbo. | `p2p_loader.rb` usa `Input.trigger?(Input::F7)`; nunca F8. |
| `Graphics.width` / `Graphics.height` | API RGSS de mkxp-z (no está en `Scripts.rxdata`); uso real en `051 - SpriteWindow.rb:3327` (`Graphics.width`) y `174 - Debug.rb:234` (`Graphics.width, Graphics.height`). | `menu.rb` posiciona la ventana con `Graphics.width`/`Graphics.height`. |
| `Window_Base` | No hay `class Window_Base` en los 255 scripts: es API RGSS de mkxp-z. | **No se usa**; se prefiere la clase del juego `Window_UnformattedTextPokemon`. |
| `Scene_Map` | `057 - Scene_Map.rb:6` (clase), `:62` (`main`, con `if $scene != self` en `:69`), `:100` (`update`). El bucle raíz llama `$scene.main` en `255 - Main.rb:82`. | `P2POnlineMenu#main` hace `Graphics.update`/`Input.update`/`update` y devuelve `$scene` a la instancia anterior de `Scene_Map`. |

La suite incluye `test/test_menu_api.rb`, que define stubs con **estas mismas firmas** y verifica que `menu.rb` y `p2p_loader.rb` las respetan, sin RGSS.

## Prueba exacta de dos instancias en Windows

1. Copia tu instalación de **Pokémon Z v2.18** a dos carpetas distintas, por ejemplo
   `C:\PokePeer\A` y `C:\PokePeer\B`. No copies nada del juego al repo.
2. En cada carpeta crea `P2P\` y copia los seis `.rb` de `src/p2p/`
   (`core.rb`, `protocol.rb`, `transport.rb`, `session.rb`, `runtime.rb`, `menu.rb`).
3. Con Ruby de escritorio, inyecta el loader en cada copia (la herramienta crea `Scripts.rxdata.bak`):

       ruby tools\inject_script.rb "C:\PokePeer\A\Data\Scripts.rxdata" "P2P Loader" "C:\ruta\pokepeer\src\p2p_loader.rb"
       ruby tools\inject_script.rb "C:\PokePeer\B\Data\Scripts.rxdata" "P2P Loader" "C:\ruta\pokepeer\src\p2p_loader.rb"

4. Arranca `Game.exe` de A y de B (la carpeta `P2P\` debe quedar junto al exe).
5. En A, dentro del mapa, pulsa **F7** -> *Crear sala*. Anota el puerto mostrado (por defecto 45690) y comprueba `P2P\p2p.log`: debe decir `sala creada en el puerto 45690`.
6. En B, pulsa **F7** -> *Unirse por IP:puerto* y escribe `127.0.0.1:45690` (usa la IP lan de A si están en equipos distintos).
7. En ambos logs deben aparecer, en este orden: `conectado a ...`, `conexion entrante aceptada`, `handshake OK con ...`. El menú debe mostrar `estado: connected` y el nombre del otro entrenador.
8. Deja los juegos abiertos más de 3 segundos: el heartbeat no debe generar errores ni desconexiones en los logs.
9. Cierra el proceso de B sin avisar. En A, en **menos de 5 segundos**, el menú debe pasar a `estado: disconnected` y el log debe decir `desconectado: sin respuesta por 4.xs` (o `transporte cerrado` si Windows notifica el cierre antes).
10. **Rechazo por versión:** repite el paso 6 pero cambia en B la constante `VERSION` de `src/p2p/protocol.rb` a `2` (o `GAME_VERSION` a `2.19`). En A el log debe mostrar `rechazado: version de protocolo distinta: local=1 remoto=2` (o `version del juego distinta: local=2.18 remoto=2.19`), y en B `rechazado por el peer: ...`. Restaura el archivo después.
11. Para salir limpiamente, pulsa F7 -> *Salir* en ambos. La escena debe volver a la **misma instancia** de `Scene_Map` que estaba activa (no a una nueva).

Si alguno de los pasos 5-10 falla, anota el mensaje exacto de `P2P\p2p.log`: es la prueba que falta y no debe darse por buena.

## Commits de esta fase (en `goal/fase1`)

- `8ec0600` — protocolo binario con lista blanca, corrección de `core.rb` y suite inicial.
- `7dafad2` — transporte y tests de `core` con winsock falso.
- `f301ea0` — sesión host/invitado con handshake, heartbeat y desconexión.
- (este paso) — runtime, menú, loader, documentación y `ESTADO.md`.
