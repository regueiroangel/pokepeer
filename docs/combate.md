# Combate link

Combate individual entre dos jugadores conectados, con la escena y el motor de batalla del propio juego. Código: `src/p2p/battle.rb` (red, PRNG, hash y controlador; lógica pura) y `src/p2p/battle_engine.rb` (lo que cambia en `PokeBattle_Battle` y el arranque desde el mapa). Usa la base común (`src/p2p/pokemon_codec.rb` y `Session#send_message` / `send_bulk` / `take`, ver [`architecture.md`](architecture.md#2b-base-común-de-las-funciones-pokémon-por-la-red-y-blobs)).

Las referencias `NNN - Archivo.rb:línea` son de los scripts extraídos de Pokémon Z v2.18; `test/test_api_real.rb` (`COMBATE`) comprueba cada una contra los scripts reales con `P2P_GAME_SCRIPTS`.

## Flujo

1. Los dos están conectados (enlace directo o LAN). Uno elige **Combatir** en el menú Online → primero elige la regla (**Como están**, **Todos a nivel 50**, **Todos a nivel 100** o **Aleatorio**, ver «Modo aleatorio») → `BATTLE_CHALLENGE`.
2. Al otro, en el mapa (o en el menú, que se cierra), le sale «X te reta a un combate individual… ¿Aceptas?» (`Kernel.pbConfirmMessage`, `053 - Messages.rb:1022`), contando la regla de niveles si la hay. Rechazar → `BATTLE_ACCEPT ok=0` y el retador lo ve en pantalla.
3. Si acepta, cada lado manda su equipo como blob `BATTLE_TEAM` (36) por `Session#send_bulk`: `"PPTEAM1"` + número + cada Pokémon con `PokemonCodec.encode` (sin huevos, máximo 6). Al llegar se valida ya con `PokemonCodec.decode`.
4. Con los dos equipos, cada lado manda `BATTLE_SEED` con la semilla y el hash (FNV-1a) de cada equipo tal como lo tiene. Si no coinciden, se para.
5. Los dos abren la batalla con `pbNewBattleScene` + `pbBattleAnimation` + `pbSceneStandby` como `pbTrainerBattle` (`249 - Combate Inverso.rb:146-302`), sobre `P2PLinkBattle < PokeBattle_Battle`. El fondo es el Battleback del terreno de cada uno, como en un combate NPC (ver «Battleback»).
6. Al terminar se vuelve al mapa; el equipo, el dinero, la mochila, los interruptores y las variables quedan como estaban.

Tiempos: el reto caduca a los 60 s y el intercambio de equipos a los 45 s; los plazos se paran mientras el enlace reconecta.

## Battleback

Un combate link usa los Battlebacks del juego como un combate NPC, también tras una reconexión o pausa (la escena no se reabre: solo se espera en su ventana de mensajes):

- `BattleGame.run` calcula el entorno de ESTE mapa con `pbGetEnvironment` (`099 - PField_Field.rb:786`, lo mismo que hace `pbPrepareBattle`) y lo guarda en la escena (`scene.p2p_environment`).
- El `pbBackdrop` de la escena (`088 - PokeBattle_Scene.rb:1621`) lee `@battle.environment`; el parche le pone el entorno local solo mientras dibuja el fondo y lo devuelve después.
- Si el mapa no tiene metadato `BattleBack` o el entorno da un nombre sin PNG (`Field`, `IndoorA`, `Cave`…), el parche elige un fondo que sí existe en `Graphics/Battlebacks` según el entorno (`P2P::BattleGame.backdrop_for`: Pradera, Interior, Cueva, Agua…). Pone ese nombre en `$PokemonGlobal.nextBattleBack` solo mientras dibuja y lo restaura al terminar; así el plane del fondo tiene bitmap aunque el nombre original no tuviera archivo.

La **simulación** sigue con `PBEnvironment::None` en los dos juegos: Camuflaje y Poder Oculto dependen del entorno (`084:2646`) y los dos PCs pueden estar en mapas distintos. El fondo es cosa de cada pantalla, como la música.

## Lockstep determinista

### Orientación canónica y espejo

Los dos juegos simulan **exactamente la misma batalla**: el anfitrión de la sesión es el índice 0 (`party1`, abajo) y el invitado el índice 1 (`party2`, arriba) **en los dos**. No se invierten índices en la simulación porque el orden importa al motor:

- `pbPriority` (`085 - PokeBattle_Battle.rb:1154-1302`) recorre los combatientes 0-3, tira Garra Rápida por índice y desempata a velocidad igual con `pbRandom(2)` (`:1275`). Con índices invertidos el mismo número del PRNG daría el orden contrario.
- Cacheo, Anticipación y Alerta solo se activan si `pbOwnedByPlayer?` (`081 - PokeBattle_Battler.rb:1285/1303/1322`), y Alerta tira dados.
- `pbOwnedByPlayer?` se deja como en el juego (índices pares).

**El invitado ve el combate desde su lado (Fase 4):** abajo va él y su equipo, arriba el anfitrión, con sus textos en su sitio. Se hace solo en la escena, sin tocar la simulación ni el hash (`P2P::SceneMirror`, en `battle_engine.rb`):

- El `@scene` del invitado va dentro de un `Proxy` que traduce los índices de combatiente que el motor manda (0↔1 y 2↔3: `pbCommandMenu`, `pbFightMenu`, `pbSendOut`, `pbRecall`, `pbDamageAnimation`…), envuelve los combatientes que viajan como objetos —incluidos `pbHPChanged` y `pbFainted` (`081:867/882/895`, `083:1610`), que si no animaban la barra y el desmayo del lado contrario en la caja propia— y le da a `pbStartBattle` una `View` del combate en vez del combate real.
- Además intercambia `pbSendOut` ↔ `pbTrainerSendOut` (`088:2150/2195`): el motor llama a `pbTrainerSendOut` para el índice 1 y a `pbSendOut` para el 0, pero en pantalla el invitado está abajo. Sin este cambio el invitado veía su Pokémon de frente y el del anfitrión de espaldas. Con él, abajo se usa siempre el envío del jugador (sprite de espaldas) y arriba el del rival (sprite de frente).
- La `View` presenta el combate de abajo hacia arriba: `battlers`, `party1`/`party2`, `party1order`, `player`/`opponent` y las llamadas al combate con índice (`pbCanMegaEvolve?`, `pbSwitch`, `pbParty`…). Lo que solo depende de la paridad (`pbIsOpposing?`, `pbIsDoubleBattler?`) se delega tal cual: 0↔1 y 2↔3 conservan la paridad y responde lo mismo que en la pantalla del anfitrión.
- Los textos se dicen desde la pantalla: `pbThis` (`081:584`) instalado con alias por `P2P::BattlerPerspective` dice «rival» del anfitrión y nombra pelado al propio invitado. `pbThis` solo compone mensajes; no decide nada.
- La pantalla de equipo del invitado muestra su equipo con su orden (`party2order` a través de la `View`), así que ya no hace falta el apaño del `party1order` de la Fase 3.

Consecuencia: los logs y el hash de los dos lados siguen siendo canónicos (idénticos); solo la pantalla del invitado se espeja.

### PRNG

Toda la aleatoriedad del combate pasaba por el `rand` global: `pbRandom`/`pbAIRandom` (`085:264-270`) y un `rand` suelto del Huevo Mágico (`084 - PokeBattle_MoveEffects.rb:10158`); además el juego redefine el `rand` global (`207 - Menu Mejorado.rb:1102-1121`). Ese `rand` lo mueven también las animaciones, las transiciones (`191 - Transiciones.rb`), el título, etc., y cuántas veces lo hacen depende de los fotogramas de cada PC.

- `P2P::BattleRng`: **xorshift32** propio con máscara de 32 bits (mismo resultado en Ruby 1.8.7 de 32 bits con Bignum y en cualquier otro). Vector fijo en `test_battle.rb` (270369, 67634689, 2647435461; comprobado con otra implementación).
- `P2PLinkBattle#pbRandom` y `#pbAIRandom` usan ese PRNG.
- `P2P::BattleRandHook` se incluye en `PokeBattle_Battle`, `PokeBattle_Battler` y `PokeBattle_Move`: un `rand(...)` suelto en su código usa el PRNG de **su** batalla (`self` o `@battle`) si es un combate link; si no, llama al `rand` de siempre (`super`).
- La semilla sale de los dos lados: `FNV("id:nonce_anfitrión:nonce_invitado")`. Nadie la elige solo.
- El número de tiradas forma parte del hash de cada turno: una tirada de más en un lado se detecta en el turno siguiente.

### Elecciones

Cada punto de decisión tiene un número (`seq`) que los dos calculan igual, porque los dos ejecutan el mismo código:

| Punto | Método sustituido | Quién elige |
|---|---|---|
| Fase de comandos | `pbCommandPhase` (`085:2996-3136`) | Cada lado su combatiente, si `pbCanShowCommands?` (con Hiperrayo, Enfado… la elección se retiene y nadie manda nada) |
| Sustituto tras debilitarse | `pbSwitch` (`085:1417-1491`) | Cada lado el suyo; se sacan en orden de índice |
| Cambio a mitad de turno | `pbSwitchInBetween` (`085:1756`; lo llaman Botón Escape, Mudar, Ida y Vuelta… `081:3764/3786`) | El dueño del combatiente |

- El lado local elige con los menús del juego (`pbCommandMenu`, `pbFightMenu`, `pbSwitch` de la escena, `088 - PokeBattle_Scene.rb:2331/2402/2649`) y manda `BATTLE_CHOICE` (tipo, movimiento/Pokémon, objetivo, mega). **Nada se manda hasta que hay una elección confirmada.**
- **Volver atrás con B** mientras el turno no se haya enviado: en la lista de movimientos, B vuelve al menú de acción (el juego lo trae, `088:2402` devuelve -1); en la pantalla de equipo, B vuelve al menú de acción (cancancel); y en el menú de acción, B no confirma nada — el menú se vuelve a pedir (`pbCommandMenuEx` solo devuelve -1 con B en el índice 2 de dobles, `088:2398`, y el bucle del motor repite). No hizo falta tocar `BATTLE_CHOICE`: la cancelación es local, antes del envío.
- El lado remoto **no usa la IA**: espera la `BATTLE_CHOICE` de ese `seq` y combatiente.
- Después, en los dos juegos y en el mismo orden, se borra lo que dejó el menú y se registran las dos elecciones con las mismas llamadas (`pbRegisterMove`, `pbAutoChooseMove`, `pbRegisterSwitch`, `pbRegisterMegaEvolution`). Una elección remota que no vale aquí es una desincronización.
- Mochila y Ball: «No se pueden usar objetos de la mochila en un combate online». Huir = **rendirse** (con confirmación) → `BATTLE_END` de rendición; el otro gana.
- Megaevolución: el que elige comprueba su Mega Aro y su interruptor (`pbCanMegaEvolve?`, `085:2049`); el otro solo comprueba que el Pokémon puede (`hasMega?`, no ha megaevolucionado). Para el índice local, `pbHasMegaRing` mira la mochila local (`085:687-694` daba siempre `true` al otro lado). Volver atrás con B cancela también la mega pendiente.

### Hash y desincronización

Al empezar cada fase de comandos cada lado calcula `BattleDigest` y lo manda (`BATTLE_HASH`): PRNG (estado y tiradas), clima, turno, efectos del campo y de cada lado, los 4 combatientes (especie, forma, PS, estado, características, cambios de nivel, efectos, movimientos y PP…) y los dos equipos. El volcado nunca usa `object_id` (en Ruby 1.8.7 todo objeto responde a `id`).

- Si llega un hash distinto: se dice el turno y **qué partes** difieren (`b0`, `campo`, `rng`…), en pantalla y en `P2P\p2p.log`, junto con el texto completo de esas partes del lado local (`DESYNC detalle local …`). Con el log de los dos jugadores se ve la diferencia exacta.
- Se manda `BATTLE_END` de desincronización y los dos paran: el combate no cuenta.
- Al terminar normal, `BATTLE_END` lleva la decisión canónica (1 gana el anfitrión, 2 el invitado, 5 empate) y el hash final; cada lado espera la del otro (hasta 15 s) y comprueba que coinciden.

### Esperas, tiempo límite y reconexión

Mientras espera al otro, la ventana de mensajes de la batalla dice «Esperando a X…»:

- A los 60 s aparece la cuenta atrás; a los 120 s se pregunta **Seguir esperando / Terminar el combate**. Terminar manda `BATTLE_END` («sin respuesta») y el combate no cuenta.
- Si el enlace está **reconectando** (hasta 25 s, `docs/enlace-directo.md`), el combate queda en pausa («Reconectando con X…») y ese tiempo no cuenta. Al volver sigue donde estaba: el enlace no pierde ni duplica mensajes.
- Si la conexión se pierde del todo: «Se perdió la conexión con X. El combate no cuenta y tu equipo está como antes.»
- Rendición, desincronización o error del otro paran el combate en la siguiente espera.

Todo fallo propio dentro de la batalla se convierte en `pbAbort` (`085:257`): `PBDebug.logonerr` (`043 - PBDebug.rb:2-15`) se traga los `StandardError` y seguiría desincronizado; `BattleAbortedException` no es `StandardError` y la recoge `pbStartBattle` (`085:2748-2758`).

## Sin efectos en la partida

- **Equipos copiados:** la batalla usa `PokemonCodec.decode` de los blobs, también para el equipo propio (así los dos lados tienen exactamente los mismos datos). `$Trainer.party` no se toca. Se curan antes de empezar (regla `heal=1`).
- `internalbattle = false`: sin EXP, sin Pokédex (`pbSetSeen`, `085:666`), sin aumentos por medallas, sin desobediencia, sin dinero (`083:1144/1287`, `081:846/900/2676`).
- `pbGainEXP` no hace nada (también la versión de `203 - RepExp.rb:519`): sin aprender movimientos ni evolucionar.
- `pbEndOfBattle` propio: sin dinero, sin Pokérus (`085:4521-4538`), sin tocar `$Trainer.party` (`085:4546-4550`).
- `$game_switches` y `$game_variables` se copian durante el combate y se restauran al salir: lo que escriba el combate se descarta (p. ej. `231 - Sistema de Puntos.rb:37-45` resta puntos al debilitarse). En la copia se fuerzan a `false` los que cambian la lógica según la partida de cada uno: 279 y 453 (cortan el combate a los 2/3 turnos, `085:2941`), 215, 557 y `Boss`.
- No se disparan `Events.onStartBattle` / `onEndBattle` (Nuzlocke, evoluciones pendientes…). El combate inverso se desactiva (`PBTypes.setInverse(false)`, `249 - Combate Inverso.rb:421`).
- Clima del mapa y entorno (`pbPrepareBattle`, `099 - PField_Field.rb:788-806`) no se usan: clima 0 y `PBEnvironment::None` en los dos.
- `shiftStyle = false` (sin «¿Quieres cambiar de Pokémon?» cuando el otro saca uno).

## Reglas del reto y niveles

El reto (`BATTLE_CHALLENGE`) lleva `format=singles` y las reglas en texto `clave=valor;...`:

- `heal=1;items=0;mega=1` siempre. **Sin nivel** el texto queda exactamente igual que en la beta 0.3.0-beta.2: compatible en los dos sentidos con quien no haya actualizado.
- **Niveles:** quien reta elige **Como están** (no viaja nada), **Todos a nivel 50** o **Todos a nivel 100**, y la regla viaja como `level=50` / `level=100`. El invitado la ve en el aviso de aceptación y los dos la comprueban (`BattleLink.parse_rules`): unas reglas que no se entienden (p. ej. `level=55` de otra versión) se rechazan con «reglas distintas».
- El nivel se aplica **solo en la simulación**: `BattleGame.run` cura y ajusta (`pkmn.level = nivel` + `calcStats`, `123 - PokeBattle_Pokemon.rb:762/851`) las **copias** decodificadas de los blobs, que llegan iguales a los dos lados, así que el ajuste es idéntico y el hash coincide. La partida de nadie cambia.

| Tipo | Nombre | Campos |
|---|---|---|
| 30 | `BATTLE_CHALLENGE` | id, formato (`singles`), reglas (`heal=1;items=0;mega=1`, `level=50/100` si se eligió y `team=random` en el modo aleatorio), nonce, versión del mod |
| 31 | `BATTLE_ACCEPT` | id, ok, nonce, motivo |
| 32 | `BATTLE_SEED` | id, semilla, hash del equipo del anfitrión, hash del equipo del invitado |
| 33 | `BATTLE_CHOICE` | id, seq, combatiente, tipo (1 movimiento, 2 cambio, 3 automático), a, b, c |
| 34 | `BATTLE_HASH` | id, turno, hash, hash de cada parte |
| 35 | `BATTLE_END` | id, motivo (terminado, rendición, desincronización, sin respuesta, cancelado, error), decisión, hash, texto |
| 36 | `BATTLE_TEAM` | blob (sin esquema, por `send_bulk`): id + equipo |

Se registran con `Protocol.register` desde `battle.rb`.

## Modo aleatorio

Opción **Aleatorio** al retar: cada jugador combate con **6 Pokémon al azar, todos a nivel 50 y en su última evolución** (si la especie evoluciona). Fuera de eso puede salir cualquier especie del juego (legendarios y Fakemon incluidos), con objeto, naturaleza, EVs y movimientos al azar. La partida de nadie cambia: el equipo aleatorio solo existe para ese combate.

### Cómo usa el azar el juego (análisis)

| Dónde | Qué hace | Para el modo aleatorio |
|---|---|---|
| `248 - RandomMain.rb` (reto aleatorio de Z, interruptor **409**) | Con el interruptor encendido, `PokeBattle_Pokemon.new` cambia la especie por otra al azar (`:1010-1014`) y habilidades, tipos, movimientos y compatibilidad con MT salen de tablas al azar guardadas en `$PokemonGlobal` de cada partida (`:1052`, `:1154`). Filtra por BST, generación y medallas. | No sirve para equipos de combate (depende de la partida y de las medallas) y es **una fuente de desincronización**: con el 409 encendido, el mismo blob daría otra habilidad u otro tipo en cada juego. Ahora el 409 se fuerza a `false` en todo combate link (`FORCED_OFF_SWITCHES`) y mientras se genera el equipo aleatorio. |
| `158 - PBattle_OrgBattleGenerator.rb:318` `pbRandomPokemonFromRule` (Fábrica de Batalla de Essentials) | Especie al azar con preferencia por las de BST alto, naturaleza y EVs coherentes, objeto de una lista competitiva, 4 movimientos de los que puede aprender (`pbGetLegalMoves2`: nivel, MT y huevo, quitando los peores) y el Pokémon con `PBPokemon#createPokemon` (`156:193`, IVs 31). | **Es el generador que se reutiliza.** |
| `157 - PBattle_OrgBattleRules.rb:1425` `pbBattleFactoryRules` | Reglas de la Fábrica: sin Unown, cláusula de especie (`:574`) y de objeto (`:639`). | Se usan tal cual. |
| `253 - TorreBatalla.rb`, `187 - Wonder Trade.rb`, `241 - Generaentrenador.rb` | Equipos fijos elegidos con `shuffle`, especies por BST parecido, nivel según el equipo del jugador. | No encajan (listas fijas o dependen de la partida). |
| `085:264-270` `pbRandom` y el `rand` global (`207 - Menu Mejorado.rb:1102`) | El azar del combate. | Sin cambios: el combate link ya usa su PRNG propio (ver «PRNG»). |

### Cómo se genera el equipo (`src/p2p/random_team.rb`)

1. `P2P::RandomTeam.game_generator` toma `pbBattleFactoryRules(false, true)` y llama a `pbRandomPokemonFromRule` una vez por intento. Se usan las reglas de **nivel abierto (100)**: con las de nivel 50 el generador descarta las especies que no se pueden tener a ese nivel (`158:335`, `pbGetMinimumLevel` `127:151`), y no saldrían Dragonite, Tyranitar ni Hydreigon (55) ni Dragapult (60).
2. Se descarta el Pokémon si aún evoluciona (`pbGetEvolvedFormData` vacío = última evolución, `127:71`) o si rompe la cláusula de especie o de objeto (`SpeciesClause` / `ItemClause` del juego). Tras 60 intentos se deja de exigir la de objeto; a los 150 se abandona con un error claro. Lo normal son 6-10 intentos (0,1-0,4 s en el juego real).
3. `finish`: EVs como mucho a 252 por estadística (`EVSTATLIMIT`, `123:59`; el generador da 510 a una sola si solo marca una y el códec no admite más de 255), nivel 50, `calcStats` y curado.
4. Mientras genera, el interruptor 409 del reto aleatorio de Z se apaga y luego se deja como estaba.
5. Entre intento e intento se llama a `Graphics.update` (con una ventana «Generando tu equipo aleatorio… (n/6)»): la sesión se bombea desde ahí y no se corta aunque el generador tarde.

**Ojo con `Array#+`:** dentro de Pokémon Z, `a + [x]` **modifica `a`** y devuelve el mismo objeto (comprobado en el juego real; `String#+` no). La primera versión de las cláusulas usaba `team + [pkmn]` y metía en el equipo los candidatos rechazados; ahora copia con `dup.push`. `tools/ingame_random_test.rb` lo registra.

### Por la red

- El reto lleva `heal=1;items=0;mega=1;level=50;team=random`. `parse_rules` solo acepta `team=random` con `level=50`; cualquier otro valor de `team` es «reglas distintas».
- Quien reta genera su equipo **antes** de mandar el reto (desde el menú, con la ventana de progreso) y el estado del menú enseña el equipo. Quien recibe ve «X te reta a un combate aleatorio…» y, si acepta, genera el suyo en ese momento. Si no puede generarlo, rechaza con el motivo y el retador lo ve.
- Cada uno manda su equipo aleatorio como cualquier otro equipo (`BATTLE_TEAM`). Un reto aleatorio **nunca** manda el equipo de la partida: sin equipo aleatorio, falla.
- Desde ahí es un combate normal: semilla, hashes, lockstep y `level=50` aplicado a las copias. La generación usa el `rand` de cada PC; no hace falta que sea determinista porque viaja el resultado, no la semilla.
- Al leer la forma de un Pokémon el juego llama a `pbSeenForm` (`124 - Pokemon_MultipleForms.rb:8`), que apunta la forma como vista en la Pokédex del jugador. Pasa igual al decodificar cualquier equipo del combate link; solo afecta a las formas vistas, no a «visto/capturado».
- Anti-trampas: igual que en el resto del combate. Un cliente modificado podría mandar un equipo elegido a mano; el nivel 50 se aplica de todas formas en los dos lados.

## Pruebas

- `test/test_battle.rb` (Ruby 1.8.7): PRNG (secuencia, vector, firmas del `rand` del juego, `rand` suelto), mensajes, buzón y blob troceado de la base, equipo (copias, validación, **códec real** con `test/fake_game.rb`), hash (estable, parte que difiere, sin `object_id`), reto (aceptado, rechazado, caducado, cruzado, ocupado, equipo no válido, desconexión; **reglas con nivel**: lectura, viaje por la red, rechazo de reglas raras, ajuste solo de las copias) y el **lockstep** con dos batallas falsas que imitan la API de Essentials, conectadas por `Session` reales y ejecutadas en dos hilos (solo en el test): mismo hash en cada turno y mismo final, otra semilla otro combate, megaevolución, cambio voluntario, Ida y Vuelta, elección retenida, desincronización detectada en los dos, rendición, tiempo límite (seguir y terminar), reconexión en pausa, conexión perdida y equipo real intacto.
- **Espejo de la escena (Fase 4)** en `TestSceneMirror` y en el lockstep: mapa de índices (involución), la `View` del invitado (abajo su equipo y su entrenador, arriba el anfitrión; `pbParty`, mega y cambio sobre su índice real; delegación), el `Proxy` (índices espejados a la escena, combatientes envueltos en `pbDamageAnimation`/`pbChangePokemon`/`pbAnimation`, objetivo traducido de vuelta, anfitrión sin espejo), `pbThis` en perspectiva («rival» del anfitrión, propio pelado, aliado; y sin espejo los textos de siempre), y un lockstep completo con el invitado espejado: mismos hashes, mismos eventos y misma decisión.
- **Cancelar con B**: del movimiento al menú de acción, del menú de acción nada confirmado y de la pantalla de equipo al menú de acción — en los tres casos se pide otra vez el menú y se manda **una sola** `BATTLE_CHOICE` por turno, la de la elección final.
- **Todos al mismo nivel**: lockstep con equipos de niveles distintos ajustados a 50 en los dos lados, mismos hashes, copias ajustadas y equipos reales intactos.
- `test/test_battle_game.rb` + `test/battle_game_probe.rb` (subproceso con clases falsas del juego): reto recibido en el mapa → aceptar → equipos por `send_bulk` real → `BattleGame.run` contra un rival en otro hilo → mismos hashes, interruptores y variables restaurados (el 279 no corta), equipo intacto, PRNG desactivado; **Battleback**: la escena recibe el entorno local (`pbGetEnvironment`) y la simulación sigue en `None`; menú «Combatir» con **elección de niveles por nombre**, el nivel viaja y el remoto lo ve en su aviso; cancelar el reto y aviso de rechazo en el mapa.

- **Modo aleatorio** (`test/test_random_team.rb`): generador con guion (solo últimas evoluciones, sin especies ni objetos repetidos, cláusula relajada, EVs, nivel 50, error si no se puede completar, cláusulas aunque `Array#+` mute), interruptor 409 apagado al generar y restaurado (también si falla), reglas `team=random`, aviso, reto aleatorio por la red (manda los equipos al azar y nunca los de la partida, aceptar sin equipo, proveedor, rechazo con motivo, volver a un reto normal) y un lockstep completo con equipos aleatorios. En `battle_game_probe.rb`, con las funciones del juego simuladas: menú «Aleatorio», reto aleatorio aceptado en el mapa, combate completo, 409 apagado al generar y durante el combate.
- **Dentro del juego real** (`tools/ingame_random_test.rb`, solo pruebas): ejecuta el generador de verdad con los datos de Pokémon Z, pasa cada Pokémon por `PokemonCodec.check` y el equipo por `BattleTeam.decode`, la mitad de las veces con el 409 encendido. Resultado del 1-dic-2026: 6 equipos correctos, 35 especies distintas, 0,1-0,4 s por equipo.

## Prueba dentro del juego

Probado con dos copias del juego conectadas por LAN. Para repetirlo en un solo PC sin tocar la partida de nadie:

1. Copia la carpeta del juego dos veces (por ejemplo `analysis\combattest_a` y `combattest_b`), instala el kit en las dos y cambia `Title=` en `Game.ini` de cada copia (por ejemplo `Pokemon Z CombateA` / `CombateB`): así cada una guarda en `Saved Games\<Title>` y no toca `Saved Games\Pokemon Z`.
2. Copia una partida de prueba como `Game.rxdata` en esas dos carpetas de `Saved Games`.
3. Abre los dos `Game.exe`. En uno, Centro Pokémon → recepcionista → Online → **Crear sala LAN**; en el otro, **Unirse por IP:puerto** con `127.0.0.1:45690` (o por código).
4. En uno, **Combatir**; en el otro, aceptar. Jugad varios turnos (movimientos, un cambio, un debilitado con sustituto, una megaevolución si hay Mega Aro) y terminad o rendíos.
5. En los dos `P2P\p2p.log` deben salir las mismas líneas `P2P Combate turno N: hash XXXXXXXX` para cada turno, `combate … listo: semilla …` igual en los dos, y ninguna `DESYNC`. Al final, `fin local: decision D, hash H` igual en los dos.
6. Comprueba que el equipo de cada copia está igual que antes (PS, PP, estado, objetos) y que se vuelve al mapa.

Para probar la pausa: durante un turno, corta la red de un lado unos segundos (por código, no por LAN) y mira que sale «Reconectando con …» y que el combate sigue.

## Riesgos y siguientes pasos

- **Fuentes de desync conocidas:**
  - Código del juego que lea datos de la partida de cada uno dentro de la lógica: revisado `085`, `081`-`084`, `096` y los scripts que tocan la batalla (`203`, `219`, `224`, `231`, `233`, `249`, `252`); lo encontrado está neutralizado arriba. Un script que se haya pasado por alto daría un desync **detectado** (no silencioso).
  - Formas que dependen de la fecha (`getForm` por estación) si los dos PCs están en meses distintos (zonas horarias en el cambio de mes).
  - Iterar un `Hash` con claves `Symbol` en Ruby 1.8.7 (el orden depende del orden de creación de los símbolos en cada proceso). No se ha visto en la lógica de batalla.
  - Que los dos no tengan exactamente la misma instalación (scripts o PBS distintos). El saludo ya compara la versión y el hash de datos.
- **Espejo de la escena:** cubre lo que la escena ve y le piden a través de `@battle` y de los índices. Si algún método interno de la escena llegara a tocar el combate real por otro camino (no se ha visto en `088`), se vería como un detalle visual fuera de sitio, nunca como desync.
- Objetos de la mochila (Fase 4): `pbRegisterItem` con la mochila de cada uno y el efecto por la red.
- Dobles: el código de elecciones ya admite objetivo (`b`) y los índices 2/3, el espejo los cubre (0↔1, 2↔3), pero no se ha probado; falta el formato `doubles` en el reto.
- Tiempo límite del propio jugador: si el que tiene que elegir no elige, solo el otro puede terminar (no hay elección automática).
- Anti-trampas: cada juego valida las elecciones del otro contra su simulación y el equipo contra la lista blanca del códec, pero un cliente modificado podría mandar un equipo editado.
