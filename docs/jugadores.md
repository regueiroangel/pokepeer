# PokePeer - guia para jugadores

PokePeer anade un menu Online a **12 fangames hispanos de Pokemon**: Pokemon Z v2.18/v2.19, Pokemon Anil v4.14, Opalo 2.11, Unbreakable Ties 4.9.1, Awakening HD 2.0, Panteon 2.5.3, Reminiscencia 2.3, Iliada 1.2, Consonancia 1.0.0, Compact 1.2.2, Atlas Demo 2 (2.0) y Azabache 2.06. En Z se entra hablando con la recepcionista de cualquier Centro Pokemon; en Anil y en los 10 juegos nuevos se entra pulsando **F7** en el mapa. Dos jugadores pueden crear una sala y conectarse directamente entre si (peer a peer), sin servidor de juego y sin pagar nada. **Los dos deben tener el mismo juego y la misma version**; juegos distintos no conectan entre si.

En Anil y en los juegos nuevos (Essentials v19/v21) estan adaptados sala, codigos, Ctrl+V, intercambio, combate normal y pantalla Online. El **modo aleatorio** solo existe en Z y Anil. Cada jugador ve su Pokemon abajo, tambien quien se une a la sala.

PokePeer **no necesita Ruby** y **no repackea** los scripts ni los assets del juego. Solo copia una carpeta `P2P\` junto al ejecutable y anade una linea a `mkxp.json`.

## Requisitos

- Una copia **legal** de uno de los 12 juegos compatibles que ya arranque y funcione en tu PC.
- **Windows 10 u 11**, o **Linux** (el juego se abre con Wine).
- Los dos jugadores deben tener el **mismo juego y version** (por ejemplo, los dos Z v2.19 o los dos Opalo 2.11) y la **misma instalacion** (mismo hash de datos). Si uno tiene datos distintos, la conexion se rechaza.
- Por Internet: **codigo de sala** (sin instalar nada mas) o **Tailscale** como alternativa. En LAN no hace falta nada mas.

## Instalar

1. Descarga el ZIP de tu sistema desde [Releases](https://github.com/regueiroangel/pokepeer/releases) y descomprimelo.
2. Windows: abre `pokepeer.exe`. Linux: `chmod +x ./pokepeer && ./pokepeer`.
3. Pulsa **Instalar PokePeer** sobre los juegos que detecte (si falta alguno, anade su carpeta a mano). El juego tiene que estar cerrado. El instalador:
   - copia el mod a `P2P\`, junto a `Game.exe` (no borra nada tuyo),
   - guarda `mkxp.json.p2p.bak` como copia de seguridad (una sola vez),
   - anade `"P2P/p2p_preload.rb"` a `preloadScript` sin reescribir el resto de `mkxp.json`.
4. Pulsa **Jugar**.

Si te sale un aviso de SmartScreen o de tu antivirus, elige **Permitir / Ejecutar de todos modos** solo si descargaste PokePeer desde Releases.

## Abrir el menu Online

- **En Pokemon Z:** entra en cualquier **Centro Pokemon** y habla con la **recepcionista** de pelo castano rojizo (mostrador de la izquierda, junto a las flores; es la que ofrece "Recordar movimiento"). Entre sus opciones aparece **Online**: eligela y se abre la pantalla Online, con fondo pixel animado: a la izquierda las opciones (**Combatir**, **Intercambiar**, **Salir**), a la derecha la tarjeta **Enlace** con tu entrenador y el de tu amigo, y arriba el estado de la conexion. Muevete con las flechas, **C** para elegir y **X** para volver al Centro (la conexion sigue abierta; **Salir** la corta). Si la pantalla nueva no pudiera montarse (por ejemplo, si falta la carpeta `P2P\gfx`), el menu sale igual con las ventanas de siempre.
- **En Pokemon Anil y en los 10 juegos nuevos:** no hay recepcionista. Carga la partida y pulsa **F7** en el mapa para abrir la pantalla Online (en Anil, **F8 es del turbo**). El combate esta disponible con `battle_anil.rb`; en el modo aleatorio de Anil cada juego genera el equipo de su jugador. En los juegos nuevos el combate aleatorio aparece como no disponible.

Al combatir, en la eleccion de nivel hay una opcion **No retar**: volver atras (X) ya no manda el reto.

- **Si no hay nadie en el Centro** (hay un tramo de la historia en el que desaparecen los NPC, tambien la recepcionista y el anciano del PC): lee el **Tablon de Misiones** (en la pared del fondo, a la izquierda de donde estaria la recepcionista). Despues del texto el juego pregunta si quieres abrir el menu Online. Si dices que no, ves los encargos como siempre. Funciona en todos los Centros menos uno (mapa 463).
- La primera linea de la ventana de estado dice **la version de PokePeer** (por ejemplo `Online - PokePeer 0.7.0-beta.1`). Los dos jugadores deben tener la misma: si no, la conexion se rechaza y el mensaje dice la version de cada uno.
- **La via normal en Pokemon Z es hablar con la recepcionista del Centro Pokemon.** F7 y Ctrl+O solo abren el menu con `$DEBUG` (modo de pruebas); **F8 es del turbo**. En Anil y en los 10 juegos nuevos, en cambio, **F7** es la tecla normal y abre siempre.

## Jugar por Internet con codigo

Conexion directa entre los dos PCs, cifrada, sin abrir puertos, sin escribir IPs y sin ningun servidor nuestro. Los dos jugadores se pasan **un codigo de ida y uno de vuelta** por WhatsApp/Discord.

1. Los dos: abrid el juego, cargad la partida y abrid el menu Online (en Z, hablad con la recepcionista de un Centro Pokemon; en Anil y en los juegos nuevos, pulsa **F7**).
2. **Anfitrion:** elige **Combatir** o **Intercambiar** (da igual cual: siempre conecta antes). En el submenus elige **Crear sala online**. Sale tu codigo (ya copiado al portapapeles), por ejemplo `K7QM-2DXA-9PRT-...`. Pegaselo a tu amigo por chat. El juego se queda pidiendo el **codigo de vuelta**: deja esa ventana abierta.
3. **Invitado:** con el mismo menu delante, elige lo mismo (**Combatir** o **Intercambiar**) y en el submenus **Unirse online**. Copia el codigo del anfitrion en el chat (vale copiar el mensaje entero: el juego encuentra el codigo dentro) y, con la caja abierta, pulsa **Ctrl+V** (o Mayus+Insert) y Enter. Si lo copiaste antes de abrir la caja, aparece ya pegado. Sale **tu codigo de vuelta** (ya copiado): mandaselo al anfitrion.
4. **Anfitrion:** copia el codigo de vuelta, vuelve al juego, pulsa **Ctrl+V** y Enter.

Si Ctrl+V no pega nada, el juego dice por que al cerrar la caja (portapapeles vacio, no hay ningun codigo en lo copiado, es tu propio codigo o es un codigo de sala cuando se espera el de vuelta). Tambien puedes pulsar Enter con la caja vacia: si el portapapeles tiene el codigo de tu amigo, se usa ese.

Si el anfitrion cierra la ventana del codigo de vuelta sin pegarlo, la sala sigue abierta: elige otra vez **Combatir** (o **Intercambiar**) y en el submenus **Crear sala online**: podra pegar el codigo de vuelta, crear una sala nueva o copiar otra vez su codigo.

Si al elegir **Online** el menu no puede abrirse, el juego lo dice en pantalla y el detalle queda en `P2P\p2p.log`.

Si Windows pregunta si permites a `Game.exe` comunicarse en redes, pulsa **Permitir** (red privada).

**Cuando no conecta:** depende del tipo de red de los dos (algunas redes moviles 4G/5G y algunos routers no lo permiten). El menu dira `no se pudo conectar en 30s (NAT o firewall)`. En `P2P\p2p.log` hay una linea `NAT: ...` de cada jugador: mandadla junto con el resto del log. Alternativa: LAN o Tailscale (abajo).

**Si la conexion se corta un momento** (el WiFi parpadea, el router cambia de puerto): el menu dice `Estado: reconectando... (Ns de 25)` y el juego lo intenta solo con los mismos codigos. Se recupera **solo si los dos jugadores siguen conectados y lo que cambia es la direccion o el puerto**: entonces todo sigue como estaba. Si el otro jugador desaparece, cambia de red (por ejemplo de WiFi a datos moviles) o pasan los 25 segundos, se cierra con `se perdio la conexion y no volvio en 25s... haced codigos nuevos`: hay que crear **codigos nuevos**.

Un codigo de otra version de PokePeer se rechaza al pegarlo, diciendo las dos versiones: instalad los dos la misma.

**Prueba en un solo PC:** copia el juego en dos carpetas, instala PokePeer en las dos y abre los dos `Game.exe`. Haz el paso 2 en uno y el 3 en el otro: conectan por la IP local.

## Intercambiar Pokemon

Con los dos jugadores **conectados** (por codigo, LAN o IP):

1. Los dos elegis **Intercambiar** en el menu Online (si aun no estais conectados, el submenus de conexion os pregunta como: por codigo, LAN o IP).
2. Cada uno elige un Pokemon en la pantalla del equipo de siempre.
3. Cuando llega la oferta del otro ves su resumen (especie, nivel, mote, entrenador original, objeto, naturaleza, habilidad y movimientos) y eliges **Aceptar**, **Ver sus datos** (la pantalla de datos del juego), **Cambiar mi Pokemon** o **Cancelar**. Mientras esperas al otro, **B** cancela.
4. Cuando los dos aceptais, el juego **guarda la partida** (antes hace una copia en `P2P\copias\`) y sale la animacion de intercambio. Si el Pokemon evoluciona por intercambio, evoluciona y se vuelve a guardar.

El Pokemon recibido **conserva su entrenador original y su ID** (no pasa a ser tuyo), se marca como intercambiado y se registra en tu Pokedex.

No se puede intercambiar: tu **unico Pokemon sano**, **huevos** ni **Pokemon oscuros**. Si el Pokemon del otro tiene algo que tu juego no conoce (especie, objeto, movimiento) o datos imposibles, se rechaza y los dos veis el motivo.

**Si se corta la conexion justo al cerrar el intercambio**, no se pierde nada: queda apuntado en `P2P\intercambios\` y **se termina solo la proxima vez que os conecteis los dos** (con la misma partida) y tengais el menu Online abierto. El juego avisa con un mensaje. **No borres la carpeta `P2P\intercambios\`** mientras haya algo pendiente.

Si algo falla, el motivo queda en `P2P\p2p.log` (lineas `P2P Trade`). Para volver atras una partida, en `P2P\copias\` estan las 10 ultimas copias (`Game.rxdata.AAAAMMDD-HHMMSS.bak`): copia la que quieras sobre tu `Game.rxdata` (en `Partidas guardadas\Pokemon Z`) con el juego cerrado.
## Combatir con tu amigo

Combate individual entre los dos, con la pantalla de combate del juego. **Tu equipo no cambia**: no se gana experiencia ni dinero, no se gastan objetos y al terminar tus Pokemon estan exactamente como antes (PS, PP, estado y objetos).

1. Los dos elegis **Combatir** en el menu Online (si aun no estais conectados, el submenus de conexion os pregunta como). Primero se elige **Como estan** o **Todos al mismo nivel** (50 o 100); luego el submenus de conexion. Cuando hay conexion, dice `Reto enviado a ...`.
2. Al otro le sale en el mapa (si tenia el menu abierto, se cierra solo): `X te reta a un combate individual... Aceptas?` (dice el nivel si se eligio uno). Si dice que si, se intercambian los equipos (unos segundos) y empieza el combate en los dos juegos.
3. Cada uno se ve abajo, con el rival arriba. Cada uno elige su accion en su turno; el juego espera a que el otro elija (`Esperando a ...`).

Reglas y avisos:

- **Niveles:** al retar se elige **Como estan**, **Todos a nivel 50** o **Todos a nivel 100**. La eleccion viaja con el reto y el otro la ve en el aviso; se ajusta solo en el combate, la partida de nadie cambia.
- **Equipos:** el que llevas encima (hasta 6, sin huevos), **curado** para el combate. Individual (uno contra uno).
- **Huir = rendirse:** pide confirmacion y el otro gana. **Mochila y Ball** no se pueden usar.
- **Megaevolucion** si tienes el Mega Aro y el Pokemon puede.
- **Quien se ve donde:** cada uno se ve **abajo** con sus Pokemon y al rival arriba, con sus textos en su sitio.
- **Volver atras con B:** en la lista de movimientos, **B** vuelve al menu de accion (y en la pantalla de equipo tambien) mientras no confirmes; nada se manda hasta que eliges del todo.
- **Si el otro tarda:** a los 60 s sale una cuenta atras y a los 120 s puedes **seguir esperando** o **terminar el combate** (no cuenta).
- **Si la conexion se corta un momento,** el combate se queda en pausa (`Reconectando con ...`) y sigue solo al volver (el fondo del combate se queda como estaba). Si se pierde del todo, el combate termina sin tocar tu partida.
- **Desincronizacion:** si los dos juegos dejan de ver lo mismo, el combate se para en los dos (`Desincronizacion en el turno N...`) y no cuenta. Mandad los dos vuestro `P2P\p2p.log`: dice el turno y que parte no coincidia.
- Para cancelar un reto que no te han contestado, elige otra vez **Combatir**.

## Jugar por IP (LAN o Tailscale)

1. Abre el juego, carga tu partida y abre el menu Online (en Z, habla con la recepcionista de un Centro Pokemon; en Anil y en los juegos nuevos, pulsa **F7**).
2. En el PC que hace de servidor elige **Combatir** o **Intercambiar** y en el submenus de conexion **Crear sala LAN**. Escucha en el puerto **45690**.
3. En el otro PC elige tambien **Combatir** o **Intercambiar** y en el submenus **Unirse por IP:puerto**: escribe la direccion con ese puerto, por ejemplo `192.168.1.10:45690`.
4. Cuando conecten, el menu muestra `Estado: conectado (LAN/IP)`, el nombre del otro entrenador y la latencia; y sigue solo con el combate o el intercambio. Todo queda registrado en `P2P\p2p.log`.

Por IP no hay reconexion automatica: si la conexion se corta mas de 4,5 segundos, la sesion se cierra y hay que volver a unirse.

Para salir limpiamente, vuelve a hablar con la recepcionista, elige **Online** y despues **Salir** en ambos juegos.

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

- **La recepcionista no muestra la opcion Online.**
  - Abre `P2P\p2p.log` dentro de la carpeta del juego: debe aparecer `Interpreter#command_101 parcheado` y, al hablar con ella, `recepcionista: opcion Online ofrecida`. Si eliges Online y no se abre, la linea `menu Online descartado` dice por que.
  - Comprueba que `mkxp.json` contiene la linea `"preloadScript": ["P2P/p2p_preload.rb"]` (o que esa entrada esta dentro de la clave `preloadScript`).
  - Comprueba que `P2P\p2p_preload.rb` y los demas `.rb` estan junto a `Game.exe`.
  - Si `P2P\p2p.log` no existe despues de abrir el juego, mkxp no ejecuto el preload. Usa la via alternativa de inyeccion en `Scripts.rxdata` que explica el README del repositorio (esa via si requiere Ruby).
