# Arquitectura técnica

## Objetivo

Añadir **intercambios** y **batallas link** a Pokémon Z sin servidor central de juego, manteniendo el motor de batalla existente y minimizando parches sobre el código original.

## Principios

- **No reescribir Pokémon Essentials.** Reutilizar `PokeBattle_Battle`, `pbStartTrade` y la escena existente.
- **No bloquear el juego.** Sockets no bloqueantes y bombeo desde `Scene_Map#update` o bucles de espera con `Graphics.update`.
- **Ruby 1.8.7.** Sin gems, sin `require_relative`, sin hilos para la lógica del juego.
- **Todo parche es reversible.** Backup de `Scripts.rxdata` y scripts externos cargados por un loader.
- **Misma versión en ambos clientes.** Handshake con versión y hash de datos.

## Capas

### 1. Transporte — `src/p2p/core.rb` (hecho)

- Win32API + `ws2_32`.
- TCP no bloqueante.
- `P2P::Server` y `P2P::Connection`.
- Framing: `[4 bytes longitud][1 byte tipo][payload]`.
- `poll` devuelve mensajes; `send_message` encola y envía.
- Probado como cliente y servidor.

### 2. Sesión — pendiente

- Handshake: protocolo, versión del juego, hash de datos, nombre, trainer ID, `trainertype`, género.
- Heartbeat y detección de desconexión.
- Código de sala opcional.
- Límite de tamaño de mensaje.

### 3. Juego — pendiente

- `presence.rb`: mapa, posición, dirección, charset.
- `trade.rb`: oferta, confirmación, aplicación, guardado.
- `battle.rb`: creación de batalla, semilla, elecciones, hash de estado.

## Protocolo (propuesta)

| Tipo | Nombre | Dirección | Payload |
|---|---|---|---|
| 1 | HELLO | C↔S | versión, juego, hash, jugador |
| 2 | WELCOME | S→C | sesión, host |
| 3 | REJECT | S→C | motivo |
| 10 | POS | C↔S | map_id, x, y, dir, charset |
| 11 | CHAT | C↔S | texto |
| 20 | TRADE_OFFER | C↔S | Pokémon serializado + resumen |
| 21 | TRADE_ACCEPT | C↔S | ok |
| 22 | TRADE_CANCEL | C↔S | motivo |
| 23 | TRADE_COMMIT | C↔S | ok |
| 30 | BATTLE_CHALLENGE | C↔S | reglas, party, trainer |
| 31 | BATTLE_ACCEPT | C↔S | party, trainer |
| 32 | BATTLE_SEED | S→C | semilla |
| 33 | BATTLE_CHOICE | C↔S | turno, battler, acción, índice, objetivo |
| 34 | BATTLE_HASH | C↔S | turno, hash |
| 35 | BATTLE_END | C↔S | resultado |
| 90 | PING | C↔S | timestamp |
| 91 | PONG | C↔S | timestamp |

El payload puede empezar como texto o `Marshal`; para producción conviene un serializador con lista blanca.

## Intercambios

Flujo:

1. Ambos jugadores abren el menú de trade.
2. Cada uno elige un Pokémon.
3. Se envía `Marshal.dump(pokemon)` + metadatos.
4. Cada cliente muestra el Pokémon recibido y pide confirmación.
5. Confirmación bidireccional.
6. Se aplica `pbStartTrade`.
7. Se guarda la partida.

Puntos a corregir en el código original:

- `pbStartTrade` llama a `setForeignID`, que inventa un ID aleatorio. Hay que fijar el ID/OT reales del jugador remoto.
- `pbStartTrade` pasa `trainerGender` como `trainertype` al constructor. Para online conviene pasar un `trainertype` válido.
- Evitar duplicación: confirmación en dos fases y log de trade.

## Batallas link (MVP)

Modelo recomendado: **lockstep con orientación del host**.

- Host = índice 0 (abajo).
- Invitado = índice 1 (arriba).
- Ambos simulan la misma batalla.
- Solo se intercambian elecciones.
- Semilla compartida para `pbRandom`/`pbAIRandom`.
- Hash de estado al final de cada turno.

Ventajas:

- Se reutiliza toda la lógica de batalla.
- Poco tráfico.
- Las animaciones corren en ambos clientes.

Costes:

- El invitado juega “como jugador 2” hasta que se espeje la escena.
- Hay que parametrizar el menú de cambios para el lado remoto.
- Hay que detectar desincronización.

### Hooks

- `pbOwnedByPlayer?`: devolver `true` solo para el lado local.
- `pbCommandPhase`: sustituir `pbChooseEnemyCommand` por espera de red en el lado remoto.
- `pbSwitchInBetween` / `pbSwitchPlayer` / `pbSwitch`: soportar el lado remoto.
- `pbRandom` / `pbAIRandom`: PRNG compartido.
- `pbStartBattleCore`: mensajes de intro/outro neutros para link.
- `pbGainEXP`, dinero y bolsa: desactivados con `internalbattle=false` en la v1.

### Desincronización

- Hash de estado por turno: HP, estados, boosts, clima, campo, PP, etc.
- Si difiere: mensaje, fin de batalla y log.
- Evolución futura: host autoritativo que envía estado/eventos al invitado.

## Red

- LAN: directo.
- Internet: UPnP o puerto abierto; si no, Tailscale/ZeroTier.
- CGNAT: relay comunitario.
- Sin cifrado propio: usar Tailscale/WireGuard para Internet o añadir TLS más adelante.

## Seguridad

- `Marshal.load` de datos remotos es peligroso. Para producción, serializador con lista blanca.
- Validar species, nivel, movimientos, habilidad, objeto, IVs/EVs.
- El host puede validar la party del invitado, pero no hay anti-cheat fuerte en P2P.
- Código de sesión para evitar conexiones accidentales.
