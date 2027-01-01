# Registro de cambios

Las versiones con sufijo `-beta` son de prueba. Formato inspirado en [Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/).

## [0.7.0-beta.1] - 2027-01-01

Beta de prueba. No conecta con 0.6.0 ni con versiones anteriores: los dos
jugadores tienen que tener la misma versión.

### Añadido
- **10 juegos nuevos compatibles:** Pokémon Ópalo, Unbreakable Ties, Awakening
  HD, Panteón, Reminiscencia, Ilíada, Consonancia, Compact, Atlas y Azabache.
  El instalador los detecta, comprueba sus scripts (también cuando están en
  `Data/Scripts` o `Data/export`), elige el ejecutable correcto (`Gamemkxp.exe`,
  `Reminiscencia.exe`) y les instala el mismo kit.
- **Mod genérico para Essentials clásica, v19 y v21:** identidad canónica por
  familia en el handshake, normalización de tildes, codec de Pokémon,
  intercambio y combate adaptados. En los juegos nuevos el menú Online se abre
  con **F7**; Z conserva la recepcionista.
- **Adaptador v19:** alias de clases para reutilizar `battle_anil.rb`, Mega Aro
  del invitado sin heredar el del rival y metadatos del entrenador rival.
- **CI en GitHub Actions:** tests del mod y del instalador en cada cambio.

### Corregido
- **La aplicación decía que Añil no tenía combates ni modo aleatorio.** Los tiene
  desde la 0.6.0.
- **Atlas:** la transición VS usaba `SE_EXTRA_PATH` sin definirlo y rompía el
  inicio del combate online.
- **Handshake:** el hash de datos incluye el contenido de los scripts cuando
  `Scripts.rxdata` es un cargador pequeño; dos releases distintos de Atlas,
  Reminiscencia o Unbreakable Ties ya no pueden conectar entre sí.
- **Copias con `Title=` personalizado:** conservan la versión base y el
  comportamiento de Z/Añil.
- **Ruby 1.8.7:** `family` y el plegado de mayúsculas UTF-8 funcionan igual que
  en el instalador.

### Quitado
- **Kit antiguo de `.bat`** (`dist/`, `tools/build_release.ps1`) y la segunda copia
  del mod en `desktop/payloads/`. El instalador incrusta `src/` directamente y es
  el mismo para todos los juegos. La guía para jugadores pasa a
  [`docs/jugadores.md`](docs/jugadores.md).

### Pruebas
- **445 tests del mod y 55 del instalador en verde.**
- Los 10 juegos nuevos: intercambio y combate completos entre dos instancias en
  un mismo PC, con los hashes del combate coincidiendo en cada turno; las 12
  instalaciones quedan `Ready` y verificadas.

## [0.6.0] - 2026-12-24

Primera versión sin «beta». No conecta con ninguna beta anterior: los dos
jugadores tienen que tener la 0.6.0.

### Corregido
- **Conexión rechazada sin explicación:** con versiones distintas, el jugador de
  la versión antigua (hasta beta.8) solo veía «el otro jugador cerró el enlace».
  Ahora quien rechaza espera a que el otro lea el motivo antes de cerrar, y los
  dos ven quién tiene que actualizar, sea anfitrión o invitado.

### Cambiado
- El mensaje dice «pulsa Actualizar», que sirve también para las versiones que
  no tienen «Actualizar todo».

### Pruebas
- **451 tests del mod y 54 del instalador en verde.**
- Dentro de los dos juegos, con dos copias en un mismo PC: conexión por códigos y
  STUN real entre dos 0.6.0, y rechazo con motivo entre 0.6.0 y beta.7.

## [0.5.0-beta.11] - 2026-12-24

No conecta con 0.5.0-beta.10 ni anteriores: los dos jugadores tienen que
actualizar.

### Añadido
- **Actualizar todo:** un solo botón en Inicio y en Ajustes descarga PokePeer, lo
  reinicia y actualiza los juegos que ya lo tenían instalado. Si un juego está
  abierto, espera a que se cierre. Nada se instala sin pulsarlo.

### Cambiado
- **Buscar actualizaciones sin el límite de GitHub:** si su API no responde (60
  consultas por hora y conexión), se usa la página pública de la última versión y
  su `.sha256`. El paquete se sigue comprobando antes de instalarlo.
- **Versiones distintas al conectar:** el mensaje del juego dice primero quién
  tiene que actualizar y cómo, y después la versión de cada uno.
- Si la descarga falla, el aviso de Inicio dice por qué y permite reintentar.

### Pruebas
- **448 tests del mod y 54 del instalador en verde.**

## [0.5.0-beta.10] - 2026-12-24

No conecta con 0.5.0-beta.9 ni anteriores: los dos jugadores tienen que
actualizar.

### Corregido
- **Intercambio, Pokémon duplicado:** si se cortaba la conexión en el momento de
  cerrar un intercambio, el Pokémon que quedaba pendiente se podía ofrecer otra
  vez antes de resolverlo. Ahora no se puede ofrecer hasta que se resuelva, y al
  abrir Intercambiar primero se termina lo pendiente con ese jugador.
- **Conexión por código, espera larga:** mientras el anfitrión esperaba el código
  de vuelta, el router podía olvidar el puerto de su código y la conexión
  fallaba. Ahora lo mantiene abierto.
- El invitado espera 10 minutos (antes 3) a que su amigo pegue el código. Mientras
  tanto lo dice, y si se rinde ya no culpa siempre al router.