- **Se rechaza la conexion / dice version o hash distinto.**
  - `versiones distintas de PokePeer`: el mensaje dice la version del anfitrion y la del invitado. Tambien dice a quien le falta actualizar: tiene que abrir PokePeer y pulsar **Actualizar todo** (o **Actualizar**). Instalad los dos la misma version.
  - Los dos deben tener el **mismo juego** (Pokemon Z v2.18, Pokemon Z v2.19 o Pokemon Anil v4.14) y la **misma instalacion** (mismos datos). Copia la carpeta del juego completa en ambos PCs.
- **No conecta en LAN.**
  - Usa la IPv4 real (`ipconfig`), no `127.0.0.1` ni la IP de Tailscale.
  - Permite `Game.exe` en el Firewall de Windows en **redes privadas**.
- **No conecta por Tailscale.**
  - Ambos PCs deben estar en la misma tailnet y conectados. Usa la IP `100.x.y.z`, no la IP local `192.168.x.x`.
- **El puerto 45690 esta ocupado.**
  - Cierra el programa que lo esta usando (o reinicia el PC) y vuelve a crear la sala. El host usa siempre 45690 en esta fase.
- **Windows bloquea `pokepeer.exe` (SmartScreen / antivirus).**
  - Solo si viene de Releases: **Mas informacion -> Ejecutar de todos modos**.
