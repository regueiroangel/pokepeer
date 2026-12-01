# Herramientas

## extract_scripts.rb

Extrae `Data/Scripts.rxdata` a archivos `.rb` y genera un índice.

    ruby tools/extract_scripts.rb "RUTA/Data/Scripts.rxdata" "salida/scripts"

## inject_script.rb

Inserta (o reemplaza) un script antes de `Main` en `Scripts.rxdata`. Hace backup `.bak` la primera vez.

    ruby tools/inject_script.rb "RUTA/Data/Scripts.rxdata" "P2P Loader" "ruta/loader.rb"

Para eliminar un script por nombre:

    ruby tools/inject_script.rb "RUTA/Data/Scripts.rxdata" "P2P Loader" --remove

## net_smoke_test.rb + peer_smoke.js

Prueba el núcleo P2P dentro de mkxp-z:

1. Copia `core.rb` y `net_smoke_test.rb` a una carpeta con `Game.exe` y las DLLs.
2. Crea un `mkxp.json` con `"customScript": "test.rb"`.
3. Arranca `peer_smoke.js` con Node.
4. Arranca `Game.exe`.
5. Lee `result.txt` y `peer_log.txt`.

Resultado esperado: el juego conecta como cliente, recibe una respuesta, acepta una conexión como servidor y responde.

## live_udp_test.rb (red real, Windows)

Prueba el enlace por código con sockets UDP **reales** de Windows (ws2_32 por `Win32API`, sin `FakeWinsock`), cargando `src/p2p/*.rb` tal cual. Hay que pasarla después de cada cambio en `link.rb`, `crypto.rb`, `core.rb` o `session.rb`.

    ruby tools/live_udp_test.rb           # ~50 s, solo loopback
    ruby tools/live_udp_test.rb --stun    # además STUN real contra Internet y tipo de NAT

Usa Ruby **1.8.7 i386-mingw32** (el mismo Ruby de 32 bits que lleva el juego), por ejemplo `ruby-1.8.7-p374-i386-mingw32`. Comprueba:

- hole punching en loopback, cifrado y handshake de dos `Session` (nombre y versión del mod del otro),
- caída del otro lado sin `BYE`: el enlace pasa a «reconectando» a los ~4 s y la sesión se cierra a los ~29 s (3,5 s + 25 s de ventana),
- un frame de 1.005 B pasa y uno de 1.200 B se rechaza (`MAX_FRAME` 1.100),
- con `--stun`: los STUN responden, tipo de NAT y código de sala con dirección pública (la IP se muestra recortada),
- coste del bombeo por frame y de cifrar/descifrar 120 B, 1.100 B y 13.000 B.

Termina con `LIVE OK` (código de salida 0) o `LIVE FALLOS: N`. El detalle de los enlaces queda en `tools/live_udp_test.log` (ignorado por git).

## link_real_check.rb (red real, Linux/macOS)

Lo mismo con sockets de Ruby en vez de `Win32API`, para Linux/macOS (Ruby >= 1.9): `ruby tools/link_real_check.rb`.

## ingame_trade_test.rb + ingame_shots.ps1 (intercambio dentro del juego real)

Prueba del intercambio con **dos instancias del juego en el mismo PC**, conectadas por LAN en `127.0.0.1`. Solo para pruebas: no va en el kit.

1. Copia el juego dos veces (por ejemplo `analysis\tradetest_a` y `analysis\tradetest_b`) y pon en cada `Game.ini` un `Title` distinto (`Pokemon Z TradeA`, `Pokemon Z TradeB`): el juego guarda en `Partidas guardadas\<Title>`, así que **nunca toca la partida del jugador**. Pon en cada carpeta de guardado una partida de prueba como `Game.rxdata`.
2. En cada copia: `P2P\` con los `.rb` de `dist/P2P`, `ingame_trade_test.rb` junto a `Game.exe` y en `mkxp.json` `"preloadScript": ["P2P/p2p_preload.rb", "ingame_trade_test.rb"]`.
3. `autotest.cfg` junto a `Game.exe`: en una `role=host`, `slot=0`; en la otra `role=guest`, `name=Luis`, `slot=1` (el invitado se renombra y cambia los `personalID` de su copia para no tener clones). Opcional: `drop=prepared` (corta tras el PREPARADO) o `reconnect=1` (vuelve a conectar y reconcilia).
4. Abre los dos `Game.exe` y, a la vez, `powershell -File tools\ingame_shots.ps1 -Out <carpeta> -Count 40 -Every 3` para las capturas.

Cada copia carga su partida sin título, comprueba `PokemonCodec.check` con **todos** sus Pokémon (equipo y PC), conecta, hace el intercambio con el flujo real (`Flow` + `GameAdapter` + pantallas del juego; solo elegir y aceptar son automáticos, y C se pulsa sola durante la animación) y deja el resultado en `P2P\autotest.log` (equipo antes y después, diarios, copias y la partida guardada).
