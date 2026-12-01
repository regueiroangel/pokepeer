# Conexión sin fricción — evaluación y decisión

**Requisito del dueño (literal):** que los dos jugadores se conecten **sin instalar nada**, **sin abrir puertos** y **sin escribir una IP**. Un código corto o un enlace, y ya.

**Conclusión honesta:** con un cliente sin TLS y sin nada instalado, **la única opción que cumple las tres condiciones de forma fiable es un relay TCP alojado por nosotros**, con código de sala. No hay forma gratuita y robusta de evitar tener un servidor. Abajo están las alternativas descartadas y por qué, y el diseño del relay.

## Lo que el cliente puede hacer (verificado)

| Capacidad | Evidencia |
|---|---|
| TCP saliente no bloqueante vía `ws2_32` (y UDP en teoría) | `src/p2p/core.rb:8-24` (Win32API) |
| **Resolver nombres de host**: el juego trae `::Socket.gethostbyname` | `006 - Sockets.rb:248-249`, `:267`; `core.rb:119` ya lo usa |
| HTTP **plano**, solo puerto 80, bloqueante | `006 - Sockets.rb:582-668` (`pbHttpRequest`, `TCPSocket.new(host, 80)`) |
| Sin TLS | Regla del proyecto; `pbDownloadData` solo acepta `^http://` (`006 - Sockets.rb:572`) |
| Ruby 1.8.7, sin hilos ni gems | Regla del proyecto |

## Alternativas evaluadas

| Opción | Sin instalar | Sin abrir puertos | Sin escribir IP | Veredicto |
|---|---|---|---|---|
| **1. Relay TCP propio con código de sala** | ✅ | ✅ (los dos clientes salen hacia el relay) | ✅ (código de 6 caracteres) | **Elegida.** Requiere alojar un servidor |
| 2a. Túneles públicos (ngrok TCP, playit.gg, bore, Cloudflare Tunnel) | ❌ el anfitrión debe ejecutar el agente del túnel | ✅ | ❌/✅ (dirección del túnel) | Descartada: obliga a instalar. Además ngrok TCP exige tarjeta en el plan gratuito y en playit.gg el túnel TCP aparece como «Requires Premium» (desde 3 $/mes) |
| 2b. Tailscale Funnel | ❌ Tailscale en el anfitrión | ✅ | ✅ | Descartada: el lado público de Funnel **es siempre TLS** y solo en los puertos 443/8443/10000. El cliente no habla TLS |
| 2c. Broker MQTT público en TCP 1883 sin TLS (p. ej. broker.emqx.io, broker.hivemq.com, test.mosquitto.org) usado como relay pub/sub | ✅ | ✅ | ✅ | **Cumple las tres en teoría; descartada como solución.** Son brokers que se ofrecen para pruebas, sin SLA (verificar sus condiciones antes de usarlos en producción); los tópicos son públicos: cualquiera puede leer los datos de la partida e **inyectar mensajes** (inaceptable para intercambios sin firmar, y firmar en Ruby 1.8.7 puro implica implementar SHA a mano); hay que implementar MQTT 3.1.1 en el cliente (un esfuerzo parecido al protocolo del relay); el puerto 1883 suele estar bloqueado en redes de empresa o de universidad. Como mucho, un respaldo de emergencia |
| 3. Señalización pública + hole punching | ✅ | ✅ cuando funciona | ✅ | Descartada como solución única. Necesita un servidor de señalización (un público sin TLS solo sería el MQTT de 2c), STUN (los públicos son UDP plano: usables) y, en UDP, una capa de fiabilidad hecha a mano sin hilos. **Tasa real:** el mayor estudio publicado (4,4 M intentos desde más de 85 000 redes; arXiv 2510.27500 / IMC ’26) mide un **70 % ± 7,1 %** de éxito del hole punching, **condicionado** a que el descubrimiento de dirección y la reserva de relay hayan funcionado, con TCP y QUIC estadísticamente iguales. Si los dos lados tienen NAT con mapeo dependiente del destino (habitual en CGNAT móvil) no hay agujero posible. El ~30 % restante **necesita un relay igualmente**, así que no ahorra el servidor; solo lo descarga, y con < 1 KB/s por pareja no compensa |
| 4. Rendezvous sobre el HTTP plano del juego | ✅ | ❌ por sí solo | ✅ | Descartada. Un rendezvous solo intercambia direcciones: después hace falta abrir puertos o hole punching (opción 3). Encima `pbHttpRequest` es bloqueante, solo usa el puerto 80, manda las cabeceras con `\n` en vez de `\r\n` (`006 - Sockets.rb:557, 576`; algunos servidores y proxies lo rechazan) y casi todos los servicios públicos redirigen a HTTPS, que `pbDownloadData` no puede seguir. Y alojarlo exige el mismo servidor que el relay |

