# Combate link

> **Z v2.18/v2.19 y Añil v4.14.** En Añil el combate normal se adapta con
> `battle_anil.rb` a la API `Battle` de Essentials v21. El **modo aleatorio**
> genera en cada juego el equipo de su jugador (`team=random`) y lo manda como un
> equipo normal; en Z los dos equipos los deciden los dos juegos a la vez. Todo está
> probado con dos instancias en un mismo PC.
>
> **Espejo en v21.** `P2P::AnilMirror` (`battle_anil.rb`) sigue la misma idea que
> el de Z, descrito abajo. Estuvo apagado entre beta.6 y beta.8 por un supuesto
> cuelgue en la fase de ataque: en v21 los objetivos llegan en un Array, que
> también responde a `:index`, y el espejo lo tomaba por un combatiente. Los
> métodos con índice se reconocen por una tabla y por el nombre del parámetro
> (`idxBattler`, `side`...), para cubrir también los de los plugins del juego.
>
> **Sustitutos en v21.** El motor de Añil no llama a `pbSwitch` al final del
> turno, sino a `pbEORSwitch`, y omite los argumentos opcionales de
> `pbSwitchInBetween`. `battle_anil.rb` redefine los dos con el mismo orden que
> en Z: cada lado elige el suyo y entran en orden de índice.
>
> **Reglas de cada partida en v21.** Los interruptores, el tope de nivel, el Modo
> Random y el Nuzlocke de cada jugador se apagan mientras dura el combate
> (`BattleGame.sandbox`) y después vuelven a su valor: si no, el mismo turno daba
> resultados distintos en cada juego.
>
> **Azar en v21.** Los menús propios (`p2p_private_rng`) no gastan el PRNG
> compartido, y el azar interno de Ruby (`Array#sample`) se siembra con él
> (`BattleRng#seed_global`).