### Cambiado
- Los paquetes se generan con `desktop/release.sh`: Linux y Windows en paralelo y
  un ZIP algo más pequeño.

### Pruebas
- **447 tests en verde** (5 nuevos).
- Nuevo `tools/nat_lab.rb`: dos redes con NAT real de Linux, nueve escenarios
  (casa con casa, CG-NAT, pérdida de paquetes, cortes, reinicio del router...).
- Intercambio completo de Pokémon Z dentro del juego, también con un corte a mitad.

## [0.5.0-beta.9] - 2026-12-24

No es compatible con 0.5.0-beta.8: cambian el hash de cada turno y el formato de
los Pokémon de Añil. Los dos jugadores tienen que actualizar.

### Corregido

**Conexión**
- **Versiones distintas de PokePeer:** el saludo no comparaba la versión del mod
  y dejaba conectar, por ejemplo, una beta.1 con una beta.8. Ahora se rechaza y
  los dos ven qué versión tiene cada uno.
- **Motivo del rechazo en la conexión por código:** el invitado veía «el otro
  jugador cerró el enlace» en vez del motivo. Lo que llega justo antes del cierre
  ya no se pierde.
- **Menú Online:** por LAN/IP decía «Conexión directa y cifrada», y no lo es.
  Ahora dice «LAN/IP: conexión sin cifrar». En Añil el otro jugador salía como
  una silueta y ahora sale con su personaje.

**Intercambio en Añil**
- **No funcionaba:** al revisar la oferta fallaba con `undefined method 'to_i'
  for :SHADOWBALL:Symbol`.
- **Datos que se perdían al cambiar de partida:** menta, chapas, habilidad
  oculta o forzada, súper variocolor, forma fijada, cintas, marcas, concursos,
  contadores de evolución y otros. Ahora viajan todos.
- **Modo Random, Nuzlocke y tope de nivel:** las reglas de una partida ya no
  cambian el Pokémon que se manda o se recibe. Si el Pokémon supera el tope de
  nivel del otro, se rechaza con el motivo, porque perdería niveles al recibirlo.
  Tampoco se puede ofrecer uno caído en el Nuzlocke ni uno que el juego no deje
  intercambiar.
- **Partida sin guardar nunca:** avisa de que hay que guardarla antes.
- Si el otro cancela, o su Pokémon no vale, mientras eliges el tuyo, ahora ves el
  motivo (también en Z).

**Combate en Añil**
- **Desincronizaciones:** los menús propios, el objetivo automático, Dado Trucado
  y los `Array#sample` del motor gastaban o esquivaban el azar compartido.
- **«Todos a nivel 50/100»** cambiaba el nivel pero no las estadísticas.
- **Megaevolución:** el invitado no podía megaevolucionar.
- **Forcejeo:** sin PP en ningún movimiento, la elección no era válida.
- **Reglas de cada partida:** los interruptores, el tope de nivel, el Modo Random
  y el Nuzlocke ya no influyen en el combate, y perder no gasta vidas.
- **Modo aleatorio:** solo quien retaba llevaba equipo al azar, y ese equipo podía
  colarse en el siguiente combate normal. Ahora lo llevan los dos y solo en ese
  combate.
- **El hash de cada turno** no miraba varios datos propios de v21 (tipos,
  habilidad, objeto, clima, terreno, efectos de posición), así que una
  desincronización podía pasar desapercibida.
- **Pantalla del invitado:** veía el combate desde el lado del anfitrión, con su
  propio Pokémon arriba y llamado «rival». Vuelve el espejo apagado en beta.6: lo
  suyo sale abajo y de espaldas, y los textos hablan desde su lado. Lo que parecía
  un cuelgue era un error al recibir la lista de objetivos de cada ataque.
- El rival sale con su tipo de entrenador.

### Pruebas
- **442 tests en verde** (22 nuevos).
- Prueba real con dos `Game.exe` de Añil en un mismo PC, por LAN y con Wine:
  combates con partidas muy distintas (9 medallas y Nuzlocke contra ninguna) y
  megaevolución, Forcejeo, modo aleatorio, rendición, caída a mitad de combate,
  intercambio completo con evolución, rechazo por tope de nivel y menú Online.
- En Pokémon Z, varios turnos de un combate entre dos instancias, con hashes
  iguales.
- Sin probar: dos PCs en redes distintas y el intercambio de Z dentro del juego.

## [0.5.0-beta.8] - 2026-12-24

### Corregido
- **Combate en Añil, sustitutos:** cuando se debilitaba un Pokémon y quedaban
  más en el equipo, los dos juegos se paraban con un `ArgumentError`. El motor
  v21 pide el sustituto con `pbEORSwitch` y llama a `pbSwitchInBetween` con
  menos argumentos que el de Z. Ahora cada jugador elige el suyo, también con
  dos debilitados a la vez y con movimientos como Ida y Vuelta.
- **Combate en Añil, fondo:** la escena salía con el fondo negro. Ahora usa el
  del mapa donde está cada jugador (o el de agua si va surfeando) y, si el mapa
  no tiene, uno de interior.
- **Menú Online:** la barra de abajo se quedaba en «esperando jugador» o
  «saludando al otro jugador...» aunque ya estuvieras conectado. Ahora esos
  avisos desaparecen al conectar.

