# Pokémon Añil — adaptación de PokePeer

**Fecha:** 04/12/2026 (estado actualizado a v0.6.0; análisis original de la integración de `main` v0.4.0-beta.4)
**Ruta analizada originalmente:** `/home/regueiroangel/work/games/pokemon-anil/v4.1.1/Pokemon Anil`
**Versión objetivo del fork:** v4.14 (nombre de la carpeta del juego); `Settings::GAME_VERSION` informa **4.1.1**, que es la versión que viaja en el handshake. El análisis de APIs se hizo sobre la copia local disponible.
**Scripts extraídos:** `/home/regueiroangel/work/games/pokemon-anil/analysis/scripts` (450 archivos)
**Objetivo:** adaptar PokePeer sin reescribir el núcleo de red ni cambiar el comportamiento en Pokémon Z.

---

## 1. Resumen ejecutivo

**Se puede adaptar con cambios pequeños.** Pokémon Añil es tecnológicamente *más nuevo* que Pokémon Z, pero el motor sigue siendo mkxp-z y conserva justo las APIs de las que depende PokePeer (`Win32API`/MiniFFI, `SystemFunction036`, `preloadScript`, `Input.gets`, `Input.clipboard`, `Scene_Map`, `Graphics.update`). El núcleo de red (`core.rb`, `link.rb`, `crypto.rb`) **no se ha tocado**.

Lo que sí cambia es la capa de juego:

| | Pokémon Z v2.18/v2.19 | Pokémon Añil v4.14 (`GAME_VERSION 4.1.1`) |
|---|---|---|
| Motor | mkxp-z 1.3.0 | mkxp-z 2.4.2/d13f35c (2025-10-28) |
| Ruby | 1.8.7 de 32 bits | 3.x (`Ruby Library 3.3.0`, cadenas `3.2.0` en `Game.exe`) |
| Essentials | v16.x | **v21.1** |
| `Scripts.rxdata` | 4,88 MB / 255 scripts | 1,26 MB / 450 scripts |
| Entrenador | `$Trainer`, `trainertype` (entero) | **`$player`**, `trainer_type` (símbolo) |
| Mensajes | `Kernel.pbMessageFreeText` | **método privado de `Object`** (`def` de primer nivel) |
| Entrada al menú | recepcionista del Centro + F7 con `$DEBUG` | **F7 siempre** (no hay recepcionista en el juego) |

La versión va en el handshake (`GAME_VERSION`), así que **Z y Añil no se pueden conectar entre sí**; se rechazan con el motivo «juego distinto». Eso es lo correcto: no comparten datos.

---

## 2. Evidencia del juego

Datos leídos de la instalación real, no supuestos:

- `mkxp.json`: `windowTitle = "Pokémon Añil 4.0"`, 512×384, `vsync`, `subImageFix`. **No trae `preloadScript`** (PokePeer lo añade; el instalador ya sabe crear la clave o appended a un array existente).
- `Game.exe`: PE32+ x86-64. El binario contiene las cadenas `Win32API`, `MiniFFI`, `SystemFunction036`, `preloadScript`. Es decir: el `Win32API.new("ws2_32", …)` de `core.rb` y el RNG de `crypto.rb` siguen teniendo sitio.
- `Settings.rb:10` → `GAME_VERSION = "4.1.1"`. `Settings.rb:674` → `Essentials::VERSION = "21.1"`. `Settings.rb:676` → `MKXPZ_VERSION = "2.4.2/d13f35c"`.
- `MKXP_Compatibility.rb:2` confirma el motor; `:67` avisa si `System::VERSION` no coincide con lo esperado.
- `preload.rb` del juego parchea `Dir.exists?`/`File.exists?` para Ruby ≥ 3.2. Está **dormido** (no hay `preloadScript` en `mkxp.json`); se ha decidido **no activarlo** para no cambiar el arranque del juego (misma decisión que con Z, issue #9).
- `HTTP_Utilities.rb:53` conserva `pbDownloadToString`, pero ahora usa `HTTPLite`, no los sockets de la vieja `006 - Sockets.rb`. PokePeer no lo usa: trae su propio STUN sobre UDP.

### APIs de PokePeer comprobadas en Añil

| API que usa PokePeer | Dónde está en Añil | Resultado |
|---|---|---|
| `Scene_Map` / `Scene_Map#miniupdate` | `038 - Scene_Map.rb:121` | Sí |
| `Graphics.width/height`, `Graphics.update` | mkxp-z RGSS | Sí |
| `Window_CommandPokemon` | `318 - UI_PokeMart.rb:482`, `299 - UI_PauseMenu.rb:9` | Sí |
| `Window_UnformattedTextPokemon.newWithSize` | `299 - UI_PauseMenu.rb:12` | Sí |
| `pbMessageFreeText` | `094 - Messages.rb:904` | Sí, pero en `Object`, no en `Kernel` |
| `pbMessage` | `094 - Messages.rb:723` | Igual que arriba |
| `Input.gets`, `Input.clipboard`, `Input.triggerex?` | `428 - Easy Debug Terminal.rb:153-165`, `095 - TextEntry.rb` | Sí |
| `$game_temp.message_window_showing`, `$game_system.menu_disabled` | `059 - Game_Temp.rb:20`, `046 - Game_System.rb:14` | Sí |
| `F7` como tecla libre | no aparece en los 450 scripts (`F8` sí: `426 - Turbo.rb`) | Sí |
| `$player` / `trainer_type` | `033 - Game_SaveValues.rb:6`, `294 - Player.rb:73`, `291 - Trainer_Class.rb:4-7` | Sí |

---

## 3. Cambios aplicados (mínimos)

La integración está en la línea principal desde **0.5.0-beta.1**. No se ha modificado el protocolo de red, el cifrado ni el instalador en profundidad.

1. **`src/p2p/game.rb` (nuevo).** Perfil del juego. Detecta Essentials v20/v21 en tiempo de ejecución (se carga en preload, cuando `Settings` todavía no existe). Expone:
   - `version` → lee `Settings::GAME_VERSION` en Añil; `"2.18"` en Z.
   - `trainer`, `trainer_type_id`, `gender` → `$player`/`trainer_type` en Añil, `$Trainer`/`trainertype` en Z. El `trainer_type` simbólico se normaliza a entero con FNV-1a de 16 bits, determinista.
   - `receptionist?` y `menu_key_always?` → el loader decide si parchea la recepcionista y si F7 abre siempre.
2. **`src/p2p_loader.rb`.** Añade `game.rb` a la carga, no instala `npc.rb` en Añil y habilita F7 sin `$DEBUG` solo en Añil. En Z el comportamiento es el de siempre.
3. **`src/p2p/runtime.rb`.** La identidad del handshake usa `P2P::Game.version/trainer/trainer_type_id/gender` en vez de constantes y `$Trainer`.
4. **`src/p2p/menu.rb`.** Helper `p2p_send_game` que llama a `Kernel.pbMessage*` en Z y al método privado de `Object` en Añil. Sin él, la caja de pegar código y los avisos en pantalla fallarían en v21.
5. **`dist/P2P/`** resincronizado byte a byte con `src/` (lo comprueba `test_dist_kit.rb`).
6. **Tests:** la suite está en 451 en verde (en beta.11 eran 448, en beta.10 eran 447, en beta.9 eran 442, en beta.8 eran 420, en beta.7 eran 416 y en beta.6, 407). Nuevos `test/test_game.rb` (perfil, entrenador v16/v21, identidad), un test de `test_menu_api.rb` con `pbMessageFreeText` estilo v21 y un modo `anil` en `test_preload.rb` que verifica instalación sin recepcionista, versión 4.1.1 y F7 sin `$DEBUG`.

### Por qué no se ha tocado el resto

- `core.rb` llama a `ws2_32` con `Win32API` y ya convierte los enteros sin signo de MiniFFI. El binario de Añil contiene `MiniFFI`, así que la conversión sigue siendo necesaria y válida.
- `crypto.rb` usa `SystemFunction036` (presente en el `.exe`) con alternativa Ruby.
- El instalador ya **añade** una entrada a `preloadScript` sin borrar las existentes; en Añil crea la clave. No activa el `preload.rb` del juego, igual que en Z.
- El menú usa `Window_CommandPokemon` y `Window_UnformattedTextPokemon`, que existen en v21.

---

## 4. Riesgos y lo que queda por probar

1. **Prueba real parcial.** Ya se ejecutaron dos `Game.exe` de Añil v4.14 por LAN en un mismo PC: conexión, combates completos con hashes iguales y, en beta.9, un intercambio completo con evolución. Falta probar entre dos PCs en redes distintas. Tampoco hay prueba documentada entre un PC con Z y otro con Añil: no conectan entre sí.
2. **`Win32API` en mkxp-z 2.4.2.** La cadena está en el binario, pero en la ruta real de Añil la red se hace con `core_anil.rb` y `socket.so` de Ruby 3.3 (los sockets de Win32API de 32 bits fallaban en Anil x64). Si una build futura cambiara esto, haría falta otro backend; no se ha hecho porque sería un cambio mucho mayor.
3. **`Input::F7`.** F7 está libre en los scripts del juego y se usó en la prueba local para abrir el menú; si una build de mkxp-z lo reserva, las alternativas del loader (`triggerex?(0x76)`, Ctrl+O) siguen ahí.
4. **`preload.rb` dormido.** La comparación A/B quedó cerrada en beta.7: el kit solo añade `P2P/p2p_preload.rb` y **no** activa el `preload.rb` del juego. Si una futura build de Añil usa Ruby ≥ 3.2 y llama a `Dir.exists?`, habrá que revisarlo entonces.
5. **Intercambio:** adaptado y con el guardado de v21 (`Game.save` y Multi Save). Probado completo entre dos instancias de Añil (conexión, revisión, animación, evolución y guardado); la reconciliación tras un corte solo se ha visto dentro del juego en Z.
6. **Combate:** adaptado a la API `Battle` de v21 con `battle_anil.rb`. El invitado ve la escena desde su lado con `P2P::AnilMirror` (ver `docs/combate.md`). En beta.8 se corrigió la salida del sustituto al debilitarse un Pokémon y se probó un combate 3 contra 3 completo. En el **modo aleatorio** cada juego genera el equipo de su jugador y se lo manda al otro.

### Prueba mínima en Windows

1. Copiar `dist/P2P` y ejecutar `instalar.bat` arrastrando la carpeta `Pokemon Anil`.
2. Comprobar que `mkxp.json` queda con `"preloadScript": ["P2P/p2p_preload.rb"]` y que el juego arranca.
3. Cargar partida, pulsar **F7** en el mapa → debe abrirse el menú Online (en Z sigue haciendo falta la recepcionista o `$DEBUG`).
4. Repetir «Crear sala online» / «Unirse online» en dos PCs. El menú debe mostrar el nombre del otro entrenador (no «Jugador») y su ID.
5. Si falla, adjuntar `P2P\p2p.log` de los dos jugadores.

---

## 5. Integración con v0.5.0-beta.7

Tras fusionar `main`, el fork incluye intercambio, combate lockstep, pantalla
Online animada, Ctrl+V, reconexión y cancelar elección. Lo específico de v21 está
concentrado en `src/p2p/game.rb` (perfil), `src/p2p/anil.rb` (codec y adaptadores
de interfaz) y `src/p2p/battle_anil.rb` (combate); el modo aleatorio local está en
`src/p2p/random_anil.rb` y las correcciones de red en `src/p2p/core_anil.rb`.

**Intercambio en Añil:** adaptado. `src/p2p/anil.rb` sustituye el códec por
`PAK2` (el cuerpo de `PAK1`, que se sigue leyendo, más los datos propios de Añil:
menta, chapas, habilidad forzada, súper variocolor, cintas...), usa `$player`/`$player.party`, cambia la revisión a
`P2P::Game.call(:pbMessage, ...)`, guarda con `Game.save` (la ranura activa de
Multi Save) y hace la copia previa con `SaveData.get_full_path`. Codificar, leer y
pasar el Pokémon se hace con el Modo Random, el tope de nivel y el Nuzlocke
apagados (`P2P::Anil.neutral`), para que la partida de cada uno no lo cambie.

**Combate normal en Añil:** adaptado. `battle_engine.rb` crea alias de
`Battle`/`Battle::Battler`/`Battle::Move`/`Battle::Scene`, usa las elecciones con
símbolos (`:UseMove`, `:SwitchOut`, `:None`) y `battle_anil.rb` aporta el menú,
la conversión de elecciones, el cambio de Pokémon y la ventana de espera de v21.
El **modo aleatorio** se añadió en beta.5 con `random_anil.rb`: cada juego
genera el equipo de su jugador y se lo manda al otro (en Z los dos equipos los
deciden los dos juegos con `random_team.rb`, que emplea APIs de v16). La escena del invitado se espejó
en beta.4, se desactivó en beta.6 y vuelve a estar activa con `P2P::AnilMirror`
(ver `docs/combate.md`). En beta.8 se
completó un combate 3 contra 3 con dos instancias, y después el intercambio completo.

## 6. Anexo: rutas

- Juego: `/home/regueiroangel/work/games/pokemon-anil/v4.1.1/Pokemon Anil`
- Scripts extraídos + índice: `/home/regueiroangel/work/games/pokemon-anil/analysis/`
- Código del mod: `/home/regueiroangel/work/pokepeer/src/`
- Kit: `/home/regueiroangel/work/pokepeer/dist/`
- Analisis anterior de Z y detalle de combate: [`combate.md`](combate.md) e [`../CHANGELOG.md`](../CHANGELOG.md).
