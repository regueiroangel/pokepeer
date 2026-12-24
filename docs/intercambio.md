# Intercambio de Pokémon (Fase 2)

Código: `src/p2p/trade.rb` (protocolo, máquina de estados, diario, commit y recuperación; lógica pura) y `src/p2p/trade_ui.rb` (flujo del menú, adaptador del juego y pantallas). Base común con el combate: `src/p2p/pokemon_codec.rb` y los blobs de `src/p2p/session.rb` (ver `docs/architecture.md`, «Base común»).

## Cómo lo ve el jugador

1. Los dos se conectan (código, LAN o IP) y eligen **Intercambiar** en el menú Online.
2. Cada uno elige un Pokémon en la pantalla del equipo del propio juego (`PokemonScreen#pbChooseAblePokemon`, `134 - PScreen_Party.rb:1146`).
3. Cuando llega la oferta del otro se ve un resumen (especie, nivel, mote, shiny, EO e ID, objeto, naturaleza, habilidad y movimientos) con cuatro opciones: **Aceptar**, **Ver sus datos** (la pantalla de datos del juego, `135 - PScreen_Summary.rb:1159`), **Cambiar mi Pokémon** y **Cancelar**.
4. Cuando los dos aceptan, se cierra el intercambio (abajo), se guarda la partida con copia previa y sale la animación del juego (`PokemonTradeScene`, `147 - PScreen_Trading.rb:28/157/143`), con la evolución por intercambio si toca.
5. Mientras se espera al otro, **B** cancela (salvo en el cierre, cuando ya no se puede echar atrás).

Si el otro ofrece algo mientras tú estás en el menú Online, sale un aviso: «Ana te ofrece a Pikachu. Elige Intercambiar para verlo.»

## Reglas y rechazos

| Caso | Qué pasa |
|---|---|
| El Pokémon elegido es tu único Pokémon sano (no huevo, PS > 0) | «es tu unico Pokemon sano: te quedarias sin ninguno para luchar»; eliges otro. |
| Huevo | No se puede ofrecer; si llega uno, se rechaza («los huevos no se pueden intercambiar»). |
| Pokémon oscuro | Igual que el huevo. |
| Variable del Pokémon fuera de la lista blanca | No se manda: «este Pokemon no se puede mandar: campo @x no soportado». |
| Añil: Pokémon por encima del tope de nivel de quien lo recibe | Se rechaza con el motivo; al recibirlo perdería niveles. |
| Añil: Pokémon caído en el Nuzlocke, o que el juego no deja intercambiar | No se puede ofrecer. |
| Especie, movimiento u objeto que no existe en tu juego, nivel fuera de 1-100, PP/PS/EVs imposibles | La oferta se rechaza en tu lado y el otro ve el motivo: «tu Pokemon no vale en el juego de Luis: el objeto 650 no existe en este juego». |
| El otro cancela, rechaza o cambia de Pokémon | Se ve el motivo; si cambia, hay que revisar y aceptar otra vez (se acepta exactamente el par de Pokémon visto: `TRADE_ACCEPT` lleva el hash de las dos ofertas). |
| Desconexión antes del cierre | «Se perdio la conexion con Luis. No se ha intercambiado nada.» |
| Error inesperado | Se cancela (si aún se puede), el menú sigue y la traza queda en `P2P\p2p.log`. |

Todo queda en `P2P\p2p.log` con el prefijo `P2P Trade`.

## Protocolo (tipos 20-29)

| Tipo | Nombre | Contenido |
|---|---|---|
| 20 | `TRADE_OFFER` | blob por `send_bulk`: `nonce` + Pokémon codificado (`PokemonCodec`, ~230 B) |
| 21 | `TRADE_ACCEPT` | `trade` (nonce del anfitrión-nonce del invitado), hash de mi oferta, hash de la suya |
| 22 | `TRADE_CANCEL` | nonce de mi oferta (o vacío) y motivo; uno de una oferta anterior se ignora |
| 23 | `TRADE_COMMIT` | `trade` y paso: 1 PREPARADO, 2 ADELANTE, 3 HECHO |
| 24 | `TRADE_RECOVER` | `trade`, estado, pregunta (1) o respuesta (0) |

Se registran con `Protocol.register` en `trade.rb`; `protocol.rb` solo tiene las constantes. Los mensajes llegan por el buzón de la sesión (`Session#take`), así que no se mezclan con los del combate.

## Confirmación en dos fases

El **anfitrión** coordina. Nadie aplica nada hasta que el anfitrión ha **decidido y guardado**.

