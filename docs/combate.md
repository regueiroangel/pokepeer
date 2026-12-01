# Combate link (Fase 3)

Combate individual entre dos jugadores conectados, con la escena y el motor de batalla del propio juego. Código: `src/p2p/battle.rb` (red, PRNG, hash y controlador; lógica pura) y `src/p2p/battle_engine.rb` (lo que cambia en `PokeBattle_Battle` y el arranque desde el mapa). Usa la base común (`src/p2p/pokemon_codec.rb` y `Session#send_message` / `send_bulk` / `take`, ver [`architecture.md`](architecture.md#2b-base-común-de-las-funciones-pokémon-por-la-red-y-blobs)).

Las referencias `NNN - Archivo.rb:línea` son de los scripts extraídos de Pokémon Z v2.18; `test/test_api_real.rb` (`COMBATE`) comprueba cada una contra los scripts reales con `P2P_GAME_SCRIPTS`.

## Flujo

1. Los dos están conectados (enlace directo o LAN). Uno elige **Combatir** en el menú Online → `BATTLE_CHALLENGE`.
2. Al otro, en el mapa (o en el menú, que se cierra), le sale «X te reta a un combate individual… ¿Aceptas?» (`Kernel.pbConfirmMessage`, `053 - Messages.rb:1022`). Rechazar → `BATTLE_ACCEPT ok=0` y el retador lo ve en pantalla.
3. Si acepta, cada lado manda su equipo como blob `BATTLE_TEAM` (36) por `Session#send_bulk`: `"PPTEAM1"` + número + cada Pokémon con `PokemonCodec.encode` (sin huevos, máximo 6). Al llegar se valida ya con `PokemonCodec.decode`.
4. Con los dos equipos, cada lado manda `BATTLE_SEED` con la semilla y el hash (FNV-1a) de cada equipo tal como lo tiene. Si no coinciden, se para.
5. Los dos abren la batalla con `pbNewBattleScene` + `pbBattleAnimation` + `pbSceneStandby` como `pbTrainerBattle` (`249 - Combate Inverso.rb:146-302`), sobre `P2PLinkBattle < PokeBattle_Battle`.
6. Al terminar se vuelve al mapa; el equipo, el dinero, la mochila, los interruptores y las variables quedan como estaban.

Tiempos: el reto caduca a los 60 s y el intercambio de equipos a los 45 s; los plazos se paran mientras el enlace reconecta.

## Lockstep determinista

### Orientación canónica

Los dos juegos simulan **exactamente la misma batalla**: el anfitrión de la sesión es el índice 0 (`party1`, abajo) y el invitado el índice 1 (`party2`, arriba) **en los dos**. No se invierten índices en la simulación porque el orden importa al motor:

- `pbPriority` (`085 - PokeBattle_Battle.rb:1154-1302`) recorre los combatientes 0-3, tira Garra Rápida por índice y desempata a velocidad igual con `pbRandom(2)` (`:1275`). Con índices invertidos el mismo número del PRNG daría el orden contrario.
- Cacheo, Anticipación y Alerta solo se activan si `pbOwnedByPlayer?` (`081 - PokeBattle_Battler.rb:1285/1303/1322`), y Alerta tira dados.
- `pbOwnedByPlayer?` se deja como en el juego (índices pares).

Consecuencia: **el invitado se ve arriba** y los textos son los del anfitrión («X rival» para sus Pokémon, «¡Rojo te desafía!» con su propio nombre). Espejar solo la escena es la Fase 4 (abajo).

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

- El lado local elige con los menús del juego (`pbCommandMenu`, `pbFightMenu`, `pbSwitch` de la escena, `088 - PokeBattle_Scene.rb:2331/2402/2649`) y manda `BATTLE_CHOICE` (tipo, movimiento/Pokémon, objetivo, mega).
- El lado remoto **no usa la IA**: espera la `BATTLE_CHOICE` de ese `seq` y combatiente.
- Después, en los dos juegos y en el mismo orden, se borra lo que dejó el menú y se registran las dos elecciones con las mismas llamadas (`pbRegisterMove`, `pbAutoChooseMove`, `pbRegisterSwitch`, `pbRegisterMegaEvolution`). Una elección remota que no vale aquí es una desincronización.
- Mochila y Ball: «No se pueden usar objetos de la mochila en un combate online». Huir = **rendirse** (con confirmación) → `BATTLE_END` de rendición; el otro gana.
- Megaevolución: el que elige comprueba su Mega Aro y su interruptor (`pbCanMegaEvolve?`, `085:2049`); el otro solo comprueba que el Pokémon puede (`hasMega?`, no ha megaevolucionado). Para el índice local, `pbHasMegaRing` mira la mochila local (`085:687-694` daba siempre `true` al otro lado).
- La pantalla de equipo de la escena usa `party1order` aunque elija el índice 1 (`088:2651`): mientras elige el invitado se le da `party2order`.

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

## Mensajes

| Tipo | Nombre | Campos |
|---|---|---|
| 30 | `BATTLE_CHALLENGE` | id, formato (`singles`), reglas (`heal=1;items=0;mega=1`), nonce, versión del mod |
| 31 | `BATTLE_ACCEPT` | id, ok, nonce, motivo |
| 32 | `BATTLE_SEED` | id, semilla, hash del equipo del anfitrión, hash del equipo del invitado |
| 33 | `BATTLE_CHOICE` | id, seq, combatiente, tipo (1 movimiento, 2 cambio, 3 automático), a, b, c |
| 34 | `BATTLE_HASH` | id, turno, hash, hash de cada parte |
| 35 | `BATTLE_END` | id, motivo (terminado, rendición, desincronización, sin respuesta, cancelado, error), decisión, hash, texto |
| 36 | `BATTLE_TEAM` | blob (sin esquema, por `send_bulk`): id + equipo |

Todos caben de sobra en un frame del enlace (< 1.000 B); el equipo va troceado por la base común. Se registran con `Protocol.register` desde `battle.rb`.

## Pruebas

- `test/test_battle.rb` (Ruby 1.8.7): PRNG (secuencia, vector, firmas del `rand` del juego, `rand` suelto), mensajes, buzón y blob troceado de la base, equipo (copias, validación, **códec real** con `test/fake_game.rb`), hash (estable, parte que difiere, sin `object_id`), reto (aceptado, rechazado, caducado, cruzado, ocupado, equipo no válido, desconexión) y el **lockstep** con dos batallas falsas que imitan la API de Essentials, conectadas por `Session` reales y ejecutadas en dos hilos (solo en el test): mismo hash en cada turno y mismo final, otra semilla otro combate, megaevolución, cambio voluntario, Ida y Vuelta, elección retenida, desincronización detectada en los dos, rendición, tiempo límite (seguir y terminar), reconexión en pausa, conexión perdida y equipo real intacto.
- `test/test_battle_game.rb` + `test/battle_game_probe.rb` (subproceso con clases falsas del juego): reto recibido en el mapa → aceptar → equipos por `send_bulk` real → `BattleGame.run` contra un rival en otro hilo → mismos hashes, interruptores y variables restaurados (el 279 no corta), equipo intacto, PRNG desactivado; menú «Combatir» sin y con conexión, cancelar el reto y aviso de rechazo en el mapa.

## Prueba dentro del juego (pendiente)

No se ha probado todavía con el juego real. Para hacerlo en un solo PC sin tocar la partida de nadie:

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
- **Espejar la escena** (Fase 4): que el invitado se vea abajo sin cambiar la simulación (posiciones, cajas de datos y textos en la escena).
- Objetos de la mochila (Fase 4): `pbRegisterItem` con la mochila de cada uno y el efecto por la red.
- Dobles: el código de elecciones ya admite objetivo (`b`) y los índices 2/3, pero no se ha probado; falta el formato `doubles` en el reto.
- Tiempo límite del propio jugador: si el que tiene que elegir no elige, solo el otro puede terminar (no hay elección automática).
- Anti-trampas: cada juego valida las elecciones del otro contra su simulación y el equipo contra la lista blanca del códec, pero un cliente modificado podría mandar un equipo editado.