Combate individual entre dos jugadores conectados, con la escena y el motor de batalla del propio juego. Código: `src/p2p/battle.rb` (red, PRNG, hash y controlador; lógica pura) y `src/p2p/battle_engine.rb` (lo que cambia en `PokeBattle_Battle` y el arranque desde el mapa). Usa la base común (`src/p2p/pokemon_codec.rb` y `Session#send_message` / `send_bulk` / `take`, ver [`architecture.md`](architecture.md#2b-base-común-de-las-funciones-pokémon-por-la-red-y-blobs)).

Las referencias `NNN - Archivo.rb:línea` son de los scripts extraídos de Pokémon Z v2.18; `test/test_api_real.rb` (`COMBATE`) comprueba cada una contra los scripts reales con `P2P_GAME_SCRIPTS`.

## Flujo

1. Los dos están conectados (enlace directo o LAN). Uno elige **Combatir** en el menú Online → primero elige la regla (**Como están**, **Todos a nivel 50**, **Todos a nivel 100** o **Aleatorio**, ver «Modo aleatorio») → `BATTLE_CHALLENGE`.
2. Al otro, en el mapa (o en el menú, que se cierra), le sale «X te reta a un combate individual… ¿Aceptas?» (`Kernel.pbConfirmMessage`, `053 - Messages.rb:1022`), contando la regla de niveles si la hay. Rechazar → `BATTLE_ACCEPT ok=0` y el retador lo ve en pantalla.
3. Si acepta, cada lado manda su equipo como blob `BATTLE_TEAM` (36) por `Session#send_bulk`: `"PPTEAM1"` + número + cada Pokémon con `PokemonCodec.encode` (sin huevos, máximo 6). Al llegar se valida ya con `PokemonCodec.decode`.
4. Con los dos equipos, cada lado manda `BATTLE_SEED` con la semilla y el hash (FNV-1a) de cada equipo tal como lo tiene. Si no coinciden, se para.
5. Los dos abren la batalla con `pbNewBattleScene` + `pbBattleAnimation` + `pbSceneStandby` como `pbTrainerBattle` (`249 - Combate Inverso.rb:146-302`), sobre `P2PLinkBattle < PokeBattle_Battle`. El fondo es el Battleback del terreno de cada uno, como en un combate NPC (ver «Battleback»).
6. Al terminar se vuelve al mapa; el equipo, el dinero, la mochila, los interruptores y las variables quedan como estaban.

Tiempos: el reto caduca a los 60 s y el intercambio de equipos a los 45 s; cada elección del combate tiene un reloj visible de 2 minutos (ver «Temporizador y equipo del rival»); los plazos se paran mientras el enlace reconecta.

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
- **Volver atrás con B** mientras el turno no se haya enviado: en la lista de movimientos, B vuelve al menú de acción (el juego lo trae, `088:2402` devuelve -1); en la pantalla de equipo, B vuelve al menú de acción (cancancel); y en el menú de acción, B no confirma nada — el menú se vuelve a pedir (`pbCommandMenuEx` solo devuelve -1 con B en el índice 2 de dobles, `088:2398`, y el bucle del motor repite). Esa vuelta atrás es local, antes de confirmar; para cambiar una elección **ya confirmada** ver «Cancelar la elección».
- El lado remoto **no usa la IA**: espera la `BATTLE_CHOICE` de ese `seq` y combatiente.
- Después, en los dos juegos y en el mismo orden, se borra lo que dejó el menú y se registran las dos elecciones con las mismas llamadas (`pbRegisterMove`, `pbAutoChooseMove`, `pbRegisterSwitch`, `pbRegisterMegaEvolution`). Una elección remota que no vale aquí es una desincronización.
- Mochila y Ball: «No se pueden usar objetos de la mochila en un combate online». Huir = **rendirse** (con confirmación) → `BATTLE_END` de rendición; el otro gana.
- Megaevolución: el que elige comprueba su Mega Aro y su interruptor (`pbCanMegaEvolve?`, `085:2049`); el otro solo comprueba que el Pokémon puede (`hasMega?`, no ha megaevolucionado). Para el índice local, `pbHasMegaRing` mira la mochila local (`085:687-694` daba siempre `true` al otro lado). Volver atrás con B cancela también la mega pendiente.

### Cancelar la elección

En la fase de comandos se puede **cambiar la elección ya confirmada mientras el otro no ha elegido**: la ventana de espera dice «Esperando a X… (B: cambiar tu elección)» y B vuelve al menú de acción. Para que los dos juegos usen siempre la misma elección aunque los mensajes se crucen, **el anfitrión arbitra**:

- El anfitrión **no manda su elección al confirmarla**: la guarda y la manda cuando tiene la del invitado. Ese envío lleva `peer` = la revisión del invitado con la que se cierra el turno: **es el compromiso**. Desde ahí nadie puede cancelar.
- **Anfitrión cancela** (B mientras el invitado no ha elegido): vuelve al menú. No viaja nada, porque su elección aún no había salido.
- **Invitado cancela** (B mientras el anfitrión no ha elegido): manda `BATTLE_CANCEL` (ok 0) con la revisión de su elección. Si el anfitrión aún no se ha comprometido, la acepta (ok 1), descarta esa elección y el invitado vuelve al menú («cancelando tu elección…» mientras tanto). Las peticiones se atienden **antes** de mirar si ya está la elección del otro.
- **Si se cruzan** (el invitado pide cancelar justo cuando el anfitrión se compromete), gana el compromiso: el invitado recibe la elección del anfitrión con `peer` igual a su revisión y sigue con la elección que ya había mandado. El anfitrión ignora la petición, que llega tarde. En el log: «cancelar llegó tarde».
- Cada elección lleva su revisión (`rev`, sube en cada cambio). El anfitrión ignora una elección de una revisión ya cancelada, y el invitado comprueba que `peer` es su revisión actual (si no, es una desincronización).
- Solo en la fase de comandos y cuando eligen los dos. Si solo elige uno (el otro recarga Hiperrayo, etc.), o en los sustitutos tras debilitarse y los cambios a mitad de turno, todo sigue como antes, sin cancelar.
- Las elecciones cambiadas no tocan la simulación ni el hash: al final se registran, en los dos juegos y en el mismo orden, solo las del compromiso.

### Hash y desincronización

Al empezar cada fase de comandos cada lado calcula `BattleDigest` y lo manda (`BATTLE_HASH`): PRNG (estado y tiradas), clima, turno, efectos del campo y de cada lado, los 4 combatientes (especie, forma, PS, estado, características, cambios de nivel, efectos, movimientos y PP…) y los dos equipos. El volcado nunca usa `object_id` (en Ruby 1.8.7 todo objeto responde a `id`).

- Si llega un hash distinto: se dice el turno y **qué partes** difieren (`b0`, `campo`, `rng`…), en pantalla y en `P2P\p2p.log`, junto con el texto completo de esas partes del lado local (`DESYNC detalle local …`). Con el log de los dos jugadores se ve la diferencia exacta.
- Se manda `BATTLE_END` de desincronización y los dos paran: el combate no cuenta.
- Al terminar normal, `BATTLE_END` lleva la decisión canónica (1 gana el anfitrión, 2 el invitado, 5 empate) y el hash final; cada lado espera la del otro (hasta 15 s) y comprueba que coinciden.

### Esperas, tiempo límite y reconexión

Mientras espera al otro, la ventana de mensajes de la batalla dice «Esperando a X…»:

- Cada elección tiene un reloj de **2 minutos** (ver «Temporizador y equipo del rival»). Desde el minuto (quedan 60 s) la ventana añade la cuenta atrás («Esperando a X… (N s)»); si el reloj se acaba mientras esperas, se pregunta **Seguir esperando / Terminar el combate**. Seguir da otros 2 minutos; terminar manda `BATTLE_END` («sin respuesta») y el combate no cuenta.
- Si el enlace está **reconectando** (hasta 25 s, `docs/enlace-directo.md`), el combate queda en pausa («Reconectando con X…») y ese tiempo no cuenta. Al volver sigue donde estaba: el enlace no pierde ni duplica mensajes.
- Si la conexión se pierde del todo: «Se perdió la conexión con X. El combate no cuenta y tu equipo está como antes.»
- Rendición, desincronización o error del otro paran el combate en la siguiente espera.

### Temporizador y equipo del rival

Durante el combate se ven dos cosas más, en las dos pantallas y cada una desde su lado (`src/p2p/battle_hud.rb`, reloj en `P2P::TurnClock` de `battle.rb`). Son **solo presentación**: no cambian la simulación, el PRNG ni el hash, y no hay mensajes nuevos (mismo protocolo y misma `MOD_VERSION`).

**Cómo era el plazo antes.** Solo existía para quien esperaba y se contaba desde que **él** empezaba a esperar (`waited` en `p2p_wait_loop`): a los 60 s salía la cuenta atrás en el texto y a los 120 s la pregunta. Quien elegía no tenía reloj, y tampoco podía saber cuándo había empezado a esperar el otro: con el arbitraje de «Cancelar la elección» la elección del anfitrión ni siquiera sale hasta tener la del invitado. Con esa regla no hay una cuenta atrás que se pueda enseñar igual a los dos.

**Reloj por elección.** Ahora cada punto de decisión (fase de comandos, sustituto tras debilitarse, cambio a mitad de turno) tiene **un reloj de `TURN_LIMIT` = 120 s** que empieza con la elección y es el mismo para los dos:

- Corre mientras eliges (también dentro del menú de acción, la lista de movimientos, la pantalla de equipo, «Datos» y las confirmaciones) y mientras esperas al otro. Cancelar la elección y volver al menú **no** lo reinicia.
- Si se acaba mientras **esperas**, sale la pregunta de siempre (**Seguir esperando / Terminar el combate**); seguir da otra vuelta completa. Si se acaba mientras **eliges**, no pasa nada por sí solo: el reloj se queda en 0:00 parpadeando, porque el otro ya puede terminar el combate si está esperando. No hay movimiento automático ni derrota por tiempo.
- Diferencia con antes: la pregunta llega a los 120 s **desde que empezó la elección**, no desde que empezaste a esperar. Si tardas 100 s en elegir, te quedan 20 s de espera antes de que se te ofrezca terminar (antes, 120 s más). Cuando solo elige uno (sustituto, cambio a mitad de turno, el otro recarga) quien espera empieza a esperar al empezar la elección, así que para él no cambia nada.
- **Pausa:** mientras el enlace está reconectando el reloj no corre (gris, con «II»), ni para quien elige ni para quien espera.
- **A la par en los dos juegos:** en la fase de comandos el reloj no empieza hasta que llega el `BATTLE_HASH` del otro para ese turno (que ya se mandaba al empezar cada fase de comandos; `BattleLink#remote_turn_ready_at`), como mucho `TURN_SYNC_MAX` = 30 s. Así, si uno ve las animaciones y el otro no, el más rápido no gasta su tiempo esperando a que el otro llegue (mientras, su reloj se ve atenuado en 2:00). En los sustitutos y cambios a mitad de turno no hay señal: cada juego empieza al llegar, y la diferencia es lo que tarden en verse las animaciones (como antes).
- **Avisos:** desde `TURN_WARN` = 60 s (queda 1 minuto) el número va en **amarillo** y el texto de espera añade «(N s)»; en los últimos `TURN_CRITICAL` = 10 s, **rojo parpadeando**. Debajo, una barra con los colores de la de PS del juego.

Se ve **arriba a la derecha**, en una pastilla con el estilo del juego (pizarra del menú de pausa, fuente y sombra del sistema, colores de los PP), y aparece y se funde con cada elección: entre elecciones (animaciones, mensajes) no se ve. Va en un viewport propio por encima de la pantalla de equipo (z 100000) para que siga a la vista mientras eliges Pokémon.

**Pokémon que le quedan al rival.** Debajo de la caja de su Pokémon, a la izquierda, la **fila de Poké Balls del equipo rival que el juego enseña al empezar un combate contra un entrenador NPC**, igual y fija durante todo el combate: 6 huecos, con una Ball normal, con problema de estado o debilitada por cada Pokémon de su equipo y `ballempty` en los que faltan.

- Es el único recurso del juego para esto: los combates contra NPC usan la misma escena (`pbNewBattleScene` → `PokeBattle_Scene.new`, `099:469-470`, desde `pbTrainerBattle`, `114:374/386`), y ningún otro script de Z cambia esa fila (las reaperturas de `PokeBattle_Scene` en `191 - Transiciones.rb` son las transiciones VS de antes del combate). Comprobado en el juego con un combate NPC real (`tools/ingame_battle_test.rb`, `role=npc`): sus 6 huecos quedan en x 174, 142, 110, 78, 46 y 14, y 84, y la barra en (-192, 114); al sacar el primer Pokémon la fila desaparece y durante el combate no hay ningún contador.
- Se reutiliza en tiempo de ejecución, desde la carpeta del juego (nada del juego va en el repo): los gráficos `Graphics/Pictures/ballnormal`, `ballstatus`, `ballfainted` y `ballempty` (`088:1737-1764`) y la barra `battleLineup` sobre la que se apoyan (`088:1804-1812`; en Pokémon Z, una línea blanca translúcida); la regla de cada hueco (vacío si no hay Pokémon, debilitado si PS ≤ 0, con estado si `status > 0`, `088:1737-1746`); y su geometría desde `PokeBattle_SceneConstants` (`087:50-51` y `68-72`): primer hueco en x 174 (`FOEPARTYBALL1_X`), los demás cada 32 px hacia el borde (`FOEPARTYBALL_GAP`), la barra entrando desde el borde izquierdo hasta x 248 (`FOEPARTYBAR_X`) y 30 px por debajo de las Balls (`FOEPARTYBALL1_Y = FOEPARTYBAR_Y - 30`), z 41 como las Balls de la escena.
- **Única diferencia, el sitio:** en el juego la fila va en y 84, pero entonces la caja del rival aún no está en pantalla; durante el combate esa caja ocupa y 36-98 (`FOEBOX_Y` + los 62 px de `battleFoeBoxS`) y en y 72-88 tiene su insignia de estado y su barra de PS. La fila baja lo justo para quedar debajo de la caja: **14 px** (Balls en y 98, barra en y 128; se calcula con el alto real de la caja de la escena). No toca el temporizador (x ≥ 410).
- No se reutilizan los sprites ni el método de la escena: `partyAnimationUpdate` (`088:1712-1789`) es la animación de entrada de las dos filas a la vez, y la escena libera sus sprites (`partybarfoe`, `enemy0`-`enemy5`) en cuanto saca al primer Pokémon (`088:2186-2191`). El `drawLineup` de `191 - Transiciones.rb:3120` es código del Elite Battle System sin definición en Z.
- Si falta algún gráfico (otra versión del juego), se dibujan con `fill_rect` unas Balls, aros vacíos y una línea parecidos; no hay arte propio para esto.
- **No revela nada que el combate no enseñe:** el número de Pokémon ya lo enseña la fila de la entrada, y los estados y debilitados solo pueden cambiar en Pokémon que han salido. A diferencia del juego (que pone cada Pokémon en su hueco), las Balls van **ordenadas por estado** en los primeros huecos (bien, con estado, debilitados; el primero, hacia el centro) y los vacíos al final, para no decir qué hueco es cada Pokémon (Ilusión). Nunca se leen especie, nombre ni movimientos (`BattleHud.ball_states` solo devuelve `:ok`, `:status` o `:fainted`; `lineup_slots` añade `:empty`).
- Se leen al **empezar cada elección** y al terminar el combate, con las animaciones ya acabadas: no se adelantan a la barra de PS ni a la animación de debilitarse.
- «Rival» es siempre el otro jugador: el anfitrión ve el equipo del invitado y el invitado (espejado) el del anfitrión, los dos arriba en su pantalla (`LinkBattle#p2p_rival_party`, sobre la batalla canónica).
- Su sprite va en el hash de sprites de la escena (`p2p_rival_balls`), así que se funde y se oculta con ella (pantalla de equipo) y la escena lo libera al cerrar.

**Ciclo de vida.** El HUD se monta en la primera elección (con la escena ya en pantalla) y se refresca en **cada `Graphics.update`** como extensión del runtime (`BattleHud::Hook`), así que sigue vivo dentro de los menús del combate, que tienen su propio bucle. Se libera siempre al terminar la batalla (`LinkBattle#pbStartBattle`, también si se aborta por rendición, desincronización o desconexión) y, como red de seguridad, en el `ensure` de `BattleGame.run`. Sin clases gráficas, si no se puede montar o si falla al refrescar, se cierra, queda una línea en `P2P/p2p.log` («HUD combate: …») y el combate sigue igual sin él.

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
| 33 | `BATTLE_CHOICE` | id, seq, combatiente, tipo (1 movimiento, 2 cambio, 3 automático), a, b, c, revisión, peer (compromiso del anfitrión) |
| 34 | `BATTLE_HASH` | id, turno, hash, hash de cada parte |
| 35 | `BATTLE_END` | id, motivo (terminado, rendición, desincronización, sin respuesta, cancelado, error), decisión, hash, texto |
| 36 | `BATTLE_TEAM` | blob (sin esquema, por `send_bulk`): id + equipo |
| 37 | `BATTLE_CANCEL` | id, seq, combatiente, revisión, ok (0 el invitado pide cancelar, 1 el anfitrión lo acepta) |

Se registran con `Protocol.register` desde `battle.rb`.

## Modo aleatorio

Opción **Aleatorio** al retar: cada jugador combate con **6 Pokémon al azar, todos a nivel 50 y en su última evolución** (si la especie evoluciona). Fuera de eso puede salir cualquier especie del juego (legendarios y Fakemon incluidos), con objeto, naturaleza, EVs, habilidad y movimientos al azar, pero con sentido (ver abajo). **Los dos equipos los generan los dos juegos a la vez con la semilla del combate**: nadie elige ni repite tirada. Antes de empezar se enseñan los equipos. La partida de nadie cambia.

### Cómo usa el azar el juego (análisis)

| Dónde | Qué hace | Para el modo aleatorio |
|---|---|---|
| `248 - RandomMain.rb` (reto aleatorio de Z, interruptor **409**) | Con el interruptor encendido, `PokeBattle_Pokemon.new` cambia la especie por otra al azar (`:1010-1014`) y habilidades, tipos, movimientos y compatibilidad con MT salen de tablas al azar guardadas en `$PokemonGlobal` de cada partida (`:1052`, `:1154`). Filtra por BST, generación y medallas. | No sirve para equipos de combate (depende de la partida y de las medallas) y es **una fuente de desincronización**: con el 409 encendido, el mismo blob daría otra habilidad u otro tipo en cada juego. Ahora el 409 se fuerza a `false` en todo combate link (`FORCED_OFF_SWITCHES`) y mientras se genera el equipo aleatorio. |
| `158 - PBattle_OrgBattleGenerator.rb:318` `pbRandomPokemonFromRule` (Fábrica de Batalla de Essentials) | Especie al azar con preferencia por las de BST alto, naturaleza y EVs coherentes, objeto de una lista competitiva, 4 movimientos de los que puede aprender (`pbGetLegalMoves2`: nivel, MT y huevo, quitando los peores) y el Pokémon con `PBPokemon#createPokemon` (`156:193`, IVs 31). | **Es el generador que se reutiliza.** |
| `157 - PBattle_OrgBattleRules.rb:1425` `pbBattleFactoryRules` | Reglas de la Fábrica: sin Unown, cláusula de especie (`:574`) y de objeto (`:639`). | Se usan tal cual. |
| `253 - TorreBatalla.rb`, `187 - Wonder Trade.rb`, `241 - Generaentrenador.rb` | Equipos fijos elegidos con `shuffle`, especies por BST parecido, nivel según el equipo del jugador. | No encajan (listas fijas o dependen de la partida). |
| `085:264-270` `pbRandom` y el `rand` global (`207 - Menu Mejorado.rb:1102`) | El azar del combate. | Sin cambios: el combate link ya usa su PRNG propio (ver «PRNG»). |

### Cómo se generan los equipos (`src/p2p/random_team.rb`)

`P2P::RandomTeam.build_pair` genera **los dos equipos**, hueco a hueco: primero un Pokémon para el anfitrión y después uno para el invitado. Cada intento pide un Pokémon a `pbRandomPokemonFromRule` (reglas de `pbBattleFactoryRules(false, true)`, nivel abierto: con las de nivel 50 el generador descarta especies que no se pueden tener a ese nivel, `158:335`, y no saldrían Dragonite, Tyranitar ni Hydreigon, 55, ni Dragapult, 60). Sobre lo que da el generador:

1. **Filtro de especie:** última evolución (`pbGetEvolvedFormData` vacío, `127:71`), sin especie repetida en el equipo, **como mucho 1 legendario** por equipo y, para el invitado, **estadísticas base a ±50** de las del Pokémon del anfitrión en ese hueco (±100 tras 30 intentos, sin límite tras 70). Legendario = `NonlegendaryRestriction` del juego (`158:218`: grupo huevo Desconocido y sin género) o Desconocido con BST ≥ 570 (Latios, Landorus…; las crías también son Desconocido, pero no son últimas evoluciones).
2. **Forma** (punto 7): las especies de `RandomizedChallenge::POKEMON_WITH_FORMS` (`248:362`: regionales, Deoxys, Kyurem…) y Wormadam/Vivillon, cuya forma el juego decide por el mapa o el jugador (`124:325`, `:1711`), sacan forma al azar. Antes de los movimientos, para que el ataque de su tipo use los tipos de la forma.
3. **Movimientos** (punto 1, `moveset_ok?`): al menos 2 ataques, uno de su tipo; nada inútil (`JUNK_MOVES`: Salpicadura, Gruñido, Látigo, Malicioso, Foco Energía, movimientos de dobles…) ni ataques de relleno (potencia < 50 sin efecto ni prioridad: Placaje, Arañazo…; Ataque Rápido sí vale); y sin dos ataques del mismo tipo y categoría. Si el set del generador no pasa, se rehace con su lista legal (`pbGetLegalMoves2`, `158:72`): un ataque de su tipo (≥ 60 si hay), 2-3 ataques que no se repitan y el resto de lo que quede. Si tampoco sale, se descarta la especie (tras 120 intentos en el hueco basta con un ataque). Especies sin ningún ataque (Ditto) se quedan como están.
4. **Habilidad** (punto 3): al azar entre todas las suyas, **oculta incluida** (`getAbilityList` / `setAbility`, `123:277/267`), sin Ausente, Inicio Lento, Flaqueza, Zoquete, Rezagado ni Normalidad si tiene otra.
5. **Megapiedra** (punto 7): si la especie está en `RandomizedChallenge::POKEMON_MEGA_STONES` (`248:222`) y el equipo aún no tiene mega, lleva la piedra 2 de cada 3 veces (Charizard X o Y al azar). **Como mucho 1 mega por equipo.** En el combate aleatorio se puede megaevolucionar sin Mega Aro (`pbHasMegaRing` y el interruptor «sin megas», `NO_MEGA_EVOLUTION`, `001:309`).
6. **Objeto** (punto 2, `item_fits?`): Elección y Chaleco Asalto solo con 4 ataques (Cinta o Gafas según la categoría, y se intercambian si no cuadran), Pañuelo Seda con un ataque Normal, Cinta Experto con ataques de dos tipos, Llamasfera/Toxisfera con Agallas, Pies Rápidos, Escama Especial, Ímpetu Ardiente/Tóxico, Antídoto o Muro Mágico (o Imagen, Psicocambio o Lanzamiento), Roca Calor/Lluvia/Lisa/Helada con su clima, Refleluz con Reflejo o Pantalla de Luz, Lodo Negro solo en tipo Veneno. Si no encaja o está repetido, uno de reserva (`FALLBACK_ITEMS`) que encaje.
7. `finish` (EVs ≤ 252, nivel 50, `calcStats`, curado) y `normalize` (ver punto 4).

Lo normal son 20-60 intentos para los dos equipos (0,6-1,4 s en el juego real). A los 200 intentos en un hueco (o 1.500 en total) se abandona con un error claro y el combate no empieza. Una especie que lanza un error al crearse cuenta como intento descartado. Mientras genera, el interruptor 409 del reto aleatorio de Z se apaga.

**Ojo con `Array#+`:** dentro de Pokémon Z, `a + [x]` **modifica `a`** y devuelve el mismo objeto (comprobado en el juego real; `String#+` no). `random_team.rb` no suma arrays: `dup`/`push`/`concat`.

### Los dos juegos generan lo mismo (punto 4)

- **Semilla:** la de los equipos sale de la del combate (`BattleLink.team_seed`: FNV de `"equipos:<semilla>"`), que sale de los dos nonces. Nadie la elige solo.
- **PRNG:** `build_pair` usa un `P2P::BattleRng` con esa semilla y, mientras genera, el `rand` del juego (`Object#rand`, que `207 - Menu Mejorado.rb:1104` redefine) sale de ese PRNG (`RandomTeam.with_rng`, un alias que solo actúa mientras hay PRNG activo). Así el generador del juego, la creación del Pokémon (personalID, IVs) y las formas al azar al crear (Basculin, Gourgeist) tiran los mismos números en los dos juegos. La ventana de progreso (`Graphics.update`) va **fuera** del PRNG: los fotogramas de cada PC no lo mueven.
- **Lo que dependía del PC** se fija en `normalize`: hora (`@timeReceived`), mapa y modo de obtención, y el dueño (nombre e ID de entrenador de cada jugador, del saludo). El generador se llama sin entrenador. Las formas que cambian con el mapa o la hora (Giratina, Shaymin, Hoopa: `124:713/750/1820`) se congelan con `@forcedform`, y las que se deciden al crear por el mapa o el jugador salen de la lista con el PRNG.
- **Comprobación:** cada juego codifica los dos equipos y manda el hash de cada uno en `BATTLE_SEED`, como en un combate normal. Si no coinciden: «Los equipos aleatorios no salieron iguales en los dos juegos» y el log de cada uno lleva los equipos generados.
- Probado en el juego real: la misma semilla da los mismos bytes con otro entrenador, otro `secretID` y el 409 encendido, y en dos ejecuciones distintas del juego (mismo hash).

### Por la red

- El reto lleva `heal=1;items=0;mega=1;level=50;team=random`. `parse_rules` solo acepta `team=random` con `level=50`.
- Retar no genera nada. Quien recibe ve «X te reta a un combate aleatorio… Los equipos los deciden los dos juegos a la vez». Al aceptar (`BATTLE_ACCEPT` con su nonce), **los dos pasan a `:generating`**: el que acepta genera desde el aviso; el que retó, desde el mapa (el menú Online se cierra solo). Ventana «Generando los equipos aleatorios… (n/12)».
- `provide_random_teams!` deja los dos blobs y pasa a `:exchanging`; el `BATTLE_SEED` del otro se guarda aunque llegue mientras aún generamos. **No viaja ningún equipo** (`BATTLE_TEAM` se ignora en modo aleatorio) y nunca se usa el equipo de la partida.
- Si un juego no puede generar, manda `BATTLE_END` y el otro lo ve. Generar tiene el mismo plazo que el intercambio (45 s) y se puede cancelar.
- **Pantalla de equipos** (punto 5, `BattleGame.team_preview`): antes de la animación de entrada, tu equipo con icono, objeto, movimientos y la mega marcada, y el del rival con icono y nombre. C para empezar (o sola a los 30 s). Sin las clases gráficas del juego, un mensaje con los nombres.
- Desde ahí es un combate normal: lockstep, hashes y `level=50` aplicado a las copias.
- Al leer la forma de un Pokémon el juego llama a `pbSeenForm` (`124:8`), que apunta la forma como vista en la Pokédex del jugador. Pasa igual con cualquier equipo del combate link; solo afecta a las formas vistas.

## Pruebas

- `test/test_battle.rb` (Ruby 1.8.7): PRNG (secuencia, vector, firmas del `rand` del juego, `rand` suelto), mensajes, buzón y blob troceado de la base, equipo (copias, validación, **códec real** con `test/fake_game.rb`), hash (estable, parte que difiere, sin `object_id`), reto (aceptado, rechazado, caducado, cruzado, ocupado, equipo no válido, desconexión; **reglas con nivel**: lectura, viaje por la red, rechazo de reglas raras, ajuste solo de las copias) y el **lockstep** con dos batallas falsas que imitan la API de Essentials, conectadas por `Session` reales y ejecutadas en dos hilos (solo en el test): mismo hash en cada turno y mismo final, otra semilla otro combate, megaevolución, cambio voluntario, Ida y Vuelta, elección retenida, desincronización detectada en los dos, rendición, tiempo límite (seguir y terminar), reconexión en pausa, conexión perdida y equipo real intacto.
- **Espejo de la escena (Fase 4)** en `TestSceneMirror` y en el lockstep: mapa de índices (involución), la `View` del invitado (abajo su equipo y su entrenador, arriba el anfitrión; `pbParty`, mega y cambio sobre su índice real; delegación), el `Proxy` (índices espejados a la escena, combatientes envueltos en `pbDamageAnimation`/`pbChangePokemon`/`pbAnimation`, objetivo traducido de vuelta, anfitrión sin espejo), `pbThis` en perspectiva («rival» del anfitrión, propio pelado, aliado; y sin espejo los textos de siempre), y un lockstep completo con el invitado espejado: mismos hashes, mismos eventos y misma decisión.
- **Cancelar con B**: del movimiento al menú de acción, del menú de acción nada confirmado y de la pantalla de equipo al menú de acción — en los tres casos se pide otra vez el menú y se manda **una sola** `BATTLE_CHOICE` por turno, la de la elección final.
- **Todos al mismo nivel**: lockstep con equipos de niveles distintos ajustados a 50 en los dos lados, mismos hashes, copias ajustadas y equipos reales intactos.
- **Temporizador y Poké Balls del rival** (`test/test_battle_hud.rb`): `TurnClock` (2:00 el primer segundo, aviso, rojo, 0:00, pausa, esperar a que el otro llegue al turno y empezar igualmente a los 30 s, «Seguir esperando», reloj que no va hacia atrás), la llegada del `BATTLE_HASH` del otro, el plazo desde el principio de la elección (100 s eligiendo → 20 s de espera), el reloj que empieza al llegar el otro al turno, cancelar sin reiniciar el reloj, el rival de cada lado (también espejado), Balls ordenadas y sin datos del Pokémon, la geometría de la alineación del juego y que el hash y el PRNG no cambian. Con clases gráficas falsas en un subproceso (`test/hud_fake_game.rb`, clases en `test/fake_gfx.rb`): montaje en la primera elección y en el hash de sprites de la escena, fases del temporizador, pausa, atenuado, Balls al empezar cada elección, gráficos del juego y respaldo dibujado, liberación en todos los caminos (escena primero o HUD primero), fallos al refrescar o al montar sin parar el combate, y un combate completo con el HUD en el invitado espejado y los mismos hashes en los dos.
- `test/test_battle_game.rb` + `test/battle_game_probe.rb` (subproceso con clases falsas del juego): reto recibido en el mapa → aceptar → equipos por `send_bulk` real → `BattleGame.run` contra un rival en otro hilo → mismos hashes, interruptores y variables restaurados (el 279 no corta), equipo intacto, PRNG desactivado; **Battleback**: la escena recibe el entorno local (`pbGetEnvironment`) y la simulación sigue en `None`; menú «Combatir» con **elección de niveles por nombre**, el nivel viaja y el remoto lo ve en su aviso; cancelar el reto y aviso de rechazo en el mapa.

- **Modo aleatorio** (`test/test_random_team.rb`, datos falsos en `test/fake_random.rb`): filtro de movimientos (inútiles, relleno, ataque de su tipo, redundancia, relajado) y set rehecho con la lista legal; objetos coherentes (Elección, Cinta↔Gafas, esferas, Pañuelo Seda, Roca Calor, Lodo Negro, repetidos); habilidad (oculta a veces, sin Ausente salvo que sea la única); como mucho 1 legendario y 1 mega; huecos emparejados por estadísticas base; megapiedras y formas (y congeladas); misma semilla mismos equipos, otra semilla otros, el `rand` del juego desviado y restaurado, el tick fuera del PRNG, dueños de cada lado; interruptor 409; y por la red: los dos generan lo mismo sin mandar equipos, equipos distintos paran el combate, `BATTLE_SEED` adelantado, fallo al generar, plazo y cancelación, volver a un reto normal y un lockstep completo. En `battle_game_probe.rb`, con las funciones del juego simuladas: menú «Aleatorio», reto aleatorio aceptado en el mapa con los dos juegos generando, mismos equipos en los dos, pantalla de equipos, megas sin Mega Aro, combate completo y 409 apagado al generar y en combate.
- **Dentro del juego real** (`tools/ingame_random_test.rb`, solo pruebas): genera parejas de equipos con el generador de verdad y comprueba que la misma semilla da los mismos bytes con otro entrenador y el 409 encendido, valida cada equipo (últimas evoluciones, nivel 50, movimientos y objetos coherentes, 1 legendario y 1 mega como mucho, `PokemonCodec.check`) y enseña la pantalla de equipos. Resultado del 1-dic-2026: 4 parejas correctas, ningún set relajado, 0,6-1,4 s por pareja, mismo hash en dos ejecuciones.

## Prueba dentro del juego

Probado con dos copias del juego conectadas por LAN. Para repetirlo en un solo PC sin tocar la partida de nadie:

1. Copia la carpeta del juego dos veces (por ejemplo `analysis\combattest_a` y `combattest_b`), instala el kit en las dos y cambia `Title=` en `Game.ini` de cada copia (por ejemplo `Pokemon Z CombateA` / `CombateB`): así cada una guarda en `Saved Games\<Title>` y no toca `Saved Games\Pokemon Z`.
2. Copia una partida de prueba como `Game.rxdata` en esas dos carpetas de `Saved Games`.
3. Abre los dos `Game.exe`. En uno, Centro Pokémon → recepcionista → Online → **Crear sala LAN**; en el otro, **Unirse por IP:puerto** con `127.0.0.1:45690` (o por código).
4. En uno, **Combatir**; en el otro, aceptar. Jugad varios turnos (movimientos, un cambio, un debilitado con sustituto, una megaevolución si hay Mega Aro) y terminad o rendíos.
5. En los dos `P2P\p2p.log` deben salir las mismas líneas `P2P Combate turno N: hash XXXXXXXX` para cada turno, `combate … listo: semilla …` igual en los dos, y ninguna `DESYNC`. Al final, `fin local: decision D, hash H` igual en los dos.
6. Comprueba que el equipo de cada copia está igual que antes (PS, PP, estado, objetos) y que se vuelve al mapa.

Para probar la pausa: durante un turno, corta la red de un lado unos segundos (por código, no por LAN) y mira que sale «Reconectando con …» y que el combate sigue.

**Temporizador y Poké Balls del rival** (`tools/ingame_battle_test.rb`, solo pruebas; instrucciones en su cabecera): con las mismas dos copias, `"preloadScript": ["P2P/p2p_preload.rb", "ingame_battle_test.rb"]` y un `battle_test.cfg` en cada una (`role=host` / `role=guest`), conectan por LAN, el anfitrión reta a nivel 50 y un bot juega 6 turnos con la escena real: elegir despacio, abrir la pantalla de equipo y volver, plazo corto de 30 s para ver aviso, rojo y final (con «Seguir esperando» en el invitado), una pausa simulada (`BattleLink#connection` devuelve `:paused`; el enlace LAN real no reconecta) y rendición. Hace capturas al ver cada fase del reloj y cada cambio de las Balls, y al final comprueba que el HUD se liberó. El turno 2 envenena a los dos combatientes en los dos juegos a la vez, solo para ver una Ball con estado.

Con `role=npc` (sin conexión) lanza un combate contra un entrenador NPC del juego (`pbTrainerBattle`), captura su fila de Poké Balls de entrada y registra dónde quedan sus sprites, para compararla con la del HUD; también se captura la fila de entrada de cada combate online.

Resultado del 2-dic-2026 (tres pasadas online y una NPC): mismos hashes en los 6 turnos y ninguna `DESYNC`; reloj a la par en los dos (2:00 al empezar, aviso, rojo con «(8 s)», 0:00 con la pregunta, gris con «II» en la pausa), visible en el menú de acción y sobre la pantalla de equipo; la fila del rival igual que la del combate NPC (6 huecos, vacíos incluidos, misma barra y separación; la del NPC en y 84 y la del HUD en y 98), en cada lado y también con estado y debilitado; el HUD se libera al acabar y el mapa queda limpio. Las capturas de `Graphics.snap_to_bitmap` salen en BMP aunque se llamen `.png`.

## Riesgos y siguientes pasos

- **Fuentes de desync conocidas:**
  - Código del juego que lea datos de la partida de cada uno dentro de la lógica: revisado `085`, `081`-`084`, `096` y los scripts que tocan la batalla (`203`, `219`, `224`, `231`, `233`, `249`, `252`); lo encontrado está neutralizado arriba. Un script que se haya pasado por alto daría un desync **detectado** (no silencioso).
  - Formas que dependen de la fecha (`getForm` por estación) si los dos PCs están en meses distintos (zonas horarias en el cambio de mes).
  - Iterar un `Hash` con claves `Symbol` en Ruby 1.8.7 (el orden depende del orden de creación de los símbolos en cada proceso). No se ha visto en la lógica de batalla.
  - Que los dos no tengan exactamente la misma instalación (scripts o PBS distintos). El saludo ya compara la versión y el hash de datos.
- **Espejo de la escena:** cubre lo que la escena ve y le piden a través de `@battle` y de los índices. Si algún método interno de la escena llegara a tocar el combate real por otro camino (no se ha visto en `088`), se vería como un detalle visual fuera de sitio, nunca como desync. En Añil lo hace `P2P::AnilMirror` (aviso al principio de este documento).
- Objetos de la mochila (Fase 4): `pbRegisterItem` con la mochila de cada uno y el efecto por la red.
- Dobles: el código de elecciones ya admite objetivo (`b`) y los índices 2/3, el espejo los cubre (0↔1, 2↔3), pero no se ha probado; falta el formato `doubles` en el reto.
- Tiempo límite del propio jugador: si el que tiene que elegir no elige, solo el otro puede terminar (no hay elección automática). El temporizador lo hace visible, pero no lo castiga. Propuesta sin implementar: al acabarse el reloj, que quien no ha elegido haga un movimiento automático y determinista (el primero con PP, o Forcejeo), elegido en su juego y mandado como una `BATTLE_CHOICE` normal (no hace falta cambiar el protocolo); y, si se repite, derrota por tiempo (cambio de reglas: `BATTLE_END` con otro motivo y probablemente `MOD_VERSION` nueva).
- Temporizador en sustitutos y cambios a mitad de turno: no hay señal de que el otro haya llegado, así que cada reloj empieza en su juego y puede ir unos segundos por delante o por detrás según las animaciones de cada uno (como pasaba con el plazo de antes).
- Anti-trampas: cada juego valida las elecciones del otro contra su simulación y el equipo contra la lista blanca del códec, pero un cliente modificado podría mandar un equipo editado.
