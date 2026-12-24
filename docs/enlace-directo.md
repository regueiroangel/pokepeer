# Enlace directo por código (primera parte, para probar en el juego)

**Objetivo del dueño:** algo tipo Tailscale, sin infraestructura propia, sin abrir puertos, seguro y solo para conectarse a intercambiar o luchar.

## Cómo funciona

| Pieza de Tailscale | Aquí | Archivo |
|---|---|---|
| Servidor de coordinación | Dos códigos que los jugadores se pasan por chat (ida y vuelta), copiados y pegados con el portapapeles de Windows | `src/p2p/link.rb` (`LinkCode`, `Clipboard`), `src/p2p/menu.rb` |
| STUN | STUN público (Google ×2 y Cloudflare): solo responde a la pregunta, no pasa tráfico de la partida | `link.rb` (`Stun`) |
| NAT traversal | Hole punching UDP hacia la IP local y la pública del otro | `link.rb` (`Link#punch_step`) |
| WireGuard | ChaCha20-Poly1305 (RFC 8439) en Ruby puro, con claves derivadas de los secretos de los dos códigos (una por sentido) | `src/p2p/crypto.rb` |
| Relay de respaldo (DERP) | **No hay** (sin infraestructura). Si los dos NAT son difíciles, no conecta | — |

Encima va una capa fiable y ordenada (acuse acumulativo, retransmisión cada 300 ms, ventana de 256) y, sobre ella, la sesión de siempre (`HELLO`/`WELCOME`/latido cada 2 s).

Contenido cifrado de cada paquete (`link.rb`, constantes de `Link`):

| Tipo | Contenido | Para qué |
|---|---|---|
| `PUNCH` | `[flags]` | Hole punching, keepalive y sondeo de reconexión. `WANT_REPLY` pide respuesta; `RECONNECTING` avisa de que el que lo manda no oye al otro |
| `DATA` | `[ack 4][id 4][frame]` | Un frame de la sesión. `ack` es el primer id que aún no ha llegado: **el acuse viaja dentro de los datos** |
| `ACK` | `[ack 4]` | Acuse suelto, solo si en 150 ms no sale ningún `DATA` donde meterlo (o al instante si llega algo repetido o desordenado) |
| `BYE` | `[motivo]` | Cierre: el jugador cerró, o la reconexión se agotó |

**Código:** 20 bytes en 32 caracteres Crockford base32, con el formato `XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`. Contiene la versión del formato del enlace y el tipo (4 bits cada uno), la IP y el puerto públicos, la IP y el puerto locales, un secreto de 6 bytes y un CRC-8. Acepta minúsculas, espacios y O/I/L confundidas con 0/1, y se encuentra aunque venga dentro de un mensaje copiado del chat (`LinkCode.scan`: comillas, espacios duros, invisibles, saltos de línea, partido en dos líneas); un carácter mal copiado lo detecta el CRC. En la caja del juego se pega con **Ctrl+V** o Mayús+Insert (la caja original no lo soporta: `054 - TextEntry.rb:754-785` solo lee `Input.gets`, y Ctrl+V no produce `SDL_TEXTINPUT` en mkxp-z). Un código de otra versión (los de 0.2.0-beta.1/2 son la versión 0) se rechaza al pegarlo con las dos versiones en el mensaje, porque los paquetes ya no se entenderían.

## Rendimiento

Game.exe es Ruby 1.8.7 de **32 bits**: los enteros solo son `Fixnum` hasta 2³⁰−1 y por encima cada operación crea un `Bignum`. ChaCha20 trabaja con palabras de 32 bits, así que casi todas sus operaciones creaban Bignums.

Medido con `tools/bench_crypto.rb` (qué pesa más) en este PC (Intel i3-3110M), paquete de 120 bytes:

| | 1.8.7 32 bits antes | 1.8.7 32 bits ahora | 1.8.7 64 bits antes | 1.8.7 64 bits ahora |
|---|---|---|---|---|
| Bloque ChaCha20 (64 B) | 1,52 ms | 0,72 ms | 0,67 ms | — |
| Poly1305 (160 B) | 0,36 ms | 0,095 ms | 0,26 ms | — |
| `seal` | **5,1 ms** | **2,3 ms** | 2,5 ms | 2,0 ms |
| `open` | 5,2 ms | 2,4 ms | 2,4 ms | 2,0 ms |

Un `seal` son 3 bloques ChaCha20 (uno para la clave de Poly1305 y dos de flujo) más Poly1305: **pesaba ChaCha20** (≈90 %).

