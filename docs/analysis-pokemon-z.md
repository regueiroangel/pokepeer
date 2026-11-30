# Pokémon Z v2.18 — Viabilidad de un modo online P2P

**Fecha:** 30/11/2026
**Ruta analizada:** D:\Dev\PokePeer\Pokemon Z v2.18
**Objetivo:** estudiar si se puede añadir un modo online sin depender de un servidor pagado por el creador, usando conexiones directas entre jugadores (P2P) o uno de ellos como host.

> **Corrección (30/11/2026):** la versión oficial instalada es **v2.18**. El informe se escribió originalmente como "v2.19" por error; las rutas, títulos y comandos se han corregido a v2.18. Los números de línea de los scripts analizados son los mismos.

---

## 1. Resumen ejecutivo

**Sí, es técnicamente viable en PC Windows.** El juego no es el player original de RPG Maker XP: es **mkxp-z 1.3.0**, que ejecuta Ruby 1.8.7 y permite usar **Win32API** y **Winsock** desde los scripts. De hecho, el propio juego ya incluye una librería de sockets y funciones HTTP heredadas de Pokémon Essentials.

Se ha comprobado dentro del juego real, no en teoría:

- Abrir un **socket TCP cliente** y conectarse a un servidor.
- Abrir un **socket TCP servidor**, hacer bind, listen y accept.
- Enviar y recibir por **UDP**.
- Poner un socket en **modo no bloqueante** (ioctlsocket/FIONBIO).
- Hacer una petición **HTTP real** y obtener la IP pública.
- Serializar una party completa con Marshal (6 Pokémon + entrenador ≈ **13 KB**).
- Insertar un script nuevo en Data/Scripts.rxdata antes de Main y arrancar el juego sin errores.

**Lo que falta no es la base técnica, sino el modo online en sí:** protocolo, interfaz, sincronización de batallas, intercambios, NAT y pruebas.

**Matiz importante:** “P2P sin ningún servidor” no siempre es posible en Internet. En LAN sí. Entre dos casas, hace falta que uno de los dos sea alcanzable (puerto abierto/UPnP) o usar una red virtual gratuita tipo **Tailscale/ZeroTier**, o un relay comunitario. Eso no es un servidor de juego 24/7 pagado por Eric; puede ser gratuito o correr en el PC de un jugador. Pero conviene no prometer “cero infraestructura en todos los casos”.

**Limitación grande:** este camino es **solo PC Windows**. En Android/JoiPlay el runtime es distinto y Win32API/Winsock no están disponibles de la misma forma. Si Android importa, hay que investigarlo aparte.

---

## 2. Qué hay realmente en la carpeta

| Elemento | Qué es |
|---|---|
| Game.exe | **mkxp-z 1.3.0** (Ruby 1.8.7), no el RGSS Player original |
| Data/Scripts.rxdata | 255 scripts Ruby comprimidos (Marshal + zlib), **4,88 MB** de código |
| Data/Map001.rxdata … | Unos **507 mapas** |
| PBS/ | Datos de especies, movimientos, objetos, entrenadores, etc. |
| Graphics/, Audio/, Fonts/ | Assets del juego |
| mkxp.json | Configuración de mkxp-z (vsync, título, etc.) |
| Game.ini | Apunta a RGSS104E.dll, pero el binario real es mkxp-z |
| preload.rb | Parche de zlib para MKXP |
| configuration.json | { "cheats": false } |

- Tamaño total: **0,85 GB**, 19.064 archivos.
- No hay proyecto fuente (.rxproj) ni scripts sueltos: todo está en Scripts.rxdata, pero se puede extraer y volver a empaquetar.
- No hay cifrado ni anti-tamper: el juego modificado arranca sin problemas.
- **No existe código de online**: ni batallas, ni intercambios, ni mundo compartido.
- Sí existen:
  - **006 - Sockets.rb**: implementación de Socket/TCPSocket con Win32API y Winsock, más helpers HTTP (pbDownloadToString, pbPostToString).
  - **PScreen_MysteryGift.rb**: usa esas funciones HTTP para regalos misteriosos.
  - **PokeBattle_BattlePeer.rb**: **no es red**; es la abstracción de Essentials para guardar Pokémon capturados.

