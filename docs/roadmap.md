# Roadmap

> Versión objetivo corregida el 30/11/2026: **Pokémon Z v2.18** (el repo decía v2.19 por error).

## Fase 0 — Base (hecha)

- [x] Analizar el juego y la versión de Essentials.
- [x] Extraer `Scripts.rxdata`.
- [x] Inyectar scripts antes de `Main`.
- [x] Probar TCP cliente/servidor dentro del juego.
- [x] Probar UDP y modo no bloqueante.
- [x] Probar HTTP / IP pública.
- [x] Serializar una party con `Marshal`.
- [x] Núcleo P2P con framing (`src/p2p/core.rb`).
- [x] Smoke test del núcleo contra un peer Node.

## Fase 1 — Sesión (código hecho; prueba en Windows pendiente)

- [x] Loader externo `P2P/*.rb` (`src/p2p_loader.rb`, se inyecta antes de `Main`).
- [x] Handshake: versión de protocolo, versión del juego (v2.18), hash de datos, nombre, trainer id, `trainertype` y género; `REJECT` con motivo.
- [x] Heartbeat con `PING`/`PONG` (cada 2 s desde 0.2.0-beta.3); desconexión detectada antes de 5 s (timeout 4,5 s), sin hilos. Enlace directo: reconexión automática durante 25 s.
- [x] Menu mínimo con F7 (F8 está ocupado por el turbo): crear sala / unirse por IP:puerto / salir; bombeo desde `Scene_Map#update`.
- [x] Logs en `P2P/p2p.log`.
- [x] Codec binario con lista blanca y sin `Marshal` (TRADE_*/BATTLE_* solo constantes).
- [x] Suite `test/` sin gems: handshake, PING/PONG, caída < 5 s, rechazo por versión, core con winsock falso.
- [ ] Repetir la prueba con dos instancias reales en Windows (ver `docs/interno/ESTADO.md`).

**Fuera de Fase 1:** no se empieza la batalla ni el trade.

## Fase 1.5 — Kit para un amigo (código hecho; Windows pendiente)

- [x] Vía principal por `preloadScript` de `mkxp.json` (`src/p2p_preload.rb`), sin Ruby ni repack.
- [x] Instalación diferida sin hilos cuando ya existen `Scene_Map`, `Input` y las ventanas.
- [x] Mantener la inyección en `Scripts.rxdata` como alternativa.
- [x] `dist/`: `P2P/` + `instalar.bat` + `desinstalar.bat` + README con LAN y Tailscale.
- [x] Pruebas de preload con clases falsas, regresión del turbo y APIs reales con archivo:línea.
- [ ] Ejecutar el kit y jugar dos instancias reales en Windows.

## Fase 2 — Intercambios (código hecho; falta la prueba entre dos PCs)

Detalle en `docs/intercambio.md`.

- [x] Base común con el combate: `PokemonCodec` (lista blanca, sin `Marshal`) y blobs por trozos en la sesión (`send_bulk`/`take`, tipos 40-41).
- [x] «Intercambiar» en el menú Online y selección con la pantalla del equipo del juego.
- [x] Serialización y validación (especie, movimientos, objetos, nivel, PP, PS, EVs, textos) contra los datos del juego.
- [x] Confirmación en dos fases (el anfitrión decide tras el PREPARADO del invitado), diario en `P2P\intercambios` y reconciliación automática al reconectar.
- [x] Animación `PokemonTradeScene` sin `pbStartTrade`: OT/ID reales, `obtainMode` 2, Pokédex y evolución por intercambio.
- [x] Guardado con copia previa en `P2P\copias`.
- [x] Tests: códec, trozos (también sobre el enlace con pérdida y desorden), máquina de estados, cancelaciones y caídas en cada fase, flujo completo y APIs reales.
- [~] Prueba dentro del juego: el códec con una partida real (hecho; destapó el fallo de `2 ** 40`). Falta el intercambio completo entre dos instancias (`tools/README.md`).
- [ ] Prueba entre dos PCs por Internet.
- [ ] Huevos y Pokémon oscuros (ahora se rechazan).

## Fase 3 — Batalla link MVP (código hecho; prueba en el juego pendiente)

Diseño y pruebas: [`combate.md`](combate.md).

- [x] Reto desde el menú Online («Combatir»), aceptar o rechazar en el mapa, equipos por la base común y semilla de los dos lados.
- [x] Crear `PokeBattle_Battle` con parties remotas (`P2PLinkBattle`, equipos copiados por `PokemonCodec`).
- [x] PRNG compartido (xorshift32) también para los `rand` sueltos del código de batalla.
- [x] Orientación canónica: anfitrión índice 0, invitado índice 1 en los dos juegos (`pbOwnedByPlayer?` sin cambiar: la simulación no se invierte).
- [x] Elecciones por red en `pbCommandPhase`, sin IA para el otro lado.
- [x] Cambios para el lado remoto: sustitutos tras debilitarse (`pbSwitch`) y a mitad de turno (`pbSwitchInBetween`).
- [x] Hash de estado por turno y detección de desync (parte que difiere en el log).
- [x] Fin de batalla, resultado comprobado con el otro y vuelta al mapa sin tocar la partida.
- [x] Huir = rendirse; tiempo límite por turno con aviso; pausa mientras el enlace reconecta.
- [x] Singles, sin objetos de la mochila; megaevolución incluida.
- [ ] Prueba con dos instancias reales del juego.

## Fase 4 — Pulido

- [ ] Objetos en batalla.
- [x] Mega evolución (en la Fase 3).
- [ ] Batallas dobles.
- [ ] Espejar la escena para que cada jugador se vea abajo (la simulación ya es canónica; falta la vista del invitado).
- [x] Reconexión (el combate se pausa durante los 25 s del enlace).
- [ ] Anti-cheat básico.

## Fase 5 — Internet y packaging

- [ ] UPnP.
- [ ] Guía Tailscale/ZeroTier.
- [ ] Instalador/patcher con backup.
- [ ] Pruebas en Windows 10/11 y routers distintos.
- [ ] Documentación para jugadores.

## Fase 6 — Android (investigación)

- [ ] Ver qué runtime usa JoiPlay.
- [ ] Ver si hay `Win32API` o sockets.
- [ ] Decidir si hay camino viable.