- **ChaCha20** (`crypto.rb`, `ChaChaSource`): cada palabra va en dos mitades de 16 bits; sumas con acarreo, XOR y rotaciones nunca pasan de 2²⁸. La ronda se genera desenrollada al cargar, con variables locales (sin una llamada a método por cuarto de ronda), y la rotación de 16 bits sale gratis intercambiando los nombres de las mitades. Un test cuenta los Bignums creados en 32 bits: cero.
- **Poly1305** sigue con Bignum (130 bits), pero lee los bloques con `unpack("V4")` y reduce por plegado (2¹³⁰ ≡ 5) en vez de `%`: 3,7 veces menos.
- El resultado es **idéntico** byte a byte: vectores del RFC 8439 y comparación con la versión directa en entradas aleatorias y casos límite (`test_crypto_optimizado_identico_a_la_referencia`).

**Menos paquetes** (medido con `tools/bench_session.rb`: dos jugadores sobre la red falsa, 60 s simulados a 60 fps, CPU real de `Link#update` + `Session#update` en 1.8.7 de 32 bits):

| Sesión parada, por jugador | Antes | Ahora |
|---|---|---|
| Latido / timeout | 1 s / 4 s | 2 s / 4,5 s |
| Paquetes por segundo (enviados + recibidos) | 7,9 | 2,5 |
| CPU por segundo | 31-35 ms | 6,3-6,5 ms |
| Frame más caro | 13-18 ms | 3,6-5,6 ms |

- **Latido cada 2 s** (`Session::HEARTBEAT`) y **timeout de 4,5 s**: el hueco normal más largo entre frames es un latido (2 s); el enlace reenvía un `DATA` perdido cada 300 ms, así que los 2,5 s restantes aguantan ~8 pérdidas seguidas; y la caída se detecta en 4,5 s + 1 frame, por debajo de los 5 s exigidos.
- **Acuses dentro de los `DATA`**: el `PONG` lleva el acuse del `PING`. El `ACK` suelto espera 150 ms (menos que los 300 ms del reenvío, para no provocar reenvíos).
- `PUNCH` solo se contesta si lo pide: antes dos `PUNCH` podían contestarse entre sí para siempre con más de 125 ms de latencia.
- Buffers de `recvfrom` reutilizados (se llama en cada frame).

## Reconexión

Si dejan de llegar paquetes un momento (Wi-Fi que parpadea, el NAT cambia de puerto), el enlace no se rinde:

1. **3,5 s sin ningún paquete autenticado** (`Link::SILENCE`) → estado `:reconnecting`. En sesión llega algo al menos cada 2 s, así que son ~5 reenvíos perdidos seguidos; y es menos que el timeout de la sesión (4,5 s).
2. Durante **25 s** (`RECONNECT_WINDOW`) manda un `PUNCH` con `WANT_REPLY|RECONNECTING` cada 0,5 s, **con las mismas claves**, a la última dirección buena y a las dos del código del otro (IP local y pública).
3. Mientras, la sesión está **en pausa**: ni latido ni timeout. El menú dice `Estado: reconectando... (Ns de 25)` y `Latencia: --`. Lo que la sesión mande se guarda.
4. Lo primero autenticado que llegue, **venga de la dirección que venga**, recupera el enlace (y si es otra dirección, se cambia a ella). Se reenvía todo lo pendiente con los intentos a cero; los ids de la entrega fiable evitan perder o duplicar frames. La sesión manda un latido enseguida y descarta los `PONG` de antes del corte (darían la duración del corte como latencia).
5. Si en 25 s no vuelve: se manda `BYE` con motivo (por si el corte era de un solo sentido) y se cierra con «se perdió la conexión y no volvió en 25s. Si alguno cambió de red, haced códigos nuevos». Eso es lo que se vio en un `p2p.log` real de Z: el enlace entró en `reconectando...` y a los 25 s se cerró con ese mensaje, sin recuperarse.

**Corte de un solo sentido** (uno oye y el otro no): el sordo entra en reconexión; el que oye recibe sus `PUNCH` con `RECONNECTING`, se da también por «reconectando» (pausa su sesión y no gasta reintentos) y contesta a la dirección de origen.

Un keepalive (`PUNCH` sin respuesta si en 2,5 s no ha salido nada) evita falsos cortes si no hay sesión encima; con sesión no se manda nunca.

### Límites (honestos)