«Un enlace» (tipo `pokepeer://ABC123`) necesitaría registrar un manejador de protocolo en Windows, es decir, instalar algo. **Lo que cumple el requisito es el código corto**, que se pasa por WhatsApp o Discord.

## Decisión: relay TCP alojado con código de sala

```
Jugador A (anfitrión)          relay.<dominio>:45690            Jugador B (invitado)
  F7 > Crear sala online  ──TCP──>  ROOM_CREATE
                          <──────   ROOM_CODE "K7QM2D"   (A se lo dicta a B)
                                                     <──TCP──  F7 > Unirse con código
                                    ROOM_JOIN "K7QM2D"  <──────
  <────── ROOM_READY host           ROOM_READY guest   ──────>
  ════════ bytes tal cual: HELLO / WELCOME / PING / PONG (sesión actual, sin cambios) ════════
```

**Protocolo** (prototipo en `tools/relay/pokepeer_relay.py`): misma trama que `core.rb` (`[len+1 N][tipo C][payload]`).

| Tipo | Sentido | Payload |
|---|---|---|
| 100 `ROOM_CREATE` | cliente → relay | `PKPR1\|2.18` |
| 101 `ROOM_JOIN` | cliente → relay | `PKPR1\|2.18\|K7QM2D` (sin distinguir mayúsculas) |
| 102 `ROOM_CODE` | relay → creador | `K7QM2D` |
| 103 `ROOM_READY` | relay → ambos | `host` / `guest` |
| 104 `ROOM_ERROR` | relay → cliente | motivo legible (código no válido, versión distinta, demasiados intentos, sala caducada) |

Después de `ROOM_READY` el relay es una tubería: la sesión (`HELLO`/`WELCOME`/heartbeat) va extremo a extremo y sigue validando versión de protocolo, del juego y hash. El creador es `:host` y el que se une, `:guest`.

**Reglas del relay** (todas en el prototipo):
- Código de 6 caracteres de `23456789ABCDEFGHJKLMNPQRSTUVWXYZ` (sin 0/O ni 1/I): 32⁶ ≈ 1,07·10⁹ combinaciones.
- La sala espera 10 min; si el anfitrión se va antes, se borra.
- 20 intentos de unión por minuto e IP; 3 salas abiertas por IP; 10 s para mandar el primer mensaje.
- Pareja limitada a 64 KB/s por sentido y 6 h (el juego usa < 1 KB/s): evita que lo usen como proxy genérico.
- No guarda nada en disco. Los logs llevan código y contadores, no el contenido.

**Prueba real del prototipo** (`python3 -I tools/relay/test_relay.py`, sockets TCP en localhost):

    OK emparejado y tuberia bidireccional (1.0 ms ida y vuelta local)
    OK cierre propagado
    OK rechazos: codigo invalido, cliente incompatible, version distinta
    OK sala abandonada se borra
    OK limite de intentos por IP
    RELAY: 5 comprobaciones en verde

### Cambios en el cliente (siguiente fase, no hechos aquí)

- Menú: «Crear sala online» (muestra el código) y «Unirse con código» (`Kernel.pbMessageFreeText(..., 6)`). «Unirse por IP:puerto» se queda para LAN y Tailscale.
- `Runtime#relay_create` / `#relay_join`: `P2P::Connection.connect(RELAY_HOST, RELAY_PORT, 5.0, nil, pump)` (el nombre se resuelve con el `gethostbyname` del juego), mandar el frame de control y, en `update`, leer `ROOM_CODE`/`ROOM_READY`/`ROOM_ERROR` con `poll_frames`. Con `ROOM_READY`, la **misma** `Connection` pasa a `Session` con el rol indicado. Los frames que lleguen pegados a `ROOM_READY` (p. ej. el `HELLO` del invitado) se entregan a la sesión: el adaptador de transporte necesita una cola inicial.
- Lista blanca: los tipos 100-104 solo se aceptan antes de la sesión.
- Estimación: unas 150 líneas de Ruby y tests con `FakeWinsock`.

## Dónde vive y cuánto cuesta

Tráfico estimado (no medido): un `PING`/`PONG` ocupa unos 25 bytes. Con cabeceras TCP/IP, cada pareja mueve del orden de **1-4 MB por hora** de salida del relay.

