# Arquitectura técnica

## Objetivo

Añadir **intercambios** y **batallas link** a Pokémon Z y a Pokémon Añil sin servidor central de juego, manteniendo el motor de batalla existente y minimizando parches sobre el código original. Las fases 2 y 3 se diseñaron sobre Pokémon Z (Essentials v16); en Añil (v21) habrá que usar las APIs equivalentes (`GameData`, `$player`, `trainer_type`).

## Principios

- **No reescribir Pokémon Essentials.** Reutilizar `PokeBattle_Battle`, `pbStartTrade` y la escena existente.
- **No bloquear el juego.** Sockets no bloqueantes y bombeo desde `Scene_Map#update` o bucles de espera con `Graphics.update`.
- **Ruby 1.8.7.** Sin gems, sin `require_relative`, sin hilos para la lógica del juego.
- **Todo parche es reversible.** La vía principal es `preloadScript` de `mkxp.json` (el kit guarda `mkxp.json.p2p.bak`); la inyección en `Scripts.rxdata` sigue disponible con backup `.bak`.
- **Misma versión en ambos clientes.** Handshake con versión y hash de datos.

## Capas

### 1. Transporte — `src/p2p/core.rb` (hecho)

- Win32API + `ws2_32`.
- TCP no bloqueante.
- `P2P::Server` y `P2P::Connection`.
- Framing: `[4 bytes longitud][1 byte tipo][payload]`.
- `poll` devuelve mensajes; `poll_frames`/`send_frame` exponen frames al adaptador.
- `SO_REUSEADDR` en el servidor; `connect` usa `select` con timeout y callback de bombeo (sin `sleep`).
- Tope de 1 MiB al buffer de entrada: un frame excesivo cierra la conexión.
- Probado como cliente y servidor en Windows (Fase 0) y con winsock falso en Linux.

### 2. Sesión — `src/p2p/session.rb` (hecha)

- Handshake: protocolo, versión del juego (**v2.18** en Z / **4.1.1** en Añil, leída de `Settings::GAME_VERSION`), hash de datos, nombre, trainer ID, tipo de entrenador y género. `$Trainer`/`trainertype` en Z; `$player`/`trainer_type` en Añil.
- `HELLO` -> `WELCOME`/`REJECT` con motivo claro; validación también en `WELCOME`.
- Heartbeat cada 2 s (`PING`/`PONG`); desconexión a los 4,5 s, sin hilos. En el enlace directo, si el enlace está reconectando la sesión queda en pausa (sin latido ni timeout).
- Protocolo 2: `HELLO`/`WELCOME` llevan la versión del mod (`P2P::MOD_VERSION`, en `protocol.rb`); con otro protocolo u otra versión del mod se rechaza mostrando las dos.
- `src/p2p/transport.rb` abstrae la conexión (`send_frame`, `poll`, `closed?`) y proporciona un transporte falso para tests.
- `src/p2p/runtime.rb` + `src/p2p/menu.rb` + `src/p2p_loader.rb`: crear sala / unirse / salir y log en `P2P/p2p.log`. El menú se abre desde la recepcionista de los Centros Pokémon (`src/p2p/npc.rb`, engancha `Interpreter#command_101`) o, si no está (interruptor 759), desde el Tablón de Misiones; F7/Ctrl+O solo con `$DEBUG` (F8 es del turbo).
- `src/p2p_preload.rb` es la entrada principal desde `mkxp.json`. Engancha `Graphics.update` y espera, sin hilos, a que existan `Scene_Map`, `Input` y las clases de ventana para instalar. No restaura `Graphics.update` porque el juego lo reenvuelve en `062 - Transitions.rb:11` y `229 - TurboNuevo.rb:40/54` (turbo).

### 2b. Base común de las funciones: Pokémon por la red y blobs

La usan el intercambio (tipos 20-29) y el combate (30-39). Rangos: **intercambio 20-29, combate 30-39, base 40-49**.

**Tipos de cada función** (`src/p2p/protocol.rb`): cada función registra los suyos en su propio archivo, sin tocar `protocol.rb`:

```ruby
P2P::Protocol.register(P2P::Protocol::TRADE_ACCEPT, "TRADE_ACCEPT", [["trade", :s], ["hash", :i]])
P2P::Protocol.register(P2P::Protocol::TRADE_OFFER, "TRADE_OFFER")   # sin esquema = blob
```

- Solo se pueden registrar tipos de 10 a 39 que no sean de la sesión; volver a registrar uno lo sustituye.
- `Protocol.pack_fields(schema, values)` / `unpack_fields(schema, bytes)`: el mismo formato `[2 bytes longitud][bytes]` de los mensajes, para meter varios campos dentro de un blob.

**Sesión** (`src/p2p/session.rb`):