### Versión de Essentials

Por la estructura (PokeBattle_BattlePeer, PField_Field, PScreen_Load, PokeBattle_Battle#initialize(scene,p1,p2,player,opponent)) y porque **no existe ESSENTIALSVERSION**, el juego está sobre **Pokémon Essentials v16.x** (compatible con la estructura de v16.2), no v17+.

---

## 3. Pruebas realizadas y resultados

Se instaló **Ruby 4.0.10 portable** en D:\Dev\tools\ruby-4.0.10 para leer/crear los archivos Marshal sin tocar el sistema. Los scripts del juego se ejecutan con Ruby 1.8.7 dentro de mkxp-z.

| Prueba | Resultado |
|---|---|
| Extraer Scripts.rxdata | 255 scripts, 0 errores |
| Insertar script antes de Main | El juego arranca y ejecuta el script |
| TCP cliente dentro del juego | Conecta, envía y recibe |
| TCP servidor dentro del juego | bind, listen, accept, recv, send correctos |
| UDP | sendto/recvfrom correctos |
| ioctlsocket(FIONBIO) | Funciona (modo no bloqueante) |
| HTTP real | pbDownloadToString("http://api.ipify.org") devuelve la IP pública |
| Marshal de 6 Pokémon + entrenador | 13.257 bytes, ida/vuelta correcta |
| WSAStartup | **No hace falta**: Windows/mkxp ya lo inicializa |

### Detalles técnicos relevantes

- Game.exe incluye WS2_32.dll, WSAStartup, accept, bind, select, etc.
- Ruby del juego es **1.8.7**, sin la librería estándar socket; por eso el juego trae su propia clase Socket.
- **Socket#accept** de la librería del juego está **rota para servidor**: descarta el socket nuevo y devuelve el buffer de dirección. Hay que usar Winsock.accept directamente.
- **Socket#recv(len)** bloquea hasta completar len; para red en tiempo real conviene usar Winsock.recv no bloqueante y un buffer propio.
- **Socket#read/write** usan msvcrt _read/_write, que no son correctos para sockets; hay que usar recv/send.
- Los helpers HTTP del juego funcionan y ya se usan para Mystery Gift.

---

## 4. Qué significa “P2P” aquí (y qué no)

### Topologías posibles

1. **Un jugador hace de host** (recomendado para 2-4 jugadores).
   - El host abre un puerto TCP.
   - Los demás se conectan a él.
   - El host reenvía mensajes al resto (topología estrella).
   - Coste: 0 €/mes; solo el ancho de banda del host.
   - Si el host sale, la sesión termina (para 2 jugadores es aceptable).

2. **Malla completa**.
   - Cada jugador se conecta con cada uno.
   - Más complejo: NAT por cada par, más puertos, más estados.
   - No aporta ventajas claras para un juego por turnos.

3. **Relay comunitario**.
   - Un pequeño servidor (VPS de 3-5 €/mes, Cloudflare Worker free tier, o el PC de un voluntario) reenvía tráfico.
   - Solo hace falta si hay CGNAT/NAT simétrico o si se quiere matchmaking público.
   - No tiene por qué pagarlo Eric.

### El problema real: NAT

- **Misma red Wi-Fi (LAN):** funciona directo, sin servidor. Solo hay que descubrir la IP local del host (o usar broadcast UDP).
- **Internet con puerto abierto/UPnP:** el host abre el puerto en el router y comparte IP_pública:puerto. Funciona en muchos routers domésticos.
- **CGNAT / NAT simétrico:** el puerto no se puede abrir. Ahí no hay P2P directo posible sin un tercero que haga de puente.
- **Tailscale / ZeroTier / Radmin VPN:** crean una red virtual gratuita y cifrada; los jugadores se conectan como si estuvieran en LAN. Es la solución más sencilla y robusta para amigos, aunque requiere instalar una app.
- **Relay/TURN:** necesaria para matchmaking público serio. Es un servidor, pero gratuito o comunitario, no el servidor de Eric.

**Conclusión:** el sueño de “cero servidores” es realista para LAN y para amigos con Tailscale/puerto abierto. Para online público masivo, siempre hará falta algo de infraestructura (aunque sea gratuita y comunitaria).

---

## 5. Arquitectura propuesta

    +---------------------+         TCP (o UDP para posición)         +---------------------+
    |  Pokémon Z (host)   | <---------------------------------------> | Pokémon Z (invitado)|
    |                     |                                           |                     |
    |  P2P::Server        |   mensajes con longitud + tipo + payload  |  P2P::Client        |
    |  P2P::Session       |                                           |  P2P::Session       |
    |  Presencia/Chat     |                                           |  Presencia/Chat     |
    |  Trade / Battle     |                                           |  Trade / Battle     |
    +---------------------+                                           +---------------------+

### Capas

1. **Transporte**
   - TCP no bloqueante para todo lo importante (turnos, trade, chat).
   - UDP opcional para posición en el mapa (más adelante).
   - Framing: [4 bytes longitud][1 byte tipo][payload].
   - select + ioctlsocket(FIONBIO) para no congelar el juego.
   - Heartbeat cada segundo; detección de desconexión.

2. **Sesión**
   - Handshake con versión de protocolo, versión del juego, hash de datos (PBSpecies.maxValue, PBMoves.maxValue, etc.) y datos del jugador.
   - Rechazo si las versiones no coinciden.
   - Código de sesión o contraseña compartida (opcional).
   - Límite de tamaño de mensaje para evitar abusos.

3. **Juego**
   - Presencia: mapa, coordenadas, dirección, charset, nombre.
   - Chat: pbEnterText + mensajes.
   - Trade: intercambio de Pokémon serializados.
   - Batalla: elección de acciones y sincronización.

### Integración con el juego

- Insertar un script P2P **antes de Main** en Scripts.rxdata (probado) o, mejor, un **loader** que cargue archivos externos P2P/*.rb desde una carpeta, para no tener que repackear en cada cambio.
- Hooks principales:
  - Scene_Map#update: bombear la red cada frame.
  - Spriteset_Map#initialize: añadir sprites de jugadores remotos.
  - Scene_Map#main: dibujar nombre/burbuja de chat.
  - pbCommandPhase: sustituir la IA del lado remoto por elecciones de red.
  - PScreen_PauseMenu: añadir menú “Online”.
  - pbStartTrade: reutilizar la animación/interfaz de intercambio.
  - pbSave: guardar después de un trade.

---

## 6. Alcance por fases

| Fase | Qué incluye | Dificultad | Valor |
|---|---|---|---|
| **0. Núcleo + LAN + presencia + chat** | Host/join, ver a otros jugadores, chat, descubrimiento LAN | Media | Alto: demuestra el concepto |
| **1. Intercambios** | Selección de Pokémon, oferta/confirmación, trade, guardado | Media | Alto: utilidad inmediata |
| **2. Batallas link** | Singles, elección de acciones, sincronización, UI | Alta | Muy alto: el corazón del online |
| **3. Internet fácil** | UPnP, IP pública, guía Tailscale, reconexión | Media | Alto: jugar con amigos |
| **4. Co-op / mundo compartido** | Eventos, NPCs, switches, variables compartidas | Muy alta | Medio: es otro proyecto |
| **5. Android** | Investigar JoiPlay, transporte alternativo | Desconocida | Depende del público |

### Estimación orientativa

- Fase 0: **1-2 semanas**.
- Fase 1: **1-2 semanas**.
- Fase 2: **3-6 semanas** para un prototipo singles; **2-3 meses** para pulir items, cambios, mega, dobles, reconexión y anti-desync.
- Fase 3: **1-2 semanas**.
- Fase 5: investigación aparte; no prometer fechas.

---

## 7. Batallas online: diseño técnico

### Lo bueno: el RNG está centralizado

En el núcleo de batalla, casi toda la aleatoriedad pasa por:

- PokeBattle_Battle#pbRandom(x)
- PokeBattle_Battle#pbAIRandom(x)

Conteos aproximados:

- PokeBattle_Battle.rb: 14 usos de pbRandom, 2 de pbAIRandom.
- PokeBattle_Battler.rb: 33 usos de pbRandom.
- PokeBattle_MoveEffects.rb: 33 usos de pbRandom, **1 rand directo**.
- PokeBattle_AI.rb: 21 usos de pbAIRandom.
- No hay Time.now ni Graphics.frame_count en el núcleo/AI/escena de batalla.

Eso hace viable un modelo **lockstep determinista**: ambos clientes simulan la misma batalla con la misma semilla y solo intercambian elecciones. Hay que:

1. Sustituir pbRandom/pbAIRandom por un PRNG propio sembrado con una semilla compartida.
2. Parchear el único rand directo de PokeBattle_MoveEffects (línea ~10158).
3. Asegurar que las llamadas aleatorias ocurren en el mismo orden en ambos clientes.
4. Verificar el estado con un hash por turno; si difiere, abortar o resincronizar.

### El problema: la orientación de la batalla

El código asume que:

- Índice 0 = jugador local (abajo).
- Índice 1 = rival (arriba).
- pbOwnedByPlayer? usa la paridad del índice.

Si el host y el invitado simulan con orientaciones distintas, el orden de las llamadas aleatorias puede cambiar. Dos opciones:

**A. Lockstep con orientación del host + escena espejada en el invitado.**
- La lógica siempre usa host = índice 0, invitado = índice 1.
- En el cliente del invitado se intercambian las posiciones visuales (sprites, barras, entrenadores) para que el invitado se vea abajo.
- Requiere tocar la escena (PokeBattle_Scene, 119 KB) en bastantes puntos.
- Menos tráfico y animaciones completas en ambos lados.

**B. Host autoritativo / invitado como cliente ligero.**
- Solo el host simula.
- El invitado envía sus elecciones y recibe estado/eventos (HP, estados, mensajes, animaciones).
- Más robusto contra desync y trampas; no le importa la orientación.
- Más trabajo de protocolo y de reconstrucción de la escena en el invitado.

**Recomendación:** empezar por **A** para un prototipo singles (aprovecha que el RNG está centralizado) y, si aparece desync o se quiere anti-cheat serio, evolucionar a **B**.

### Hook de comandos

En pbCommandPhase (línea ~2996) el juego hace:

    if !pbOwnedByPlayer?(i) || @controlPlayer
      @scene.pbChooseEnemyCommand(i)   # IA
    else
      # menú del jugador
    end

Para link battles:

- Marcar la batalla con @p2p_link = true.
- Para el lado remoto, en vez de pbChooseEnemyCommand(i), llamar a P2P.wait_remote_choice(self, i).
- Para el lado local, tras elegir, enviar la elección al otro cliente.
- Validar la elección remota contra el estado local (movimiento, PP, cambio, objeto, objetivo).
- Esperar sin bloquear: Graphics.update, Input.update, P2P.update en un bucle con timeout.

### Crear la batalla

El patrón ya existe en TorreBatalla y PTrainer_NPCTrainers:

    scene  = pbNewBattleScene
    battle = PokeBattle_Battle.new(scene, $Trainer.party, remote_party, $Trainer, remote_trainer)
    battle.doublebattle = false
    battle.endspeech   = ""
    battle.items       = []
    Events.onStartBattle.trigger(nil, nil)
    pbPrepareBattle(battle)
    pbBattleAnimation(bgm, remote_trainer.trainertype, remote_trainer.name) {
      pbSceneStandby { decision = battle.pbStartBattle(false) }
    }

remote_trainer se construye con nombre, ID, género y trainertype del otro jugador.

---

## 8. Intercambios online

La función local ya existe:

    pbStartTrade(pokemonIndex, newpoke, nickname, trainerName, trainerGender=0)

Acepta un PokeBattle_Pokemon ya creado. Por tanto, el flujo online sería:

1. Ambos abren el menú de trade.
2. Cada uno elige un Pokémon de su party.
3. Se envía Marshal.dump(pokemon) + metadatos (nombre, ID, género, OT).
4. Cada cliente muestra el Pokémon recibido y pide confirmación.
5. Confirmación bidireccional (two-phase commit).
6. Se llama a pbStartTrade con el Pokémon remoto.
7. Se guarda la partida.

### Tamaño

- 6 Pokémon + entrenador: **13.257 bytes**.
- Un solo Pokémon: unos **2 KB**. Es trivial para TCP.

### Cuidados

- pbStartTrade genera un PokeBattle_Trainer nuevo y llama a setForeignID, que **inventa un ID aleatorio**. Para un trade real hay que fijar el trainerID y ot al jugador remoto, no a un ID aleatorio.
- pbStartTrade pasa trainerGender como trainertype al constructor; es un detalle heredado. Para online conviene pasar un trainertype válido o parchear la función.
- **Exploit de duplicación:** si un cliente se desconecta después de enviar pero antes de confirmar, podría quedarse con los dos. Usar confirmación en dos fases y un log de trade; si se cae, revertir.
- **Validación:** comprobar especie, nivel, movimientos, habilidad, objeto, IVs/EVs y que no sea un huevo si no se permite. No hay servidor central que garantice legalidad; para amigos basta, para público no.
- **Guardado:** llamar a pbSave después del trade y hacer copia de seguridad.

---

## 9. Presencia y chat

### Ver a otros jugadores

El juego ya tiene la pieza básica: Sprite_Character dibuja cualquier Game_Character con character_name, x, y, direction, etc.

Plan:

- Crear una clase P2P_RemotePlayer < Game_Character.
- Asignar character_name al charset que envíe el otro jugador (su $game_player.character_name).
- Añadir un Sprite_Character a Spriteset_Map#@character_sprites.
- Actualizar posición con moveto/interpolación; ocultar si map_id no coincide.
- Dibujar el nombre encima con un Sprite + Bitmap#draw_text.
- Opcional: burbuja de chat reutilizando Burbujitas.rb.

### Chat

- pbEnterText(helptext, minlength, maxlength, initialText="", mode=0, pokemon=nil, nofadeout=false) ya existe.
- Enviar el texto por TCP.
- Mostrarlo en un cuadro de mensaje o en una burbuja sobre el jugador.
- Limitar longitud y filtrar caracteres de control.

### Sincronización

- Enviar posición cada 100-200 ms o cuando cambie.
- Suavizar en el cliente remoto; no teletransportar.
- Si el jugador remoto cambia de mapa, ocultar/mostrar.
- No sincronizar NPCs ni eventos en la primera fase: cada cliente mantiene su mundo local. Es “ver a otros jugadores”, no un MMO.

---

## 10. NAT, seguridad y limitaciones

### NAT / conectividad

| Escenario | Solución | Coste |
|---|---|---|
| Misma Wi-Fi | Host escucha; IP local o descubrimiento UDP | 0 |
| Router con UPnP | Abrir puerto automáticamente por UPnP | 0 |
| Router sin UPnP | Abrir puerto a mano + IP pública | 0 |
| CGNAT / NAT simétrico | Tailscale/ZeroTier o relay | 0 (free tier) / pequeño VPS |
| Matchmaking público | Relay + signaling | Gratuito o comunitario |

- La IP pública se puede obtener con pbDownloadToString("http://api.ipify.org") (probado).
- UPnP se puede implementar con SSDP + HTTP SOAP desde el propio juego, ya que TCP/UDP/HTTP funcionan.
- Tailscale/ZeroTier es la opción más sencilla para amigos no técnicos: se instala, se comparte la IP 100.x y el juego funciona como LAN.

### Seguridad

- **TCP sin cifrar:** cualquiera en la red puede leer el tráfico. Para Internet, usar Tailscale/WireGuard (cifrado) o añadir TLS (complicado en Ruby 1.8).
- **Marshal.load de datos remotos es peligroso:** puede instanciar clases y ejecutar marshal_load/_load. Para un prototipo entre amigos es aceptable; para distribución pública, usar un serializador propio con lista blanca de campos.
- **Trampas:** en P2P no hay autoridad central. El host puede validar la party del invitado, pero un cliente modificado puede mentir. Para un juego de fans, confianza + validación básica; para competitivo, host autoritativo y logs.
- **Suplantación:** usar un código de sesión compartido y nombres únicos; no hay cuentas.

### Android / JoiPlay

- El juego incluye guía de JoiPlay, así que hay público Android.
- Este enfoque (Win32API + ws2_32) es **Windows**. En Android no está disponible igual.
- Si Android es prioritario, hay que investigar el runtime de JoiPlay y probablemente usar otro transporte (app compañera, relay HTTP/WebSocket, o incluso un cliente online separado).
- **No prometer Android** hasta probarlo en un dispositivo real.

### Licencia y permiso

- Pokémon Z es un fan game con IP de Nintendo/Game Freak y código de Eric Lostie y colaboradores.
- Modificarlo para uso personal es una cosa; distribuirlo públicamente requiere permiso de Eric y cuidado con la IP.
- Lo ideal es prototipar y luego ofrecérselo a Eric para que lo integre él, no publicar un fork sin permiso.

---

## 11. Plan concreto recomendado

### Semana 1 — Núcleo y presencia

- Crear P2P con Server, Client, framing, handshake y heartbeat.
- Menú mínimo (F7 en la implementación; F8 está ocupado por el turbo del juego): “Crear sala LAN”, “Unirse a IP”, “Salir”.
- Hook en Scene_Map#update y Spriteset_Map.
- Ver al otro jugador moverse en el mapa.
- Chat básico con pbEnterText.
- Prueba con dos instancias en el mismo PC y en dos PCs de la misma red.

### Semana 2 — Trade

- Selección de Pokémon y confirmación.
- Serialización segura (empezar con Marshal + validación).
- Two-phase commit.
- pbStartTrade + guardado.
- Prueba de intercambio y evolución por trade.

### Semanas 3-5 — Batalla link (prototipo)

- Handshake de batalla: reglas, parties, semilla.
- PRNG compartido y parcheo de rand directo.
- Hook de pbCommandPhase para elecciones remotas.
- Batalla singles con movimientos, cambios y objetos básicos.
- Hash de estado por turno y detección de desync.
- UI: aceptar de momento la orientación del host; después espejar la escena.

### Semana 6 — Internet y packaging

- UPnP o guía de Tailscale.
- Instalador/patcher que añada el loader a Scripts.rxdata con backup.
- Pruebas en Windows 10/11, routers distintos, dos PCs.
- Documentación para jugadores.

---

## 12. Decisiones necesarias

1. **Alcance inicial:** ¿presencia + chat + trade, o directamente batallas?
2. **Plataforma:** ¿solo PC, o Android también?
3. **Distribución:** ¿prototipo personal, parche para la comunidad, o propuesta a Eric?
4. **Conectividad:** ¿amigos con Tailscale/puerto abierto, o matchmaking público con relay?
5. **Siguiente juego:** ¿cuál analizamos después?

---

## Anexo: herramientas y rutas

- Ruby portable: D:\Dev\tools\ruby-4.0.10\bin\ruby.exe
- Scripts extraídos: D:\Dev\PokePeer\analysis\Z218\scripts
- Índice: D:\Dev\PokePeer\analysis\Z218\scripts_index.json
- Extractor: D:\Dev\PokePeer\analysis\tools\extract_scripts.rb
- Pruebas de socket: D:\Dev\PokePeer\analysis\sockettest
- Copia de prueba con script inyectado: D:\Dev\PokePeer\analysis\gametest
- Informe: este archivo.

### Comandos útiles

Extraer scripts:

    & 'D:\Dev\tools\ruby-4.0.10\bin\ruby.exe' 'D:\Dev\PokePeer\analysis\tools\extract_scripts.rb' 'D:\Dev\PokePeer\Pokemon Z v2.18\Data\Scripts.rxdata' 'D:\Dev\PokePeer\analysis\Z218\scripts'

Abrir el juego de prueba:

    Start-Process 'D:\Dev\PokePeer\analysis\gametest\Game.exe' -WorkingDirectory 'D:\Dev\PokePeer\analysis\gametest'

---

**Conclusión:** el juego tiene todo lo necesario para un prototipo P2P en PC: motor, sockets, serialización y un punto de inyección limpio. Lo que falta es desarrollo de protocolo, interfaz y sincronización. La batalla online es la parte más costosa; presencia, chat e intercambios son un primer paso realista y muy demostrativo.
