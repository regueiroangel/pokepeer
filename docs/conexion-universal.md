# Conexión universal: código de sala en vez de IP

**Fecha:** 30-nov-2026
**Objetivo:** que dos jugadores se conecten escribiendo un código corto, sin abrir puertos, sin instalar VPN y sin saber qué es una IP.
**Nota:** documento de diseño histórico; la decisión final fue no tener servidor (ver `enlace-directo.md`).

---

## 1. Restricciones reales (verificadas, no supuestas)

Estas cuatro condiciones mandan sobre cualquier diseño:

1. **Ruby 1.8.7** dentro de mkxp-z 1.3.0, sin gems y sin librería `socket` estándar. Todo va con `Win32API` + `ws2_32`.
2. **Sin TLS y sin HTTPS.** Los helpers del juego (`pbDownloadToString`, `pbPostToString`, en `006 - Sockets.rb:671/687`) son HTTP plano; no hay OpenSSL en el binario. Cualquier servicio que exija TLS está fuera.
3. **Solo TCP.** No hay NAT traversal ni STUN implementado, y hacerlo desde `ws2_32` con Ruby 1.8.7 es posible pero caro.
4. **Windows.** El invitado no va a instalar nada más que el kit.

---

## 2. Por qué la IP es solo el síntoma

El problema no es escribir números: es que entre dos casas hay NAT. Datos de mediciones reales de 2026 (estudio DCUtR sobre IPFS, 50.052 pares):

| Tipo de NAT | Éxito de hole punching |
|---|---|
| Cone restringido por puerto | 82,9 % |
| Simétrico | ~40 % |
| Media agregada | ~70 % |

Y para que el hole punching exista hace falta un servidor de señalización (STUN) y reintentos. Es decir: **aun haciendo NAT traversal, uno de cada tres o cuatro intentos necesita relay igualmente**. Para dos jugadores que quieren que funcione *siempre*, montar hole punching es complejidad que no compra nada: se acaba necesitando el relay de todas formas.

Conclusión: **siempre relay**. Simple, predecible, y para un juego por turnos el ancho de banda es irrelevante.

---

## 3. Opciones evaluadas

| Opción | ¿Funciona? | Por qué |
|---|---|---|
| **Relay TCP propio + código** | **Sí** | El relay empareja por código y reenvía bytes. Las dos conexiones son salientes: ni puertos ni router en casa de nadie. |
| Descubrimiento LAN (UDP broadcast) | Sí, solo misma red | Barato y cómodo, pero no resuelve el caso remoto. Fase 2. |
| Tailscale en los dos PCs | Sí | Cero código, pero es instalar y configurar algo. Ya existe como plan B manual. |
| Tailscale Funnel | **No** | Solo escucha en 443/8443/10000 y el lado público es siempre TLS. El juego no habla TLS. |
| Cloudflare Workers / HTTPS | **No** | Igual: exige TLS en el cliente. |
| playit.gg | Sí, con dependencia | Agente gratuito en el host y dirección pública. Buen plan C si no hay IP pública ni VM. |
| Hole punching / STUN propio | Parcial (~70 %) | Necesita señalización y aun así falla en CGNAT/simétrico. No para la v1. |
| UPnP desde el juego | Frágil | Muchos routers lo tienen desactivado; y sigue sin resolver CGNAT. |

---

## 4. Diseño recomendado: relay con código de sala

### 4.1 Idea

El relay es **una tubería tonta**: no entiende el protocolo del juego, solo empareja dos conexiones y copia bytes en ambos sentidos. Toda la lógica (handshake, heartbeat, trade, batalla) sigue siendo extremo a extremo, igual que hoy.

```
Jugador A ──TCP saliente──▶ relay:45690 ──▶ pareja por código ──▶ Jugador B
```

Ventajas:
- Funciona con CGNAT, NAT simétrico y firewall doméstico.
- No hay que tocar el protocolo existente: el handshake HELLO/WELCOME ya está hecho y probado.
- El servidor son ~150 líneas y no guarda estado.

### 4.2 Protocolo del relay (texto, antes de emparejar)

```
C→S:  PP1 JOIN K7QM\n
S→C:  PP1 WAIT\n              (primero en llegar; espera pareja)
S→C:  PP1 ROLE host\n         (al emparejar; el otro recibe ROLE guest)
S→C:  PP1 ERR CODIGO\n        (código inválido o caducado)
```

Después del emparejamiento, el servidor deja de mirar: reenvía los bytes tal cual y cierra cuando cualquiera cierra.

### 4.3 Reglas del servidor

- Códigos de 4 caracteres, alfabeto sin ambigüedad: `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` (1.048.576 combinaciones).
- Una sala = 2 conexiones como máximo. Tercera → `ERR LLENA`.
- Sala caduca a los **10 minutos** sin emparejar; se borra al cerrarse una conexión.
- Límite por IP: 1 sala abierta y 5 intentos por minuto.
- Sin persistencia, sin base de datos, sin logs de contenido (solo conexión/desconexión y código).
- Tope de 10 conexiones por minuto por IP para evitar abuso trivial.

### 4.4 Cambios en el cliente

- `src/p2p/relay.rb` (nuevo): conecta, envía `JOIN <código>`, lee la respuesta y devuelve una `P2P::Connection` ya emparejada.
- `Runtime#host` pasa a: crear código → conectar al relay → `JOIN` → esperar `ROLE host`. El `Server` local se queda como modo directo/LAN.
- `Runtime#join` acepta dos formatos: `IP:puerto` (directo, como ahora) o `CODIGO` de 4 letras (relay).
- `menu.rb`: la opción 1 pasa a "Unirse con código" y muestra el código que genera el host en grande.
- El código se genera en el cliente (aleatorio) o lo asigna el servidor al hacer `HOST`. **Recomendado: lo asigna el servidor** en la respuesta `PP1 CODE K7QM`, así no hay colisiones.