| Método | Qué hace |
|---|---|
| `send_message(tipo, hash)` | Mensaje pequeño de un tipo registrado **con** esquema. `false` si no está conectada. |
| `send_bulk(tipo, datos)` | Blob de un tipo registrado **sin** esquema, de 0 a 64 KiB (`BULK_MAX`), partido en trozos `BULK_DATA` (40) de 900 B (`BULK_CHUNK`; cada frame < 1.100 B, `Link::MAX_FRAME`). Devuelve el id o `false`. |
| `take(tipos)` | Saca del buzón, en orden de llegada, lo de esos tipos (Array o Range): `[tipo, Hash]` o `[tipo, String]` (blob ya entero). Lo demás se queda para su función. |
| `inbox_size`, `partial_bulks` | Para tests y el log. |

Reglas: mensajes de funciones antes del saludo, trozos que no cuadran (empiezan a mitad, cambian de tamaño, superan lo anunciado o el tope, tipo no registrado), más de 4 blobs a medias (`BULK_OPEN_MAX`) o más de 256 mensajes sin recoger (`INBOX_MAX`) **cortan la sesión**. Si la sesión se cae o se cierra, lo que estaba a medias se descarta (nunca se entrega un blob incompleto); `BULK_ABORT` (41) descarta uno concreto. El enlace directo ya es fiable y ordenado, y reenvía lo pendiente tras una reconexión sin perder ni duplicar (`test/test_link_bulk.rb`).

**Pokémon** (`src/p2p/pokemon_codec.rb`):

| Método | Qué hace |
|---|---|
| `PokemonCodec.encode(pkmn)` | `PokeBattle_Pokemon` → `String` binario (`"PZK"` + versión + campos). |
| `PokemonCodec.decode(blob)` | Blob → `PokeBattle_Pokemon` nuevo, validado contra los datos de este juego. |
| `PokemonCodec.check(pkmn)` | `encode` + `decode` + comparación campo a campo; devuelve el blob o lanza. |
| `PokemonCodec.snapshot(pkmn)` | Hash comparable de los campos de la lista blanca. |
| `PokemonCodec.identity(pkmn)` | Identidad estable (`personalID`, `trainerID`, OT): no cambia al evolucionar ni al cambiar de mote. |

- Todo fallo es `P2P::Error` con el campo y el motivo. **Sin `Marshal`**.
- Lista blanca con id fijo por campo, tipo y rango (`FIELDS`): especie, forma (también las megas de Z), `formTime`, `personalID`, OT/ID/sexo del OT, idioma, experiencia, IVs, EVs (≤ 510), PS y estado, Pokérus, objeto (y los de combate `itemRecycle`/`itemInitial`/`belch`), carta (`PokemonMail`), fusión (un Pokémon dentro, un nivel), mote, felicidad, pasos de huevo, 0-4 movimientos con PP y Más PP, primeros movimientos, Poké Ball, marcas, datos de obtención, flags de habilidad/género/naturaleza/shiny, cintas, Repartir Exp., estadísticas de concurso, fechas, los campos de los Pokémon oscuros y el `@id` del reto aleatorio. Fuentes: `123 - PokeBattle_Pokemon.rb:6-56`, `124 - Pokemon_MultipleForms.rb:2-24`, `126 - Pokemon_ShadowPokemon.rb:351-357`, `203 - RepExp.rb:18`, `248 - RandomMain.rb:965`, `065 - PBMove.rb:65-89`, `120 - PItem_Mail.rb:2-13`.
- No viajan: las estadísticas (`calcStats` las recalcula al decodificar, `123:851-881`) y `@chatter` (la grabación de voz de Chatot, `128 - Pokemon_Chatter.rb:2`; se avisa en el log). Cualquier otra variable de instancia hace que `encode` falle: mejor no mandar que mandar a medias.
- `decode` crea el Pokémon con `allocate` (sin tirar dados ni leer archivos), comprueba que la especie, los movimientos y los objetos existen en **este** juego (constantes de `PBSpecies`/`PBMoves` como `getConstantName`, `178 - Compiler.rb:727`; objetos en `$ItemData`, `116 - PItem_Items.rb:19`), el nivel 1-100 por la tabla de experiencia, los PP por debajo de su máximo, los PS por debajo de los totales y que los textos son UTF-8 sin caracteres de control. Los textos salen en UTF-8 para que no choquen con los del juego en Ruby 3.
- Clases falsas del juego para tests: `test/fake_game.rb` (`fake_full_pokemon` tiene todos los campos).

### 3. Juego

- `trade.rb` + `trade_ui.rb`: oferta, confirmación en dos fases, aplicación, guardado (hecho, ver `docs/intercambio.md`).
- `battle.rb` + `battle_engine.rb` (**hecho**, Fase 3): combate individual en lockstep; `battle_hud.rb`: temporizador y Poké Balls del rival (solo presentación). Ver [`combate.md`](combate.md).

## Protocolo

