# Roadmap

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

## Fase 1 — Sesión

- [ ] Loader externo `P2P/*.rb`.
- [ ] Handshake con versión/hash.
- [ ] Heartbeat y desconexión.
- [ ] Menú mínimo: crear sala / unirse por IP.
- [ ] Logs de red en un archivo.

## Fase 2 — Intercambios

- [ ] Menú de trade y selección de Pokémon.
- [ ] Serialización y validación.
- [ ] Confirmación en dos fases.
- [ ] `pbStartTrade` con ID/OT correctos.
- [ ] Guardado y backup.
- [ ] Prueba con dos instancias.

## Fase 3 — Batalla link MVP

- [ ] Crear `PokeBattle_Battle` con parties remotas.
- [ ] PRNG compartido.
- [ ] `pbOwnedByPlayer?` para el lado local.
- [ ] Elecciones por red en `pbCommandPhase`.
- [ ] Cambios para el lado remoto.
- [ ] Hash de estado y detección de desync.
- [ ] Fin de batalla y vuelta al mapa.
- [ ] Singles, sin objetos.

## Fase 4 — Pulido

- [ ] Objetos en batalla.
- [ ] Mega evolución.
- [ ] Batallas dobles.
- [ ] Espejar la escena para que cada jugador se vea abajo.
- [ ] Reconexión.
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
