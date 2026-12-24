# PokePeer - kit de instalacion para Pokemon Z v2.18/v2.19 y Pokemon Anil v4.14

PokePeer anade un menu Online a tu copia de **Pokemon Z v2.18/v2.19** (la misma version en los dos PCs) o **Pokemon Anil v4.14** (el juego informa `GAME_VERSION 4.1.1`). En Z se entra hablando con la recepcionista de cualquier Centro Pokemon; en Anil se entra pulsando **F7** en el mapa. Dos jugadores pueden crear una sala y conectarse directamente entre si (peer a peer), sin servidor de juego y sin pagar nada. **Un jugador de Z y otro de Anil no pueden conectarse**, y en Z tampoco pueden hacerlo dos versiones distintas (v2.18 con v2.19).

En Anil estan adaptados sala, codigos, Ctrl+V, intercambio, combate normal (`battle_anil.rb`) y pantalla Online. El **modo aleatorio** en Anil usa el generador del juego en cada lado (no el lockstep de equipos de Z). El espejo de escena del invitado esta desactivado temporalmente desde beta.6 (se colgaba en la fase de ataque); sin espejo el combate avanza y los hashes coinciden, y en beta.8 se probo un combate 3 contra 3 completo con dos instancias en un mismo PC.

Este kit **no necesita Ruby** y **no repackea** `Data/Scripts.rxdata`. Solo copia una carpeta `P2P\` y anade una linea a `mkxp.json`.

## Requisitos

- Una copia **legal** de **Pokemon Z v2.18/v2.19** o **Pokemon Anil v4.14** que ya arranque y funcione en tu PC.
- **Windows 10 u 11**.
- Los dos jugadores deben tener el **mismo juego y version** (los dos Z v2.18, los dos Z v2.19 o los dos Anil v4.14) y la **misma instalacion** (mismo hash de datos). Si uno tiene datos distintos, la conexion se rechaza.
- Por Internet: **codigo de sala** (sin instalar nada mas) o **Tailscale** como alternativa. En LAN no hace falta nada mas.

## Instalar

1. Descomprime este kit en cualquier carpeta (por ejemplo, en tu Escritorio). Veras `instalar.bat`, `desinstalar.bat`, este `README.md` y la carpeta `P2P\`.
2. Haz **doble clic en `instalar.bat`**.
3. Cuando lo pida, **arrastra la carpeta del juego** sobre la ventana y pulsa Enter. Tambien puedes escribir la ruta a mano (por ejemplo `C:\Juegos\Pokemon Z v2.18`) y pulsar Enter.
4. Espera a que aparezca **INSTALADO**. El instalador:
   - copia `P2P\*` junto a `Game.exe` (no borra nada tuyo),
   - guarda `mkxp.json.p2p.bak` como copia de seguridad (una sola vez),
   - anade `"P2P/p2p_preload.rb"` a la clave activa `preloadScript` de `mkxp.json` (desde beta.7 ignora los comentarios al buscarla).
5. Abre `Game.exe` desde la carpeta del juego.

Si te sale un aviso de SmartScreen o de tu antivirus, elige **Permitir / Ejecutar de todos modos** solo si descargaste el kit de una fuente de confianza.

## Abrir el menu Online

- **En Pokemon Z:** entra en cualquier **Centro Pokemon** y habla con la **recepcionista** de pelo castano rojizo (mostrador de la izquierda, junto a las flores; es la que ofrece "Recordar movimiento"). Entre sus opciones aparece **Online**: eligela y se abre la pantalla Online, con fondo pixel animado: a la izquierda las opciones (**Combatir**, **Intercambiar**, **Salir**), a la derecha la tarjeta **Enlace** con tu entrenador y el de tu amigo, y arriba el estado de la conexion. Muevete con las flechas, **C** para elegir y **X** para volver al Centro (la conexion sigue abierta; **Salir** la corta). Si la pantalla nueva no pudiera montarse (por ejemplo, si falta la carpeta `P2P\gfx`), el menu sale igual con las ventanas de siempre.
- **En Pokemon Anil:** no hay recepcionista. Carga la partida y pulsa **F7** en el mapa para abrir la pantalla Online. **F8 es del turbo.** El combate normal esta disponible con `battle_anil.rb`, pero la escena del invitado **no se espeja** desde beta.6 (se colgaba en la fase de ataque): sin espejo avanza con hashes iguales. El modo aleatorio usa el generador local del juego.

Al combatir, en la eleccion de nivel hay una opcion **No retar**: volver atras (X) ya no manda el reto.

- **Si no hay nadie en el Centro** (hay un tramo de la historia en el que desaparecen los NPC, tambien la recepcionista y el anciano del PC): lee el **Tablon de Misiones** (en la pared del fondo, a la izquierda de donde estaria la recepcionista). Despues del texto el juego pregunta si quieres abrir el menu Online. Si dices que no, ves los encargos como siempre. Funciona en todos los Centros menos uno (mapa 463).
- La primera linea de la ventana de estado dice **la version de PokePeer** (por ejemplo `Online - PokePeer 0.5.0-beta.8`). Los dos jugadores deben tener la misma: si no, la conexion se rechaza y el mensaje dice la version de cada uno.
- **La via normal en Pokemon Z es hablar con la recepcionista del Centro Pokemon.** F7 y Ctrl+O solo abren el menu con `$DEBUG` (modo de pruebas); **F8 es del turbo**. En Anil, en cambio, F7 es la tecla normal y abre siempre.

## Jugar por Internet con codigo

Conexion directa entre los dos PCs, cifrada, sin abrir puertos, sin escribir IPs y sin ningun servidor nuestro. Los dos jugadores se pasan **un codigo de ida y uno de vuelta** por WhatsApp/Discord.

1. Los dos: abrid `Game.exe`, cargad la partida, id a un **Centro Pokemon**, hablad con la recepcionista y elegid **Online**.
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

**Prueba en un solo PC:** copia el juego en dos carpetas, instala el kit en las dos y abre los dos `Game.exe`. Haz el paso 2 en uno y el 3 en el otro: conectan por la IP local.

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

1. Abre `Game.exe`, carga tu partida, habla con la recepcionista de un Centro Pokemon y elige **Online**.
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
  - `versiones distintas de PokePeer`: el mensaje dice la version del anfitrion y la del invitado. Instalad los dos el mismo kit.
  - Los dos deben tener el **mismo juego** (Pokemon Z v2.18, Pokemon Z v2.19 o Pokemon Anil v4.14) y la **misma instalacion** (mismos datos). Copia la carpeta del juego completa en ambos PCs.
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
3. Si existe un `mkxp.json.p2p.bak` valido, se restaura `mkxp.json` desde esa copia y el backup se conserva como `mkxp.json.p2p.restaurado` (no se borran tus datos). Desde beta.7 un backup obsoleto **no se restaura**: en ese caso se sigue con el paso 4.
4. Si no hay backup valido, se quita solo la entrada `P2P/p2p_preload.rb` y se dejan intactas las demas claves de `mkxp.json`.
5. Pregunta si quieres borrar la carpeta `P2P\`. **Por defecto responde que NO**: solo se borra si escribes `S`.

Puedes ejecutar ambos `.bat` las veces que quieras: no duplican la entrada ni sobrescriben un backup anterior.

## Que incluye el kit

- `instalar.bat` y `desinstalar.bat`.
- `P2P\core.rb`, `P2P\crypto.rb`, `P2P\link.rb`, `P2P\protocol.rb`, `P2P\transport.rb`, `P2P\session.rb`, `P2P\runtime.rb`, `P2P\menu.rb`, `P2P\ui.rb`, `P2P\npc.rb`, `P2P\pokemon_codec.rb`, `P2P\trade.rb`, `P2P\trade_ui.rb`, `P2P\battle.rb`, `P2P\random_team.rb`, `P2P\battle_engine.rb`, `P2P\battle_hud.rb`, `P2P\p2p_loader.rb` y `P2P\p2p_preload.rb`: solo codigo Ruby de PokePeer, mas la carpeta `P2P\gfx\` con el arte propio de la pantalla Online (15 PNG pequenos).
- Al intercambiar, el kit crea `P2P\intercambios\` (intercambios pendientes e historial) y `P2P\copias\` (copias de la partida antes de guardar).
- La opcion Online de la recepcionista (y la pregunta del Tablon de Misiones cuando no hay nadie) se anade en memoria mientras juegas: no se modifica ningun mapa ni `Scripts.rxdata`.
- No se toca el `preload.rb` propio del juego: sigue como estaba. La comparacion A/B quedo cerrada en beta.7: el unico archivo que se anade es `P2P/p2p_preload.rb` (nunca se activa el `preload.rb` dormido del juego).

## Lo que NO incluye el kit

- El juego, sus assets, gráficos, audio, mapas ni datos PBS.
- `Scripts.rxdata` ni ningun script original del juego (no se repackea nada).
- DLLs, `.exe`, partidas guardadas ni logs de partidas.
- Ruby portable ni ningun instalador de Ruby.

El juego original se queda en tu PC. Este kit solo anade archivos junto a `Game.exe` y una linea en `mkxp.json`.

## Aviso legal

Proyecto de fans, sin animo de lucro y no oficial. Pokemon y sus nombres son propiedad de Nintendo, Game Freak y Creatures. Pokemon Z pertenece a Eric Lostie y sus colaboradores. No se redistribuyen assets ni codigo del juego. Usa solo tu propia copia legal del juego.