### Pruebas
- **420 tests en verde** (4 nuevos).
- Prueba real con dos `Game.exe` de Añil en un mismo PC, por LAN y con Wine:
  combate 3 contra 3 de principio a fin, con cuatro cambios (uno por Ida y
  Vuelta), hashes iguales en todos los turnos y el mismo resultado; fondo
  visible en los dos juegos y aviso del menú borrado al conectar.
- Las builds de Windows y Linux se compilan ahora desde un contenedor de Ubuntu
  22.04; la de Windows es una compilación cruzada con MinGW.

## [0.5.0-beta.7] - 2026-12-04

### Añadido
- **PokePeer para Windows x64 y Linux x64**: instalador con ventana que busca
  los juegos, instala, actualiza, repara o quita el mod y abre el juego. En
  Linux el juego de Windows se abre con Wine (`POKEPEER_WINE`).
- Es la **única descarga publicada**: el kit de dos `.bat` deja de distribuirse.

### Corregido
- **Instalar y desinstalar:** lee la clave activa `preloadScript` de `mkxp.json`
  ignorando comentarios, comprueba que `Game.exe` esté cerrado y conserva los
  cambios del usuario al quitar PokePeer.
- **Documentación:** versiones soportadas (Z v2.18/v2.19, Añil v4.14 con
  `GAME_VERSION 4.1.1`), estado del combate en Añil, redacción de la reconexión
  y enlaces rotos del índice de `docs/`.
- **Preload:** cerrada la comparación A/B; nunca se activa el `preload.rb`
  dormido del juego.
- **Licencia:** el código propio pasa a **MIT** (ver `LICENSE`); juegos, assets y
  arte de terceros quedan excluidos.

### Pruebas
- **416 tests en verde** y builds de **Windows y Linux** compiladas; las dos
  responden `--version` con `PokePeer 0.5.0-beta.7`.
- Prueba real del instalador con `Game.exe` cerrado, kit completo, entrada solo
  comentada, desinstalación conservando cambios y aborto con el juego abierto.

## [0.5.0-beta.6] - 2026-12-02

### Corregido
- **Red real en Añil:** `core_anil.rb` usa `socket.so` de Ruby 3.3 para TCP/UDP. Los sockets de Win32API de 32 bits fallaban en Anil x64 (`connect` devolvía error 0).
- **Códec v21 real:** el blob guarda IDs de objeto, habilidad y naturaleza (no `to_s` de objetos `GameData`), usa los stats `:SPECIAL_ATTACK`/`:SPECIAL_DEFENSE`, fuerza binario en las cadenas y no deja que el Modo Random cambie lo recibido.
- **Combate v21:** `super()` sin argumentos en `pbStartBattle` y guarda para `@battlers[2]/[3]` nil en `pbCanShowCommands?`.

### Cambiado
- El espejo de escena del invitado en Añil queda **desactivado temporalmente**: en la prueba real de dos instancias la fase de ataque se quedaba esperando con el Proxy. Sin espejo el combate avanza y los hashes coinciden. Se corregirá antes de activarlo.

### Pruebas
- 407 tests en verde. Prueba real con dos `Game.exe` de Anil por LAN: conexión, intercambio de equipos, turnos 0-2 y hashes iguales; el espejo se probó y se desactivó por el cuelgue.

## [0.5.0-beta.5] - 2026-12-02

### Añadido
- **Modo aleatorio en Pokémon Añil:** `random_anil.rb` usa el generador de equipos del propio juego (`RandomTeamGenerator` del plugin Cable Club) para preparar 6 Pokémon a nivel 50 y los manda por el intercambio normal de equipos. En Z se mantiene el lockstep de equipos decididos por los dos juegos.

### Pruebas
- 407 tests en verde y los probes de intercambio/combate de Anil, incluido el equipo aleatorio local.

## [0.5.0-beta.4] - 2026-12-02

### Añadido
- **Espejo de escena para el invitado en Añil:** `SceneMirror` traduce índices de `pbCommandMenu`, `pbFightMenu`, `pbPartyScreen`, envío de Pokémon, cambio de sprite y datos de la pantalla de comandos, y `BattlerPerspective` adapta los textos. La simulación y el hash siguen siendo canónicos.

### Pruebas
- 407 tests en verde, incluido el mapeo de índices del espejo v21.

## [0.5.0-beta.3] - 2026-12-02

### Corregido
- El entrenador del combate en Añil usa un `trainer_type` válido de la partida local, no un `:PLAYER` inventado.
- El códec v21 desactiva el Modo Random mientras codifica o decodifica: el Pokémon recibido conserva la especie, habilidad y tipo del blob y no los vuelve a sortear con la partida que lo recibe.

### Pruebas
- 406 tests en verde y los dos probes de Anil (intercambio y combate) en verde.

## [0.5.0-beta.2] - 2026-12-02

### Añadido
- **Combate normal en Pokémon Añil v4.14 (Essentials v21).** `src/p2p/battle_anil.rb` adapta la fase de comandos, las elecciones (`:UseMove`, `:SwitchOut`, `:None`), el cambio de Pokémon y la ventana de espera a `Battle`/`Battle::Scene`. El modo aleatorio sigue sin estar disponible en Añil y se oculta del menú.
- `battle_anil.rb` se carga en el loader y se sincroniza en `dist/P2P` y en el payload del escritorio.