- **Si cambia la IP pública de los dos**, ninguno sabe a dónde mandar: hacen falta códigos nuevos.
- **Si cambia el puerto público de uno** (su router olvida el mapeo y le da otro puerto): solo se recupera si el router del otro filtra por IP y no por IP:puerto (o no tiene NAT). Con filtrado por IP:puerto, los paquetes del puerto nuevo no entran y el puerto viejo ya no existe: se cierra a los 25 s pidiendo códigos nuevos. Los dos casos están en los tests. Muchos routers domésticos conservan el puerto al rehacer el mapeo, y entonces sí vuelve.
- Un cambio de red (Wi-Fi ↔ datos móviles) cambia la IP pública: códigos nuevos.
- La pausa también cubre que el otro juego se congele (por ejemplo arrastrando su ventana): se espera hasta 25 s en vez de 4,5 s.
- **Modo TCP (LAN / IP / Tailscale): sin reconexión.** Reconectar exigiría que el invitado abriera otra conexión y retomar la sesión sin perder lo que iba en vuelo en la conexión vieja (TCP no dice qué llegó), es decir, otra capa de acuses encima de TCP. No compensa ahora: en LAN los cortes son raros y Tailscale ya hace su propio roaming por debajo. Un corte de más de 4,5 s cierra la sesión y hay que volver a unirse.

## Seguridad

- Cada datagrama lleva `"PZ" + tipo + seq` como dato autenticado. La etiqueta Poly1305 se comprueba **antes** de descifrar o mirar el contenido: lo falso se descarta sin procesarlo. Hay ventana anti-repetición.
- Para entrar hacen falta **los dos** secretos (96 bits). Quien solo tenga el código del anfitrión no consigue conectar (lo comprueba un test).
- Nada escucha de forma permanente: el socket UDP existe mientras la sala espera o la partida dura, y un enlace solo sirve para una partida. No es un túnel genérico: solo viajan los mensajes de la lista blanca de PokePeer.
- Los secretos salen de `RtlGenRandom` (`advapi32!SystemFunction036`), mezclado con `rand` por si la llamada fallara.
- **Límites:** criptografía en Ruby puro sin auditar (validada con los vectores del RFC 8439); sin secreto hacia adelante; no protege de un juego modificado (la validación de Pokémon y el intercambio en dos fases van en la fase de intercambio).

## Qué está probado

- `ruby test/run_all.rb` → **451 tests, 0 fallos** (en beta.11 eran 448, en beta.10 eran 447, en beta.9 eran 442, en beta.8 eran 420, en beta.7 eran 416, en beta.6 eran 407, en 0.2.0-beta.3 eran 141 y en beta.1, 108). Además pasa con Ruby 1.8.7-p358 real (`P2P_RUBY18`, incluye `test_link.rb`) y con PowerShell real (`P2P_PWSH`).
- `test/test_link.rb`, sobre una red UDP falsa con NAT de **mapeo independiente y filtrado restringido** (lo medido en la red del dueño):
  - vectores del RFC 8439 (ChaCha20 §2.3.2, Poly1305 §2.5.2 y AEAD §2.8.2) y manipulación de datos;
  - códigos de ida y vuelta, tolerancias y CRC;
  - parseo de STUN;
  - hole punching y sesión completa;
  - **30 % de pérdida** con entrega ordenada y retransmisiones;
  - paquete repetido o manipulado descartado;
  - un tercero con solo el código del anfitrión no entra;
  - **NAT simétrico en los dos lados** falla a los 30 s con mensaje claro;
  - misma LAN sin STUN conecta por IP local;
  - aviso de cierre al otro lado;
  - flujo completo de `Runtime` con dos jugadores;
  - crypto optimizado idéntico a la versión directa y **sin Bignum** en 32 bits;
  - acuse dentro del `DATA` y `ACK` suelto solo tras 150 ms; sesión parada con ≤ 3 paquetes/s;
  - código de otra versión rechazado con mensaje;
  - **reconexión:** corte de 8 s con la sesión en pausa y recuperación; frames enviados antes y durante el corte, en los dos sentidos, sin perder ni duplicar; corte largo que cierra limpio entre 25 y 29,5 s; cambio de puerto del otro lado (recuperable con filtrado por IP, y cierre con «códigos nuevos» con filtrado por IP:puerto); corte de un solo sentido; el menú (`Runtime#status`) dice «reconectando».
- `tools/link_real_check.rb` ejecuta `link.rb` **tal cual** con un adaptador de `ws2_32` hecho con sockets reales: STUN real contra los tres servidores, conexión cifrada y sesión con latido en esta máquina. Resultado real (IPs ocultas):

      P2P Link [host] STUN stun.l.google.com: puerto publico 54613
      P2P Link [host] STUN stun1.l.google.com: puerto publico 54613
      P2P Link [host] STUN stun.cloudflare.com: puerto publico 54613
      P2P Link [host] NAT: mapeo independiente del destino (bueno para conectar)
      P2P Link [host] conectado en 0 ms; enlace cifrado
         anfitrion: connected con Invitado, latencia 30 ms
         paquetes host: {:sent=>18, :received=>18, :bad=>0, :early=>0, :replay=>0, :retx=>0}
      RESULTADO: OK