### 4.5 Dónde alojar el relay

En orden de coste y control:

1. **Servidor casero con IP pública** (si el router no está en CGNAT): abrir un puerto TCP en el router y correr el relay en systemd. Coste 0, latencia mínima. Requiere el OK de Ángel para tocar el router.
2. **VM gratuita Oracle Always Free** (ARM, 1 GB): relay + systemd. Coste 0, no expone la casa, pero hay que crear cuenta y mantener la máquina.
3. **playit.gg** en el servidor de casa: gratis, agente propio, dirección pública `algo.playit.gg`. Plan C si no hay IP pública ni se quiere VM.

**Descartado:** Tailscale Funnel (TLS obligatorio), Cloudflare (TLS), ngrok (TCP de pago).

### 4.6 Coste y latencia

- Tráfico: una batalla por turnos mueve del orden de 1–5 KB por turno. Cien partidas simultáneas no llegan a 1 Mbps.
- Latencia: relay en España ≈ +20–40 ms; VM en Frankfurt/París ≈ +40–70 ms. Irrelevante para turnos.

### 4.7 Seguridad

- El relay ve el tráfico en claro. Para jugar con amigos es aceptable; si molesta, un cifrado simétrico simple (XOR con flujo derivado de un secreto compartido del código) tapa el caso casual, no un atacante decidido. **No es prioridad de la v1.**
- Sin autenticación, cualquiera con el código entra en la sala mientras está abierta (10 min). Suficiente para uso privado.
- El servidor no debe poder ejecutar nada: solo copia bytes.

---

## 4.8 Verificado en el código de mkxp-z 1.3.0

Leído el tag `v1.3.0` (`binding/binding-mri.cpp`), no la documentación:

- `preloadScript` se ejecuta **antes** de `Scripts.rxdata`, salvo que el binario se haya compilado con `NO_PRELOAD_SCRIPTS`. El texto "preloadScript" que aparece dentro de `Game.exe` viene del parser de configuración, así que **no prueba** que la opción esté activa en este build.
- El script se evalúa con `evalString(codigo, nombre, NULL)`: `__FILE__` es la ruta configurada (`P2P/p2p_preload.rb`), así que `File.dirname(__FILE__)` devuelve `P2P` y la ruta de carga es correcta.
- Si un script de preload lanza una excepción, **el juego aborta el arranque**. Por eso `p2p_preload.rb` envuelve todo en `begin/rescue`: un fallo nuestro no debe impedir jugar.
- No existe `$ARGV` en el binding: el juego no puede recibir argumentos por línea de comandos.

**Consecuencia:** el único modo de saber si este build ejecuta el preload es comprobar si se creó `P2P/p2p.log` al arrancar. Si no se creó, quedan dos caminos: inyectar el loader en `Scripts.rxdata` (necesita Ruby en el PC del jugador) o usar un build de mkxp-z que no tenga `NO_PRELOAD_SCRIPTS`.

---

## 5. Plan de trabajo (para mañana)

### Fase 1 — Relay y cliente (el núcleo)
1. `relay/relay.rb`: servidor TCP con emparejamiento por código y tubería bidireccional. Sin gems, Ruby moderno o 1.8.7 da igual aquí (corre en Linux).
2. Tests del relay sin red real: dos sockets falsos, códigos válidos/inválidos, tercera conexión rechazada, caducidad.
3. `src/p2p/relay.rb`: cliente para el juego, con tests de la máquina de estados usando transportes falsos.
4. Integración en `Runtime` y `menu.rb`; el modo directo por IP se mantiene.

**Aceptación:** dos procesos del juego (o dos clientes de prueba en Linux) se conectan al relay local con el mismo código, completan el handshake y detectan la desconexión en menos de 5 s.

### Fase 2 — Despliegue
5. Unidad systemd, puerto 45690, `Restart=always`, sin logs de contenido.
6. Prueba real desde fuera de la red local (móvil con datos, por ejemplo).

### Fase 3 — Comodidad (opcional)
7. Descubrimiento LAN por UDP broadcast para el caso "misma casa".
8. ~~Enlace `pokepeer://join/CODIGO`~~ — **descartado**: el runtime de mkxp-z 1.3.0 no expone `$ARGV` al binding de Ruby (verificado en el código fuente), así que el juego no puede recibir el código por línea de comandos. Queda escribir el código a mano.

---

## 6. Riesgos y decisiones abiertas

| Riesgo | Mitigación |
|---|---|
| El relay se cae | El modo directo por IP sigue existiendo; el menú muestra el error claro |
| CGNAT en el host del relay | Solo afecta al alojamiento, no a los jugadores (que siempre conectan saliente) |
| Abuso del puerto público | Límite por IP, códigos de 4 letras, salas de 10 min |
| Exponer la casa | Preferir VM gratuita si no hay IP pública o no se quiere abrir puerto |
| Sin TLS | Aceptado; el juego no puede hablar TLS |
| Código adivinable | 1M combinaciones y 10 min de vida; suficiente para privado |

**Decisión pendiente de Ángel:** dónde vive el relay (casa con puerto abierto, VM gratuita o playit.gg). Todo lo demás se puede construir y probar en local sin esa decisión.