### Corregido
- La confirmación de un reto entrante en Añil usa `P2P::Game.call(:pbConfirmMessage, ...)`, no `Kernel`.
- `BattleNet` obtiene el equipo local con `P2P::Game.party` (en Añil es `$player`, no `$Trainer`).
- El combate desactiva `$PokemonGlobal.random_enabled` durante la simulación para que las dos partidas vean las mismas habilidades y tipos.

### Pruebas
- 406 tests en verde, incluido un lockstep v21 con elecciones con símbolos y la instalación sobre `Battle`/`Battle::Scene`.

## [0.5.0-beta.1] - 2026-12-02

**Integración de Pokémon Añil v4.14 (Essentials v21.1).** Primera versión que
funciona con los dos juegos: Z v2.18 y Añil v4.14. Los dos jugadores deben usar
la misma versión del juego y del mod.

### Añadido
- **Perfil de juego en tiempo de ejecución** (`src/p2p/game.rb`): detecta Essentials v21, lee `Settings::GAME_VERSION`, adapta `$player`, `trainer_type` y la entrada al menú (F7 en Añil, recepcionista en Z).
- **Códec v21** (`src/p2p/anil.rb`): especies, objetos y movimientos como símbolos, IV/EV por estadística y `Pokemon::Move` con PP. Intercambio y equipos de combate usan el mismo protocolo.
- **Intercambio adaptado a v21**: selección de equipo, resumen, animación, Pokédex, guardado con `Game.save($player.save_slot)` y copia de seguridad con `SaveData.get_full_path`.
- **Combate link desactivado en Añil**: el motor de batalla de v21 es distinto; el menú no deja iniciar un reto en ese juego.

### Corregido
- El paso de revisión del intercambio usa `P2P::Game.call(:pbMessage, ...)`, válido en v16 y v21.
- El guardado del intercambio ya no llama a `pbSave`: usa la API de v21 y la ranura activa de Multi Save.

### Pruebas
- 404 tests en verde con Ruby 3.3.14: códec v21, perfil Z/Añil, intercambio con adaptadores v21 (guardado con `Game.save`, revisión con `P2P::Game.call`), menú de Añil sin Combatir y sync de `dist/P2P`.

## [PokePeer Desktop 0.5.0-beta.2] - 2026-12-02

### Cambiado
- Diseño nuevo, plano y sobre el negro de OpenCode: los juegos se ven como portadas verticales y el inicio pierde los textos de relleno.
- Pokémon Añil muestra su portada aunque no esté instalado (arte de terceros, ver [`desktop/assets/ORIGEN.md`](desktop/assets/ORIGEN.md)).

### Corregido
- Las ilustraciones se muestran en cuanto terminan de cargar, sin esperar a otro cambio en pantalla.

## [PokePeer Desktop 0.1.0-beta.1] - 2026-12-02

Primera beta del instalador con ventana para varios juegos (Windows y Linux). No cambia el mod ni su versión.

### Añadido
- Busca las copias de **Pokémon Z** y **Pokémon Añil**, e instala, actualiza, repara o quita PokePeer con un clic, con vuelta atrás si algo falla. Compatible con `instalar.bat` y `desinstalar.bat`.
- Asistente de primera vez, tema oscuro y claro, instalación de la propia aplicación sin administrador y actualizaciones comprobadas por SHA-256.
- La conexión sigue ocurriendo dentro del juego. Detalle en [`desktop/README.md`](desktop/README.md).

## [0.4.0-beta.5] - 2026-12-02

Los dos jugadores deben tener la misma versión. No cambian los mensajes, pero sí desde cuándo cuenta el plazo de cada elección, así que `MOD_VERSION` sube para no mezclar versiones.