| Opción | Coste/mes | Latencia desde España (estimada, sin medir) | Riesgos |
|---|---|---|---|
| **A. VPS pequeño en la UE** (p. ej. Hetzner CX23: 5,99 € sin IVA con IPv4, según su web; Núremberg/Helsinki) | ≈ 7,25 € con IVA | ~35-60 ms por tramo | Coste fijo. En la consulta aparecía «currently unavailable»: hay alternativas equivalentes en otros proveedores |
| **B. Google Cloud e2-micro «Always Free»** (solo us-west1, us-central1, us-east1; 1 GB/mes de salida desde Norteamérica; IP externa sin coste según la doc) | 0 € (requiere tarjeta) | ~90-110 ms por tramo → ~200 ms entre jugadores | 1 GB/mes ≈ 250-1000 h de juego por pareja: sobra para amigos. Pasado eso se paga por GB |
| C. Oracle Cloud Always Free (hay región Madrid) | 0 € | La mejor | Oracle **reclama las instancias Always Free inactivas** (CPU en el percentil 95 por debajo del 20 % durante 7 días). Un relay siempre está inactivo. Descartada salvo que se acepte ese riesgo |
| D. Máquina propia + túnel TCP de pago (p. ej. playit Premium, desde 3 $/mes) | ~3 $ | Depende del PoP | Dos puntos de fallo (casa + túnel) |

**Recomendación:** **A** si se acepta pagar unos 7 €/mes (latencia baja, sin límites raros). **B** si tiene que costar 0 €: para un juego por turnos (intercambios y combates) 200 ms son jugables. El código es el mismo en las dos; cambiar de una a otra es cambiar el registro DNS.

## Despliegue

1. VM Debian/Ubuntu mínima. Copiar `tools/relay/pokepeer_relay.py` a `/opt/pokepeer/`. Solo necesita Python 3.8 o superior, sin dependencias.
2. `tools/relay/pokepeer-relay.service` → `/etc/systemd/system/`, y `systemctl enable --now pokepeer-relay`. Corre sin root (`DynamicUser`), con `Restart=always`.
3. Firewall: abrir TCP 45690 (y opcionalmente 443: TCP plano por 443 pasa más firewalls de redes restrictivas; los proxies con inspección de tráfico pueden cortarlo).
4. DNS: registro A `relay.<dominio>` → IP de la VM. El cliente lleva el nombre **y** una IP de respaldo por si falla el DNS.
5. Vigilancia: un comprobador externo de puerto TCP (cualquier servicio de uptime gratuito) que avise si se cae.

## Qué pasa si se cae

- **Antes de emparejar:** `connect` falla. Si el puerto está cerrado (RST), el error es inmediato gracias al parche de `exceptfds` (auditoría #8). Si la máquina no responde, tarda 5 s y la ventana sigue redibujándose (auditoría #9). El menú dice «servidor de salas no disponible» y sigue ofreciendo «Unirse por IP:puerto» (LAN/Tailscale). **No hay dependencia dura.**
- **Durante una sesión:** el relay está en el camino de los datos, así que la sesión cae. Ambos lo detectan por cierre (al instante) o por timeout (4 s, que ahora sí funciona en 1.8.7, auditoría #3). Requisito para la fase de intercambio: **commit en dos fases** (no aplicar nada hasta que los dos confirmen `TRADE_COMMIT`), para que una caída del relay nunca duplique ni pierda un Pokémon.
- **Reinicio del relay:** las salas que esperaban se pierden y hay que crear otra. `systemd` lo vuelve a levantar en segundos.
- **Redundancia (opcional):** dos relays. El primer carácter del código indica cuál, para que el invitado vaya al mismo que el anfitrión.

## Seguridad y privacidad

- Sin TLS, el relay (y cualquiera en el camino) ve el tráfico: nombre y ID del entrenador y, más adelante, datos de Pokémon. El relay es nuestro y no guarda nada.
- Integridad: alguien en el camino podría alterar frames. Para los intercambios, añadir un MAC con clave derivada del código de sala (SHA en Ruby puro; está por ver si el Ruby de mkxp-z trae `Digest`).
- Fuerza bruta de códigos: 1,07·10⁹ combinaciones, con 20 intentos por minuto e IP y salas que viven 10 min.

## Fuentes

- Estudio de NAT traversal: arXiv 2510.27500 «Challenging Tribal Knowledge – Large Scale Measurement Campaign on Decentralized NAT Traversal»; ProbeLab, «Can libp2p punch through NATs?».
- Tailscale Funnel (solo TLS, puertos 443/8443/10000): tailscale.com/kb/1223/funnel.
- Oracle Always Free (reclamación de instancias inactivas): docs.oracle.com/iaas/Content/FreeTier/resourceref.htm.
- Google Cloud Free Tier (e2-micro, regiones, 1 GB de salida): cloud.google.com/free/docs/free-cloud-features.
- Hetzner CX23: hetzner.com/cloud/cost-optimized (consultado el 01/12/2026).
- playit.gg (TCP marcado «Requires Premium», desde 3 $/mes): playit.gg (consultado el 01/12/2026).
- ngrok, límites del plan gratuito: ngrok.com/docs/pricing-limits/free-plan-limits.