| Tipo | Nombre | Dirección | Payload |
|---|---|---|---|
| 1 | HELLO | C↔S | versión, juego, hash, jugador |
| 2 | WELCOME | S→C | sesión, host |
| 3 | REJECT | S→C | motivo |
| 10 | POS | C↔S | map_id, x, y, dir, charset (reservado, sin usar) |
| 11 | CHAT | C↔S | texto (reservado, sin usar) |
| 20 | TRADE_OFFER | C↔S | blob: nonce + Pokémon codificado |
| 21 | TRADE_ACCEPT | C↔S | trade, hash de las dos ofertas |
| 22 | TRADE_CANCEL | C↔S | nonce, motivo |
| 23 | TRADE_COMMIT | C↔S | trade, paso (1 preparado, 2 adelante, 3 hecho) |
| 24 | TRADE_RECOVER | C↔S | trade, estado, pregunta/respuesta |
| 30 | BATTLE_CHALLENGE | C↔S | id, formato, reglas, nonce, versión (hecho) |
| 31 | BATTLE_ACCEPT | C↔S | id, ok, nonce, motivo (hecho) |
| 32 | BATTLE_SEED | C↔S | id, semilla, hash de cada equipo (hecho) |
| 33 | BATTLE_CHOICE | C↔S | id, seq, combatiente, tipo, a, b, c (hecho) |
| 34 | BATTLE_HASH | C↔S | id, turno, hash, hash por partes (hecho) |
| 35 | BATTLE_END | C↔S | id, motivo, decisión, hash, texto (hecho) |
| 36 | BATTLE_TEAM | C↔S | blob por `send_bulk`: id + equipo (hecho) |
| 40 | BULK_DATA | C↔S | id, tipo, total, posición, trozo (base común) |
| 41 | BULK_ABORT | C↔S | id, motivo (base común) |
| 90 | PING | C↔S | timestamp |
| 91 | PONG | C↔S | timestamp |

El payload de los tipos implementados usa un codec binario con lista blanca (`src/p2p/protocol.rb`): campos `[2 bytes longitud][bytes]`, enteros en decimal ASCII. **No se usa `Marshal` ni `json`.** Los tipos `TRADE_*` y `BATTLE_*` no son solo constantes reservadas: `protocol.rb` define las constantes y `trade.rb` / `battle.rb` los registran con `Protocol.register` y los usan de verdad.

## Intercambios

Hecho en la Fase 2: **`docs/intercambio.md`** (flujo, reglas, protocolo 20-24, confirmación en dos fases con el anfitrión como coordinador, diario en `P2P\intercambios` y reconciliación al reconectar). No se usa `Marshal` ni `pbStartTrade`: el Pokémon viaja con `PokemonCodec` y conserva su OT/ID reales; la animación es `PokemonTradeScene` del juego.

## Batallas link (MVP, hecho)

Diseño completo, referencias y pruebas en [`combate.md`](combate.md). Resumen:

- **Lockstep con orientación canónica:** los dos juegos simulan la misma batalla con el anfitrión en el índice 0 (abajo) y el invitado en el 1 (arriba); solo viajan las elecciones (`BATTLE_CHOICE`, una por punto de decisión numerado igual en los dos).
- **PRNG propio** (xorshift32) sembrado con los nonces de los dos: `pbRandom`, `pbAIRandom` y los `rand` sueltos del código de batalla (`P2P::BattleRandHook`). Las animaciones, el mapa y la red siguen con el `rand` global y no lo mueven.
- **Sin IA para el otro lado:** `pbCommandPhase`, `pbSwitch` y `pbSwitchInBetween` esperan la elección por la red; el lado local usa los menús del juego. Después se registran las dos elecciones igual en los dos juegos.
- **Hash del estado** al empezar cada fase de comandos (`BATTLE_HASH`), por partes; si difiere se para, se dice qué parte y se registra en `P2P\p2p.log`.
- **Sin efectos en la partida:** equipos copiados por el códec, `internalbattle = false`, sin EXP, dinero ni Pokérus, interruptores y variables restaurados al salir.
- Pendiente (Fase 4): objetos de la mochila y dobles. El espejo de la escena del invitado ya está hecho (ver `docs/combate.md`).

## Red

- **Internet:** enlace directo por código (STUN + hole punching UDP, cifrado ChaCha20-Poly1305), sin servidores propios. Ver [`enlace-directo.md`](enlace-directo.md).
- **LAN / Tailscale:** TCP directo por IP:puerto (45690), sin cifrar.
- **Sin relay:** con un NAT simétrico o CG-NAT en los dos lados no conecta; la alternativa es Tailscale.

## Seguridad

- `Marshal.load` de datos remotos es peligroso: el protocolo de sesión ya usa un serializador con lista blanca y nunca llama a `Marshal.load`. El intercambio (Fase 2) tampoco: usa `PokemonCodec` con lista blanca.
- Validar species, nivel, movimientos, habilidad, objeto, IVs/EVs.
- El host puede validar la party del invitado, pero no hay anti-cheat fuerte en P2P.
- Los dos códigos del enlace directo evitan conexiones accidentales y ajenas.