### Añadido
- **Temporizador visible en el combate online:** arriba a la derecha, la cuenta atrás de la elección en curso (2:00), con el estilo del juego y una barra con los colores de la de PS. Se ve mientras eliges (también en la lista de movimientos y en la pantalla de equipo) y mientras esperas al otro; en amarillo cuando queda 1 minuto, en rojo parpadeando en los últimos 10 s, y en gris con «II» (parado) mientras la conexión se recupera. Entre elecciones se oculta. Detalle en [`docs/combate.md`](docs/combate.md#temporizador-y-equipo-del-rival).
- **Pokémon que le quedan al rival:** debajo de la caja de su Pokémon, la misma fila de Poké Balls que el juego enseña al empezar un combate contra un entrenador NPC, fija todo el combate: 6 huecos, con Ball normal, con problema de estado o debilitada por cada Pokémon de su equipo y vacíos en los que faltan. Se cargan del juego sus gráficos (Balls, `ballempty` y la barra `battleLineup`) y se usan su regla, su separación y su colocación; solo baja 14 px para no tapar la caja del rival, que en la entrada aún no está. Van ordenadas por estado y no por hueco, y solo enseñan lo que el combate ya ha enseñado (nada de especies ni movimientos). Cada jugador ve las del otro.
- `tools/ingame_battle_test.rb`: prueba del combate con el HUD dentro del juego real, con capturas (solo pruebas).

### Cambiado
- **El plazo de cada elección cuenta desde que empieza la elección**, igual para los dos (antes, cada uno contaba desde que él empezaba a esperar y quien elegía no veía ningún reloj). La pregunta «Seguir esperando / Terminar el combate» sale cuando ese reloj llega a 0 mientras esperas; si tardaste en elegir, sale antes que antes. No hay movimiento automático ni derrota por tiempo. En la fase de comandos el reloj empieza cuando los dos juegos han llegado al turno (con el aviso que ya se mandaba), para que ver o no las animaciones no gaste tiempo.

### Pruebas
- 392 tests en verde con Ruby 1.8.7 (eran 364): reloj (avisos, final, pausa, espera al otro, «Seguir esperando»), plazo desde el principio de la elección, cancelar sin reiniciar el reloj, el rival de cada lado, Poké Balls ordenadas y sin datos del Pokémon en los 6 huecos de la fila del juego (vacíos incluidos) y con su geometría, que el hash y el PRNG no cambian, y el HUD con clases gráficas falsas (montaje, fases, pausa, liberación en todos los caminos, fallos y un combate espejado con los mismos hashes).
- Dentro del juego real con dos copias por LAN y un combate NPC real para comparar la fila: ver «Prueba dentro del juego» en [`docs/combate.md`](docs/combate.md#prueba-dentro-del-juego).

## [0.4.0-beta.4] - 2026-12-02

Los dos jugadores deben tener la misma versión (cambian los mensajes de las elecciones).

### Añadido
- **Cambiar la elección mientras el otro no ha elegido:** en la espera del turno, B vuelve al menú para elegir otra cosa («Esperando a X… (B: cambiar tu elección)»). El anfitrión arbitra para que los dos juegos usen siempre la misma elección: su elección sale cuando tiene la del invitado y eso cierra el turno; si la petición de cancelar del invitado se cruza con ese cierre, vale la elección que ya había mandado. Detalle en [`docs/combate.md`](docs/combate.md#cancelar-la-elección).
- Instalador y desinstalador: ya no se cierran solos al terminar.

### Pruebas
- 363 tests: invitado y anfitrión cancelan y cambian de movimiento (con los dos juegos de acuerdo en el hash), cancelar que llega tarde, revisiones canceladas que se ignoran. Dos tests de lockstep que dependían del orden de llegada de los mensajes ya no dependen de él.

## [0.4.0-beta.3] - 2026-12-01

Combate aleatorio mejorado. Los dos jugadores deben instalar la misma versión (el reto aleatorio cambia de protocolo).

### Añadido
- **Los equipos aleatorios los deciden los dos juegos a la vez:** al aceptar, cada juego genera los dos equipos con la semilla del combate y se comparan los hashes. Nadie elige su equipo ni repite tirada, y ya no viaja ningún equipo.
- **Movimientos con sentido:** al menos 2 ataques y uno de su tipo, sin movimientos inútiles (Salpicadura, Gruñido, Placaje…) ni dos ataques del mismo tipo y categoría. Si el set del generador no vale, se rehace con los movimientos que puede aprender.
- **Objetos coherentes:** objetos Elección solo con 4 ataques (Cinta o Gafas según la categoría), esferas solo con Agallas y compañía, rocas de clima con su clima, etc.
- **Equilibrio:** como mucho 1 legendario por equipo, los dos equipos emparejados hueco a hueco por estadísticas base, y habilidad al azar entre las suyas (oculta incluida) sin Ausente ni Inicio Lento si tiene otra.
- **Megas y formas:** las especies con megapiedra la llevan a menudo (como mucho 1 mega por equipo) y en el combate aleatorio se puede megaevolucionar sin Mega Aro; formas regionales y alternativas al azar.
- **Pantalla de equipos** antes de empezar: el tuyo con objeto y movimientos, y el del rival con su icono.

### Corregido
- Formas que dependen del mapa, la hora o el jugador (Giratina, Shaymin, Hoopa, Wormadam, Vivillon, Delibird) se fijan en los equipos aleatorios para que los dos juegos vean lo mismo.

### Pruebas
- 358 tests en verde (también con Ruby 1.8.7 los del modo aleatorio y el probe). Dentro del juego real: misma semilla, mismos equipos con otra partida y en dos ejecuciones; 4 parejas válidas; pantalla de equipos comprobada con captura.

## [0.4.0-beta.2] - 2026-12-01

Nuevo modo de combate **Aleatorio**. Los dos jugadores deben instalar la misma versión.

### Añadido
- **Combate aleatorio:** nueva opción **Aleatorio** al retar. Cada jugador lleva 6 Pokémon al azar, todos a nivel 50 y en su última evolución; fuera de eso puede salir cualquier especie, con objeto, naturaleza, EVs y movimientos al azar. Se reutiliza el generador de la Fábrica de Batalla del juego (`pbRandomPokemonFromRule` + `pbBattleFactoryRules`); el equipo de la partida no se toca. Detalle en [`docs/combate.md`](docs/combate.md#modo-aleatorio).
- `tools/ingame_random_test.rb`: prueba del generador dentro del juego real (solo pruebas).

### Corregido
- **Desincronización con el reto aleatorio de Z encendido:** con el interruptor 409, habilidades y tipos salían de las tablas al azar de cada partida. Ahora se apaga durante el combate link.

### Notas
- La regla nueva (`team=random`) solo la entiende esta versión, así que `MOD_VERSION` sube a `0.4.0-beta.2`: el saludo rechaza mezclar versiones y una 0.4.0-beta.1 no puede aceptar un reto aleatorio mandando su equipo normal.
- El combate aleatorio completo entre dos juegos solo se ha probado con clases falsas; la generación del equipo sí se probó dentro del juego real.

## [0.4.0-beta.1] - 2026-12-01

Primera beta con la **pantalla Online nueva**: el menú deja de ser una lista de texto y pasa a ser una pantalla propia, integrada con el estilo del juego.

### Añadido
- **Pantalla Online con fondo pixel animado** (`src/p2p/ui.rb`): noche sobre una ciudad con montañas y nubes en parallax, estrellas que parpadean, estrella fugaz y una torre de comunicaciones que emite ondas. El arte es propio y lo genera `tools/gen_ui_art.rb` (determinista); va en `P2P\gfx\` (15 PNG, ~12 KB).
- **Tarjetas de opciones** (Combatir, Intercambiar, Salir) con icono, subtítulo y el **selector naranja del menú de pausa del juego**, que se desliza y respira; el icono elegido da un saltito y se balancea como en el menú de pausa. Salir usa el icono del propio juego. Colores, fuente, texto con sombra y sonidos son los del juego.
- **Tarjeta Enlace:** tu entrenador y el de tu amigo frente a frente (su sprite sale de su tipo de entrenador, que ya viajaba en el saludo), puntos animados entre los dos según el estado, latencia con barras de cobertura y vía de conexión. Sin amigo conectado sale una silueta con «?».
- **Cabecera** con el logo, la versión y una pastilla de estado con LED (sin conexión, sala abierta, conectando, conectado, reconectando, desconectado).
- **Diálogos propios** sobre el fondo animado: el selector de conexión / sala abierta / nivel muestra la ayuda de cada opción, y el código de sala se enseña grande en dos líneas con la marca «Copiado». La caja para escribir/pegar códigos sigue siendo la del juego (Ctrl+V funciona igual).
- Entrada y salida animadas, ratón del juego si está activo, y tildes correctas en pantalla.
- **Respaldo:** si la pantalla nueva no se puede montar (falta `P2P\gfx`, error inesperado), se explica en `P2P\p2p.log` y el menú sale con las ventanas de siempre.

### Corregido
- **Volver atrás al elegir el nivel mandaba el reto a nivel 100:** cancelar devuelve la última opción, que era «Todos a nivel 100». Ahora la última es **No retar** y no se envía nada.

### Pruebas
- 321 tests en verde con Ruby 1.8.7 (eran 307): lógica de la pantalla (partir texto con tildes, código de sala, estado del enlace, latencia), una prueba de humo de toda la pantalla y la escena con clases gráficas falsas (entrada, cursor, diálogos, que no quede nada sin liberar), el arte de `P2P\gfx` comprobado byte a byte contra el generador y «No retar» en el probe del combate.
- Probado en el juego real con dos copias conectadas por LAN (`tools/ingame_ui_shots.rb`, solo pruebas).

## [0.3.0-beta.4] - 2026-12-01

Correcciones de la interfaz del combate online tras la primera partida con espejo del invitado.

### Corregido
- **Sprites del invitado al revés:** al espejar la escena solo se cambiaban los índices (0↔1), pero `pbTrainerSendOut` dibuja siempre el sprite de **frente** (rival, arriba) y `pbSendOut` el de **espaldas** (propio, abajo) (`088:2150/2195`). El invitado veía al anfitrión de espaldas y su Pokémon de frente. Ahora el `Proxy` intercambia también el método de envío: el combatiente del invitado se dibuja abajo con `pbSendOut` y el del anfitrión arriba con `pbTrainerSendOut`. La simulación sigue igual.
- **Barras de vida y números de daño en su sitio:** el invitado veía animarse su propia barra cuando atacaba el anfitrión. El motor pasa el combatiente real a `pbHPChanged` (`081:867/882`, `083:1610`, `084:2427-2428`) y a `pbFainted` (`081:895`), y esas dos llamadas no estaban en la tabla de traducción del `Proxy` del espejo. Ahora llegan envueltas con el índice de pantalla, igual que `pbDamageAnimation` o `pbChangePokemon`: la barra, el número de daño y la animación de debilitarse se dibujan sobre el sprite correcto.
- **Fondo de batalla en mapas sin `BattleBack`:** muchos mapas no tienen metadato de fondo y su entorno da nombres genéricos (`Field`, `IndoorA`, `Cave`…) para los que no hay PNG en `Graphics/Battlebacks`. El parche de `pbBackdrop` elige ahora un fondo real del juego según el entorno (Pradera, Interior, Cueva, Agua…), solo para esa pantalla; la simulación sigue con `PBEnvironment::None` en los dos jugadores.

### Pruebas
- 306 tests en verde. Nuevas comprobaciones de que `pbHPChanged`/`pbFainted` llegan espejados a la escena y de la selección de fondo por entorno.

## [0.3.0-beta.3] - 2026-12-01

Correcciones de la primera partida real de combate link (beta 0.3.0-beta.2). Detalle en [`docs/combate.md`](docs/combate.md).

### Corregido
- **El invitado ve el combate desde su lado:** abajo van él y su equipo, arriba el anfitrión, con los textos en su sitio («rival» para el anfitrión, su Pokémon nombrado pelado) y la pantalla de equipo mostrando su propio equipo. Es un espejo **solo de la escena** (`P2P::SceneMirror`, Fase 4): la simulación lockstep, el PRNG y el hash no cambian, y un combate con el invitado espejado da los mismos hashes por turno que antes.
- **Battleback del combate:** el combate usa los Battlebacks del juego como un combate NPC: `BattleGame.run` calcula el entorno del mapa con `pbGetEnvironment` y la escena lo usa solo para el fondo (la simulación sigue con `PBEnvironment::None` en los dos, para que Camuflaje/Poder Oculto no desincronicen). Se mantiene tras reconexión y pausa (la escena no se reabre).
- **Error del menú al acabar el combate:** «private method `log' called for #<P2P::Runtime>». Un `def log` privado de `Runtime` pisaba al `attr_reader` que devolvía el log, y `battle.rb` (BattleNet.attach) y `trade_ui.rb` llamaban `runtime.log`. Ahora `Runtime#log` es público y devuelve el objeto de log; lo interno escribe con `write_log`. Al acabar el combate, el menú sale limpio.
- **Cancelar el turno con B:** en la elección de acción se puede volver atrás mientras el turno no se haya enviado: del movimiento elegido al menú de acción (B en la lista de movimientos, que cancela también la mega pendiente), de la pantalla de equipo al menú de acción, y en el menú de acción B no confirma nada. No hizo falta tocar el protocolo `BATTLE_CHOICE`: la cancelación es local, antes del envío.
- `Runtime#log` público también arregla que la extensión del combate no se enganchara a la sesión cuando el log fallaba.

### Añadido
- **Elegir nivel antes de entrar:** quien reta elige **Como están**, **Todos a nivel 50** o **Todos a nivel 100** (por nombre, nunca por posición). La elección viaja en el reto (`BATTLE_CHALLENGE rules` añade `level=50/100`), el invitado la ve en el aviso de aceptación y el equipo se ajusta **solo en la simulación** (las copias decodificadas de los blobs; la partida de nadie cambia). Unas reglas que no se entienden se rechazan con un mensaje claro; **sin nivel**, las reglas viajan exactamente igual que en beta.2 (compatibles en los dos sentidos).

### Pruebas
- 303 tests en verde con Ruby 1.8.7 (eran 280): espejo de la escena (`TestSceneMirror`: vista del invitado, proxy con índices espejados, combatientes envueltos, `pbThis` en perspectiva y lockstep completo con el invitado espejado), cancelación con B (una sola `BATTLE_CHOICE` por turno), negociación de niveles (lectura, viaje, rechazo de reglas raras, ajuste solo de copias, lockstep a nivel 50), Battleback en el subproceso de `BattleGame` y una regresión que reproduce el error de `runtime.log`.

## [0.3.0-beta.2] - 2026-12-01

### Cambiado
- **Menú Online reorganizado:** solo **Combatir**, **Intercambiar** y **Salir**. La conexión ya no es una opción suelta: si aún no hay sesión, Combatir/Intercambiar abre un submenú (Crear sala online / Unirse online / Crear sala LAN / Unirse por IP:puerto / Volver) y, al conectar, sigue solo con el reto o el intercambio. Las opciones se siguen eligiendo por nombre.
- **Menú a pantalla completa:** la lista de comandos ocupa todo el ancho arriba y la ventana de estado llena el resto por debajo; antes, con ventanas grandes, el estado tapaba a los comandos.
- `MOD_VERSION` se actualizaba a mano y se quedó en `0.2.0-beta.4` (así salía en el menú y en el log): ahora coincide con el release.

### Pruebas
- 280 tests en verde con Ruby 1.8.7: submenús de conexión (crear sala, unirse por IP, volver sin tocar el runtime), layout sin solape y firma del prompt a través del submenú.

## [0.3.0-beta.1] - 2026-12-01

### Añadido
- **Intercambiar Pokémon** desde el menú Online con el otro jugador conectado. Cada uno elige con la pantalla del equipo del juego, ve el resumen del Pokémon del otro (o su pantalla de datos) y acepta, cambia o cancela. Al aceptar los dos se guarda la partida (con copia previa en `P2P\copias\`, las 10 últimas) y sale la animación de intercambio del juego, con evolución por intercambio. El Pokémon recibido conserva su entrenador original y su ID, se marca como intercambiado y se registra en la Pokédex. Detalle en `docs/intercambio.md`.
- **Confirmación en dos fases** con el anfitrión como coordinador y diario en `P2P\intercambios\`: si la conexión se corta o se cierra el juego en mitad del cierre, el intercambio se completa o se anula solo la próxima vez que se conectan los mismos dos jugadores (con el menú Online abierto). Nadie pierde ni duplica un Pokémon salvo que no vuelvan a conectarse nunca (caso límite documentado).
- Rechazos claros: tu único Pokémon sano, huevos, Pokémon oscuros, especies/objetos/movimientos que no existen en tu juego o datos imposibles, cancelación o rechazo del otro y desconexión. Todo queda en `P2P\p2p.log`.
- **Base común para intercambio y combate:** `P2P::PokemonCodec` (Pokémon completo por la red con lista blanca de campos, sin `Marshal`, validado contra los datos del juego) y blobs por trozos en la sesión (`Session#send_bulk`/`#take`, tipos 40-41) por debajo del tope de 1.100 B del enlace directo.
- **Combate link individual** (Fase 3): con la sesión conectada, **Combatir** en el menú Online reta al otro jugador. Al otro le sale en el mapa «X te reta a un combate individual… ¿Aceptas?». Si acepta, los equipos viajan por la base común (`PokemonCodec` + `Session#send_bulk`) y empieza un combate de entrenador contra entrenador con la escena del propio juego. Diseño en [`docs/combate.md`](docs/combate.md).
  - **Lockstep determinista:** los dos juegos simulan la misma batalla (anfitrión abajo, invitado arriba en los dos) con un PRNG propio (xorshift32) sembrado con los dos lados; `pbRandom`, `pbAIRandom` y los `rand` sueltos del código de batalla (Huevo Mágico, `084:10158`) salen de él, y el `rand` global que mueven las animaciones ya no afecta.
  - **Elecciones por la red** (`BATTLE_CHOICE`): luchar, megaevolucionar, cambiar, sustitutos tras debilitarse y cambios a mitad de turno (Ida y Vuelta, Botón Escape…). La IA nunca decide por el otro.
  - **Desincronización:** hash del estado al empezar cada turno (`BATTLE_HASH`); si difiere, el combate se para en los dos con un mensaje y `P2P\p2p.log` dice el turno, qué parte difiere y su contenido.
  - **Rendirse** con «Huir» (con confirmación; el otro gana), **tiempo límite** de espera (aviso a los 60 s, a los 120 s seguir esperando o terminar), **pausa** mientras el enlace reconecta y fin limpio si la conexión se pierde.
  - **Sin tocar la partida:** sin EXP, dinero, Pokérus ni evolución; los equipos se curan y se copian (el tuyo vuelve exactamente igual); interruptores y variables se restauran al salir; no se pueden usar objetos de la mochila ni capturar.
  - `BATTLE_END` con el resultado y el hash final: cada lado comprueba que coincide con su simulación.
- `Runtime.register_extension`: las funciones de juego reciben cada sesión nueva y se bombean en cada frame.

### Cambiado
- El menú Online tiene dos opciones más: **Combatir** e **Intercambiar** (antes de Salir). Las opciones se eligen por nombre, no por posición.
- `TRADE_OFFER`/`ACCEPT`/`CANCEL`/`COMMIT` (20-23) y `TRADE_RECOVER` (24) ya no se rechazan: los registra `trade.rb`.
- `BATTLE_*` (30-35) y `BATTLE_TEAM` (36) los registra `battle.rb`.

### Limitaciones conocidas
- El **invitado se ve arriba** (como «rival») y los textos son los del anfitrión: espejar la escena queda para la Fase 4.
- Solo individuales y sin objetos de la mochila.
- Sin probar todavía con dos instancias reales del juego (ver `docs/combate.md`).

### Pruebas
- 279 tests en verde con Ruby 1.8.7 (eran 249): combate y menú.
- Intercambio y base común: códec (ida y vuelta sin perder campos, lista blanca, rangos, datos inexistentes, bytes al azar), trozos (también sobre el enlace directo con 30 % de pérdida, desorden y cortes), máquina de estados del intercambio con cancelaciones y caídas en cada fase y el juego cerrado sin guardar, flujo completo con pantallas falsas, las APIs del juego contra los scripts reales y que la lista blanca cubre todas las variables que los scripts asignan al Pokémon (así apareció el `@id` del reto aleatorio, `248 - RandomMain.rb:965`).
- `tools/live_udp_test.rb` sigue dando `LIVE OK`.
- **Dentro del juego (parcial):** con una copia del juego y una partida de prueba, el códec rechazaba a **todos** los Pokémon reales: en el Ruby del juego `2 ** 40` vale 0 y el tope de `@timeReceived` quedaba en 0. Corregido (sin potencias, con test). Las variables de los Pokémon reales están todas en la lista blanca. El intercambio completo entre dos instancias queda **pendiente** (pasos en `tools/README.md`).
- `test/test_battle.rb`: PRNG, mensajes, equipo con el códec real, hash, reto y **dos simulaciones en lockstep** sobre `Session` reales (mismo hash cada turno, desync, rendición, tiempo límite, reconexión, conexión perdida, equipo intacto).
- `test/test_battle_game.rb`: integración en subproceso con clases falsas del juego (reto en el mapa → combate completo → partida intacta; menú «Combatir»).
- `test/test_api_real.rb`: 43 líneas reales de Pokémon Z que usa el combate.

## [0.2.0-beta.4] - 2026-12-01

Versión **0.2.0-beta.4** (`P2P::MOD_VERSION`). Mismo protocolo (2) que beta.3, pero los dos jugadores deben tener la misma versión: con beta.3 la conexión se rechaza y el mensaje dice la versión de cada uno.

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
- 169 tests en verde (eran 141): `test/test_pegar.rb` (caja que imita la del juego sin Ctrl+V, Win32API sin signo con `CF_UNICODETEXT`, mensajes con Unicode/espacios/saltos, propio código, tipo equivocado, `Input.text_input`), ciclo guardar → cargar con `Marshal` de la lista de la recepcionista, avisos en pantalla del loader y del menú, y la secuencia del log real: crear sala, unirse con el propio código desde el portapapeles, salir del menú y volver a elegir «Online».
- 170 tests en verde con Ruby 1.8.7 de 32 bits en Windows (el mismo Ruby que el juego).
- **`tools/live_udp_test.rb`:** arnés con sockets UDP **reales** de Windows (ws2_32 por `Win32API`, sin `FakeWinsock`): hole punching en loopback, cifrado, handshake de dos `Session`, caída sin BYE con la ventana de reconexión (reconectando a los ~4 s, sesión caída a los ~29 s), tope de frame de 1.100 B y coste de la cripto. Con `--stun`, además STUN real contra Google/Cloudflare y tipo de NAT. Pasa entero en Windows 11.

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
