# PokePeer - kit de instalacion para Pokemon Z v2.18

PokePeer anade un menu Online a tu copia de **Pokemon Z v2.18**. Dos jugadores pueden crear una sala y conectarse directamente entre si (peer a peer), sin servidor de juego y sin pagar nada.

Este kit **no necesita Ruby** y **no repackea** `Data/Scripts.rxdata`. Solo copia una carpeta `P2P\` y anade una linea a `mkxp.json`.

## Requisitos

- Una copia **legal** de **Pokemon Z v2.18** que ya arranque y funcione en tu PC.
- **Windows 10 u 11**.
- Los dos jugadores deben tener la **misma version del juego (v2.18)** y la **misma instalacion** (mismo hash de datos). Si uno tiene datos distintos, la conexion se rechaza.
- Para jugar por Internet conviene **Tailscale** (gratuito). En LAN no hace falta nada mas.

## Instalar

1. Descomprime este kit en cualquier carpeta (por ejemplo, en tu Escritorio). Veras `instalar.bat`, `desinstalar.bat`, este `README.md` y la carpeta `P2P\`.
2. Haz **doble clic en `instalar.bat`**.
3. Cuando lo pida, **arrastra la carpeta del juego** sobre la ventana y pulsa Enter. Tambien puedes escribir la ruta a mano (por ejemplo `C:\Juegos\Pokemon Z v2.18`) y pulsar Enter.
4. Espera a que aparezca **INSTALADO**. El instalador:
   - copia `P2P\*` junto a `Game.exe` (no borra nada tuyo),
   - guarda `mkxp.json.p2p.bak` como copia de seguridad (una sola vez),
   - anade `"P2P/p2p_preload.rb"` a la clave activa `preloadScript` de `mkxp.json`.
5. Abre `Game.exe` desde la carpeta del juego.

Si te sale un aviso de SmartScreen o de tu antivirus, elige **Permitir / Ejecutar de todos modos** solo si descargaste el kit de una fuente de confianza.

## Jugar

1. Abre `Game.exe` y **carga tu partida**.
2. Estate **en el mapa** (el menu no se abre desde la batalla ni desde la pantalla de titulo).
3. Pulsa **F7** para abrir el menu Online. **F8 es del turbo**, no lo uses para esto.
4. En el PC que hace de servidor elige **Crear sala**. En esta fase el host escucha siempre en el puerto **45690**.
5. En el otro PC elige **Unirse por IP:puerto** y escribe la direccion con ese puerto, por ejemplo `192.168.1.10:45690`.
6. Cuando conecten, el menu muestra `estado: connected` y el nombre del otro entrenador. Todo queda registrado en `P2P\p2p.log`.

Para salir limpiamente, pulsa F7 y elige **Salir** en ambos juegos.

## Jugar en LAN (misma red)

1. Los dos PCs deben estar en **la misma red** (mismo WiFi o mismo router).
2. En el PC que crea la sala abre `cmd` y escribe `ipconfig`. Copia su **IPv4** (por ejemplo `192.168.1.10`). No uses `127.0.0.1` entre PCs distintos: eso solo apunta al propio equipo.
3. El otro PC se une con `IP:45690`, por ejemplo `192.168.1.10:45690`.
4. Si no conecta, permite `Game.exe` en el **Firewall de Windows** para **redes privadas** (Panel de control -> Firewall de Windows -> Permitir una aplicacion).
5. El puerto es **45690**. Si esta ocupado, cierra el programa que lo este usando antes de crear la sala.

## Jugar por Internet con Tailscale

Tailscale crea una red privada virtual gratuita entre tus equipos, sin abrir puertos ni tocar el router.

1. Instala **Tailscale** en ambos PCs (https://tailscale.com/download) e inicia sesion en la **misma cuenta / tailnet**.
2. Comprueba que ambos equipos aparecen como conectados en la app de Tailscale.
3. En el PC que crea la sala, copia su IP de Tailscale: empieza por **100.** (por ejemplo `100.74.12.5`). La ves en la app o con `ipconfig` (adaptador `Tailscale`).
4. El otro PC se une con `100.74.12.5:45690`.
5. No hace falta abrir puertos en el router ni usar la IP publica de tu ISP.

Si algo no conecta, revisa que el host tenga la sala creada y que ambos PCs sigan conectados a la tailnet.

## Problemas frecuentes

- **F7 no abre el menu.**
  - Abre `P2P\p2p.log` dentro de la carpeta del juego: ahi estan los errores.
  - Comprueba que `mkxp.json` contiene la linea `"preloadScript": ["P2P/p2p_preload.rb"]` (o que esa entrada esta dentro de la clave `preloadScript`).
  - Comprueba que `P2P\p2p_preload.rb` y los demas `.rb` estan junto a `Game.exe`.
  - Si `P2P\p2p.log` no existe despues de abrir el juego, mkxp no ejecuto el preload. Usa la via alternativa de inyeccion en `Scripts.rxdata` que explica el README del repositorio (esa via si requiere Ruby).
- **Se rechaza la conexion / dice version o hash distinto.**
  - Los dos deben tener **Pokemon Z v2.18** y la **misma instalacion** (mismos datos). Copia la carpeta del juego completa en ambos PCs.
- **No conecta en LAN.**
  - Usa la IPv4 real (`ipconfig`), no `127.0.0.1` ni la IP de Tailscale.
  - Permite `Game.exe` en el Firewall de Windows en **redes privadas**.
- **No conecta por Tailscale.**
  - Ambos PCs deben estar en la misma tailnet y conectados. Usa la IP `100.x.y.z`, no la IP local `192.168.x.x`.
- **El puerto 45690 esta ocupado.**
  - Cierra el programa que lo esta usando (o reinicia el PC) y vuelve a crear la sala. El host usa siempre 45690 en esta fase.
- **Windows bloquea el .bat (SmartScreen / antivirus).**
  - Solo si el kit viene de una fuente de confianza: **Mas informacion -> Ejecutar de todos modos**.
- **El juego no arranca despues de instalar.**
  - Ejecuta `desinstalar.bat` para volver atras y comprueba que tu copia del juego funcionaba antes.

## Desinstalar

1. Haz doble clic en `desinstalar.bat` en la carpeta del kit.
2. Arrastra la carpeta del juego o escribe su ruta, como en la instalacion.
3. Si existe `mkxp.json.p2p.bak`, se restaura `mkxp.json` desde esa copia y el backup se conserva como `mkxp.json.p2p.restaurado` (no se borran tus datos).
4. Si no hay backup, se quita solo la entrada `P2P/p2p_preload.rb` y se dejan intactas las demas claves de `mkxp.json`.
5. Pregunta si quieres borrar la carpeta `P2P\`. **Por defecto responde que NO**: solo se borra si escribes `S`.

Puedes ejecutar ambos `.bat` las veces que quieras: no duplican la entrada ni sobrescriben un backup anterior.

## Que incluye el kit

- `instalar.bat` y `desinstalar.bat`.
- `P2P\core.rb`, `P2P\protocol.rb`, `P2P\transport.rb`, `P2P\session.rb`, `P2P\runtime.rb`, `P2P\menu.rb`, `P2P\p2p_loader.rb` y `P2P\p2p_preload.rb`: solo codigo Ruby de PokePeer.
- No se toca el `preload.rb` propio del juego: sigue como estaba.

## Lo que NO incluye el kit

- El juego, sus assets, gráficos, audio, mapas ni datos PBS.
- `Scripts.rxdata` ni ningun script original del juego (no se repackea nada).
- DLLs, `.exe`, partidas guardadas ni logs de partidas.
- Ruby portable ni ningun instalador de Ruby.

El juego original se queda en tu PC. Este kit solo anade archivos junto a `Game.exe` y una linea en `mkxp.json`.

## Aviso legal

Proyecto privado de fan, sin animo de lucro. Pokemon y sus nombres son propiedad de Nintendo, Game Freak y Creatures. Pokemon Z pertenece a Eric Lostie y sus colaboradores. No se redistribuyen assets ni codigo del juego. Usa solo tu propia copia legal del juego.


