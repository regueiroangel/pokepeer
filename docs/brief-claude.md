# Encargo para Claude Code

Pega este texto tal cual en Claude Code, dentro del repo `pokepeer`.

---

## Contexto

Repo privado: `regueiroangel/pokepeer` (rama `main`). Es una capa online para **Pokémon Z v2.18**, un fangame de Eric Lostie hecho con RPG Maker XP + Pokémon Essentials v16 que corre sobre **mkxp-z 1.3.0 con Ruby 1.8.7** dentro de `Game.exe`.

Objetivo del proyecto: que dos amigos puedan **intercambiar Pokémon y combatir** sin servidor pagado.

Estado actual (1-dic-2026):

- Fase 1 hecha: protocolo binario, transporte TCP no bloqueante, sesión con handshake, heartbeat y detección de desconexión en <5 s. **80 tests en verde** en `test/run_all.rb` (Ruby moderno, sin gems, se ejecuta en Linux).
- Kit de instalación en `dist/`: copia `P2P/`, añade una línea a `preloadScript` de `mkxp.json` y guarda copia. Publicado como release v0.1.1.
- **Sin verificar en Windows**: que el juego ejecute el preload y que F7 abra el menú. Es el bloqueo actual.
- La conexión sigue siendo por IP y puerto (`127.0.0.1:45690` o `192.168.x.x:45690`).

## Reglas duras (no las negocies sin demostrar que están mal)

1. **Ruby 1.8.7** dentro del juego: sin `require_relative`, sin keyword args, sin gems, sin `json`, sin hilos para lógica de juego, sin llamadas bloqueantes en el hilo principal.
2. **No hay TLS ni HTTPS.** Los helpers HTTP del juego (`006 - Sockets.rb`) son planos. Ninguna solución que exija TLS en el cliente sirve.
3. **No se repackea `Scripts.rxdata`** salvo con `tools/inject_script.rb`, y nunca se suben assets, DLL, PBS ni partidas al repo.
4. **mkxp-z 1.3.0 solo ejecuta `preloadScript` desde `mkxp.json`** (verificado en `binding/binding-mri.cpp` del tag v1.3.0). No existe carga automática de `preload.rb`. Ese bloque puede estar compilado fuera con `NO_PRELOAD_SCRIPTS`; no hay forma de saberlo mirando el `.exe`.
5. No hagas push a `main`. Trabaja en rama y deja el diff para revisión.

## Parte A — Auditoría de fallos

Busca y demuestra fallos reales, no estilo. Prioridad:

1. **Integración in-game** (`src/p2p_loader.rb`, `src/p2p_preload.rb`, `src/p2p/menu.rb`): ¿el hook de `Graphics.update` sobrevive a `229 - TurboNuevo.rb` y a `062 - Transitions.rb`? ¿`P2POnlineMenu` cumple el contrato de escena que espera el bucle principal (`$scene.main`)? ¿F7/Ctrl+O pueden dispararse dos veces o desde una escena incorrecta? ¿qué pasa si el jugador abre el menú en batalla o con un mensaje abierto?
2. **Compatibilidad Ruby 1.8.7**: cualquier construcción que funcione en 3.3 y falle en 1.8.7 (`String#[]`, `Encoding`, `Hash#key?`, `Array#pack` con directivas nuevas, `Symbol#to_proc`).
3. **Protocolo y sesión**: validación de longitudes, reensamblado de frames partidos, heartbeats perdidos, cierre a medias, doble handshake, códigos de rechazo.
4. **Instalador** (`dist/instalar.bat`, `dist/desinstalar.bat`): rutas con espacios o acentos, `mkxp.json` con comentarios y comas finales, ejecución dos veces, desinstalación con backup, PowerShell ausente.
5. **Núcleo** (`src/p2p/core.rb`): `SO_REUSEADDR`, `connect` sin bloquear, tamaño de buffers, `select` con descriptores inválidos.

Para cada fallo: archivo:línea, por qué falla, cómo reproducirlo, severidad (bloqueante / grave / menor) y parche propuesto. Si no puedes demostrarlo, no lo listes.

## Parte B — Conexión sin fricción

Requisito del dueño, literal: **que los dos jugadores se conecten sin instalar nada, sin abrir puertos y sin escribir una IP**. Un código corto o un enlace, y ya.

Analiza y decide. Como mínimo, evalúa:

- Relay TCP propio con código de sala (el jugador host genera un código; los dos conectan salientes al relay).
- Cualquier servicio público que dé un extremo TCP sin instalar nada en el PC del jugador y sin abrir puertos en su router.
- Señalización por un servicio público + hole punching (y su tasa real de éxito en CGNAT).
- Reutilizar el HTTP plano del juego para un rendezvous.

Descarta con motivo lo que no cumpla las tres condiciones. **Si la conclusión honesta es que hace falta un relay alojado en algún sitio, dilo y diseña ese relay**: dónde vive, cuánto cuesta, cómo se despliega, qué pasa si se cae. No inventes una solución mágica para contentar al dueño.

Entrega: arquitectura elegida, protocolo exacto (mensajes y estados), cambios concretos en el cliente y en el menú, plan de pruebas con criterios de aceptación, y riesgos.

## Entregable

Un único mensaje con: (1) tabla de fallos encontrados, (2) diseño de conexión con la decisión y su justificación, (3) diff o parches propuestos, (4) pruebas ejecutadas con su salida real, (5) qué queda pendiente de probar en Windows.

## Criterios de aceptación

- `test/run_all.rb` sigue en verde después de tus cambios.
- Cada afirmación sobre el motor del juego cita archivo y línea de los scripts extraídos.
- Ningún cambio toca assets, DLL, PBS, partidas ni `Scripts.rxdata`.
- El diseño de conexión se puede implementar sin pedirle al jugador que instale nada.