```
Invitado                                   Anfitrión
   | -- OFFER / ACCEPT ---------------------- |   (los dos, en cualquier orden)
   |   diario "preparado" (los 2 Pokémon)     |
   | -- COMMIT 1 PREPARADO -----------------> |
   |                                          |   diario "decidido"
   |                                          |   aplica, copia la partida, pbSave
   |                                          |   diario "guardado"
   | <------------------------ COMMIT 2 ADELANTE
   |   aplica, copia la partida, pbSave       |   animación
   |   diario cerrado (historial: hecho)      |
   | -- COMMIT 3 HECHO ---------------------> |
   |   animación                              |   diario cerrado (historial: hecho)
```

- **Aplicar es idempotente** (`Trader#apply`): busca los dos Pokémon por su identidad (`PokemonCodec.identity`: `personalID`, ID y nombre del EO; no cambia al evolucionar ni con el mote) en el equipo y en el PC. Si el recibido ya está y el dado no, no hace nada; si el dado está, lo sustituye en su sitio; si el dado ya no está (se liberó o se cambió), el recibido entra en el equipo o, si está lleno, en el PC.
- El Pokémon recibido **conserva su EO, su ID y el sexo del EO**. No se usa `pbStartTrade`, que pone como EO al otro jugador con un ID inventado (`setForeignID`, `147 - PScreen_Trading.rb:185-192`). Sí se marca como intercambiado (`obtainMode = 2`, como `147:203`) y se registra en la Pokédex (`$Trainer.seen/owned` y `pbSeenForm`, `172 - PSystem_Utilities NUEVO.rb:1902`).
- La **evolución por intercambio** la hace la propia escena del juego al terminar (`pbEndScreen` → `pbTradeCheckEvolution`, `147:143-152`). Si evoluciona, se registra y se guarda otra vez.
- **Guardado con copia previa** (`GameAdapter#save!`): antes de guardar se copia la partida actual a `P2P\copias\<archivo>.AAAAMMDD-HHMMSS.bak` (se guardan las 10 últimas). En Z se usa `pbSave` y la ranura `$game_variables[99]` (`143 - PScreen_Save.rb:160`). En Añil se usa `Game.save` (la ranura activa de Multi Save) y `SaveData.get_full_path`; el adaptador de `src/p2p/anil.rb` sustituye ambos métodos.
- Si el anfitrión **no puede guardar**, deshace en memoria, anula su diario y cancela: el invitado aún no ha aplicado nada (espera ADELANTE) y anula el suyo.
- Si el invitado no puede guardar, el intercambio queda hecho en memoria y su diario sigue pendiente; se le pide que guarde. Si cierra sin guardar, se completa solo al reconectar.

## Qué pasa si se cae la conexión (o se cierra el juego)

| Momento | Estado | Resultado |
|---|---|---|
| Antes de que los dos acepten | — | No pasa nada; se avisa. |
| Aceptado, sin PREPARADO | sin diarios | No pasa nada. |
| PREPARADO enviado, el anfitrión no lo recibe | invitado «preparado» | El invitado conserva su Pokémon. Al reconectar, el anfitrión responde «desconocido» y el invitado anula. |
| El anfitrión decidió y guardó, ADELANTE perdido | anfitrión «guardado», invitado «preparado» | **Caso límite** (abajo). Al reconectar, el invitado aplica y guarda, y los dos cierran. |
| El anfitrión decidió y se cerró el juego antes de guardar | anfitrión «decidido» | Al reconectar, el anfitrión vuelve a aplicar (idempotente) y guarda; el invitado aplica. |
| El invitado recibió ADELANTE y se cerró antes de guardar | invitado «preparado» | Al reconectar, aplica (idempotente) y guarda. |
| El invitado guardó y su HECHO se perdió | anfitrión «guardado» | Al reconectar, el invitado responde «hecho» (historial) y el anfitrión cierra. |

Todo esto lo prueban `test/test_trade.rb` (cada punto, con `crash!`: el juego vuelve a lo último guardado) y `test/test_trade_flow.rb` (el flujo completo con caídas).

### Caso límite y mitigación

Con dos máquinas y una red que puede cortarse no existe un cierre atómico perfecto (problema de los dos generales). Aquí la ventana es: **el anfitrión ya ha guardado el intercambio y el ADELANTE no llega al invitado**. Mientras no se vuelvan a conectar:

- el anfitrión ya tiene el Pokémon del invitado (y ya no tiene el suyo);
- el invitado todavía tiene el suyo (que el anfitrión ya tiene también) y no ha recibido el del anfitrión.

Mitigación:

1. **Diario en disco** en `P2P\intercambios\pendiente-<trade>.txt` (texto `clave=valor`, los Pokémon en hexadecimal, escritura con `.tmp` + renombrar). El del invitado guarda **los dos Pokémon**, así que puede completar el intercambio sin el otro.
2. **Reconciliación automática** (`TRADE_RECOVER`) la siguiente vez que se conectan **los mismos dos jugadores** (mismo nombre e ID del otro) con la **misma partida** (mismo ID propio y ranura de guardado): cada uno pregunta por sus pendientes y actúa según la respuesta (tabla de arriba). Se hace mientras el menú Online está abierto (en un punto seguro, nunca en mitad de un combate o un mensaje) y al abrir Intercambiar; el jugador ve un mensaje («Se completo el intercambio pendiente con Ana y se guardo la partida»).
   Al abrir Intercambiar se espera hasta 5 s la respuesta del otro antes de elegir Pokémon.
3. **El Pokémon comprometido no se puede ofrecer** a nadie mientras su diario siga en «preparado» o «decidido» (`Trader#promised`): el otro puede tenerlo ya, y ofrecerlo otra vez lo duplicaría.
4. **Historial** en `P2P\intercambios\historial.txt` (últimas 200 líneas) para responder «hecho» o «anulado» aunque el diario ya no exista.
5. El invitado ve al cortarse: «Por ahora conservas tu Pokémon. El intercambio queda pendiente: se completará o se anulará solo la próxima vez que te conectes con Ana.»

Riesgos que quedan:

- Si **nunca** se vuelven a conectar, el caso límite se queda así (un Pokémon repetido y otro sin entregar). Los dos diarios lo dejan escrito.
- Si alguien **borra `P2P\intercambios`** o cambia de instalación, se pierde lo pendiente; un invitado «preparado» al que el anfitrión responde «desconocido» anula (lo correcto si el anfitrión nunca decidió, pero no si decidió y perdió su diario).
- `pbSave` escribe encima del archivo; si el juego se cierra **durante** la escritura, la partida puede quedar dañada. Por eso se copia antes a `P2P\copias`.

## Archivos

| Ruta | Qué es |
|---|---|
| `P2P\p2p.log` | Todo el intercambio (`P2P Trade ...`), con motivos de rechazo y errores. |
| `P2P\intercambios\pendiente-*.txt` | Intercambios a medias por reconciliar. No borrar. |
| `P2P\intercambios\historial.txt` | Intercambios cerrados (hecho/anulado). |
| `P2P\copias\*.bak` | Copia de la partida antes de cada guardado del intercambio (10 últimas). |

## Pruebas

- `test/test_pokemon_codec.rb`, `test/test_bulk.rb`, `test/test_link_bulk.rb`: base común (códec, trozos, enlace con pérdida y desorden).
- `test/test_trade.rb`: reglas, aceptación del par exacto, cancelaciones en cada fase, caídas en cada punto del cierre con el juego cerrado sin guardar, aplicar varias veces, Pokémon movido al PC o liberado, pendientes con otro jugador u otra ranura, diario y textos.
- `test/test_trade_flow.rb`: el flujo completo como anfitrión y como invitado, evolución, B, cancelar/rechazar/cambiar, huecos no válidos, caída tras PREPARADO, HECHO perdido, error inesperado y el menú (`Intercambiar`, `menu_tick`).
- `test/test_api_trade.rb`: cada archivo:línea citado aquí y en el código, contra los scripts reales; y que la lista blanca cubre todas las variables que los scripts asignan al Pokémon.
- Dentro del juego: `tools/ingame_trade_test.rb` + `tools/ingame_shots.ps1` con dos copias del juego (ver `tools/README.md`).
  - **Hecho (parcial):** una copia del juego cargó una partida de prueba y pasó `PokemonCodec.check` a sus Pokémon. Así apareció un fallo que los tests no podían ver: en el Ruby del juego (mkxp-z, 1.8.7 de 32 bits) `2 ** 40` vale 0, el tope de `@timeReceived` quedaba en 0 y se rechazaban **todos** los Pokémon reales. Corregido: el códec no usa potencias (`test_sin_potencias_y_fechas_reales`). Las variables de instancia de esos Pokémon reales están todas en la lista blanca.
  - **Hecho en Z v2.19 y en Añil v4.14**, con dos copias en un mismo PC: conexión, revisión, animación y guardado. En Z también el corte justo después de PREPARADO y la reconciliación al volver a conectar, incluidos tres intercambios en los que los dos juegos se cerraron durante la animación.