- **Como en el juego:** Ruby 1.8.7 de **32 bits** real y `Win32API` que devuelve sin signo, como MiniFFI (`P2P_UNSIGNED=1`) → `92 tests, 0 fallos` (core, protocol, transport, session, runtime_menu, menu_api, link y npc). Ese modo es el que destapó el fallo #16 de la auditoría: la primera prueba en Windows se colgaba al pulsar «Crear sala online».
- Rendimiento: ver [Rendimiento](#rendimiento): 2,3 ms por paquete en 32 bits (antes 5,1) y 2,5 paquetes/s en sesión (antes 7,9).

## Laboratorio de NAT

`tools/nat_lab.rb` monta dos redes separadas, cada una detrás de su router (espacios de red y `nftables` de Linux) y un STUN propio, y ejecuta `link.rb` y `session.rb` **tal cual** en dos procesos. Los dos jugadores tienen la misma IP privada a propósito, como suele pasar entre casas. Se ejecuta en un contenedor y no toca la red del equipo (la orden está al principio del archivo).

| Escenario | Resultado |
|---|---|
| Casa con casa (NAT normal en los dos lados) | Conecta en unos 10 ms |
| Uno detrás de CG-NAT que conserva el puerto (doble NAT) | Conecta |
| Línea mala: 8 % de pérdida por salto y retardo variable | Conecta y aguanta |
| 45 s hasta pegar el código, con un NAT que olvida a los 20 s | Conecta |
| Corte de 10 s | Se recupera solo |
| Corte de 10 s y router reiniciado | Se recupera solo |
| Un lado con NAT simétrico (habitual en 4G/5G) | **No conecta**; avisa a los 30 s |
| Los dos con NAT simétrico | **No conecta**; avisa a los 30 s |
| Cambia la IP pública de uno | Se cierra a los 25 s y pide códigos nuevos |

### Espera del código

- Mientras el **anfitrión** espera el código de vuelta, manda una petición STUN cada 15 s (`STUN_KEEPALIVE`). Sin eso, muchos routers olvidan el puerto a los 30 s o más y el código ya enviado deja de valer. Si aun así el router cambia el puerto, el código que enseña el menú se actualiza.
- El **invitado** prueba a conectar durante 10 minutos (`GUEST_PUNCH_TIMEOUT`): cada 0,25 s el primer minuto y cada segundo después.

## Qué falta por probar (en Windows, dentro del juego)

Ya quedó ejercitado en los logs reales de **Pokémon Z v2.19**: `sendto`/`recvfrom` a través de `Win32API` (hay respuestas de STUN de Google y Cloudflare y un enlace cifrado con sesión y latido), el pegado de códigos con **Ctrl+V** en la caja del juego, y la apertura del menú Online desde la **recepcionista** del Centro Pokémon. También se probaron dos copias en un mismo PC: conectan por IP local y por códigos con la misma IP pública. Lo que sigue pendiente es:

1. **Dos PCs en redes distintas.** Está probado en laboratorio, con dos routers y el NAT real de Linux (ver [Laboratorio de NAT](#laboratorio-de-nat)), pero no hay ninguna prueba documentada entre dos casas: los routers domésticos varían. Hay que apuntar la línea `NAT: …` de los dos `p2p.log`.
2. **Reconexión dentro del juego.** En el laboratorio, un corte de 10 s se recupera solo. Falta verlo en una partida real apagando el Wi-Fi de uno.
3. El aviso del firewall de Windows al abrir el socket UDP, y si el tráfico pasa aunque se pulse «Cancelar»: no consta en los logs disponibles.
4. Que el tirón al recibir paquetes ya no se note (antes un frame podía tardar 13-18 ms en crypto; ahora 4-6 ms): no se ha medido dentro del juego.

## Qué mirar en `P2P\p2p.log`

    P2P Link [host] STUN ...: puerto publico N     <- STUN funciona (UDP sale a Internet)
    P2P Link [host] NAT: mapeo ...                 <- tipo de NAT de este jugador
    P2P Link [host] probando A:p y B:q             <- a donde se envian los paquetes
    P2P Link [host] paquete autenticado de ...     <- ha llegado el otro: hay agujero
    P2P Link [host] conectado en N ms; enlace cifrado
    P2P Session [host] handshake OK con ... (ID ..., PokePeer 0.2.0-beta.3 (protocolo 2))
    P2P Link [host] sin paquetes del otro jugador en 3.5s: reconectando ...
    P2P Session [host] en pausa: el enlace esta reconectando
    P2P Link [host] el otro jugador cambio a A:p      <- volvio por otra direccion
    P2P Link [host] conexion recuperada tras N.Ns (A:p)
    P2P Session [host] enlace recuperado; la sesion sigue

Si se queda en `probando ...` y acaba con `no se pudo conectar`, hacen falta los dos logs para saber qué lado bloquea.