- **El juego no arranca despues de instalar.**
  - Pulsa **Quitar PokePeer** para volver atras y comprueba que tu copia del juego funcionaba antes.

## Desinstalar

Abre PokePeer, entra en el juego y pulsa **Quitar PokePeer** (con el juego cerrado). Se quita solo la entrada de `mkxp.json` (tus demas cambios se quedan) y los archivos del mod. Se conservan `p2p.log`, `P2P\intercambios\` y `P2P\copias\`.

## Que anade PokePeer a tu juego

- La carpeta `P2P\`: solo codigo Ruby de PokePeer y el arte propio de la pantalla Online (`P2P\gfx\`).
- Al intercambiar, `P2P\intercambios\` (intercambios pendientes e historial) y `P2P\copias\` (copias de la partida antes de guardar).
- La opcion Online de la recepcionista (y la pregunta del Tablon de Misiones cuando no hay nadie) se anade en memoria mientras juegas: no se modifica ningun mapa ni `Scripts.rxdata`.
- No se toca el `preload.rb` propio del juego.

## Lo que NO incluye PokePeer

- El juego, sus assets, gráficos, audio, mapas ni datos PBS.
- `Scripts.rxdata` ni ningun script original del juego (no se repackea nada).
- DLLs, `.exe`, partidas guardadas ni logs de partidas.
- Ruby portable ni ningun instalador de Ruby.

El juego original se queda en tu PC. PokePeer solo anade archivos junto a `Game.exe` y una linea en `mkxp.json`.

## Aviso legal

Proyecto de fans, sin animo de lucro y no oficial. Pokemon y sus nombres son propiedad de Nintendo, Game Freak y Creatures. Pokemon Z pertenece a Eric Lostie y sus colaboradores. No se redistribuyen assets ni codigo del juego. Usa solo tu propia copia legal del juego.


