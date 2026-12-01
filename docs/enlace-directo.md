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

Encima va una capa fiable y ordenada (acuses, retransmisión cada 300 ms, ventana de 256) y, sobre ella, la sesión de siempre (`HELLO`/`WELCOME`/latido), sin cambios.

**Código:** 20 bytes en 32 caracteres Crockford base32, con el formato `XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`. Contiene el tipo, la IP y el puerto públicos, la IP y el puerto locales, un secreto de 6 bytes y un CRC-8. Acepta minúsculas, espacios y O/I/L confundidas con 0/1; un carácter mal copiado lo detecta el CRC.

## Seguridad

- Cada datagrama lleva `"PZ" + tipo + seq` como dato autenticado. La etiqueta Poly1305 se comprueba **antes** de descifrar o mirar el contenido: lo falso se descarta sin procesarlo. Hay ventana anti-repetición.
- Para entrar hacen falta **los dos** secretos (96 bits). Quien solo tenga el código del anfitrión no consigue conectar (lo comprueba un test).
- Nada escucha de forma permanente: el socket UDP existe mientras la sala espera o la partida dura, y un enlace solo sirve para una partida. No es un túnel genérico: solo viajan los mensajes de la lista blanca de PokePeer.
- Los secretos salen de `RtlGenRandom` (`advapi32!SystemFunction036`), mezclado con `rand` por si la llamada fallara.
- **Límites:** criptografía en Ruby puro sin auditar (validada con los vectores del RFC 8439); sin secreto hacia adelante; no protege de un juego modificado (la validación de Pokémon y el intercambio en dos fases van en la fase de intercambio).

## Qué está probado

- `ruby test/run_all.rb` → **108 tests, 0 fallos**. Además pasa con Ruby 1.8.7-p358 real (`P2P_RUBY18`, incluye `test_link.rb`) y con PowerShell real (`P2P_PWSH`).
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
  - flujo completo de `Runtime` con dos jugadores.
- `tools/link_real_check.rb` ejecuta `link.rb` **tal cual** con un adaptador de `ws2_32` hecho con sockets reales: STUN real contra los tres servidores, conexión cifrada y sesión con latido en esta máquina. Resultado real (IPs ocultas):

      P2P Link [host] STUN stun.l.google.com: puerto publico 54613
      P2P Link [host] STUN stun1.l.google.com: puerto publico 54613
      P2P Link [host] STUN stun.cloudflare.com: puerto publico 54613
      P2P Link [host] NAT: mapeo independiente del destino (bueno para conectar)
      P2P Link [host] conectado en 0 ms; enlace cifrado
         anfitrion: connected con Invitado, latencia 30 ms
         paquetes host: {:sent=>18, :received=>18, :bad=>0, :early=>0, :replay=>0, :retx=>0}
      RESULTADO: OK

- **Como en el juego:** Ruby 1.8.7 de **32 bits** real y `Win32API` que devuelve sin signo, como MiniFFI (`P2P_UNSIGNED=1`) → `61 tests, 0 fallos`. Ese modo es el que destapó el fallo #16 de la auditoría: la primera prueba en Windows se colgaba al pulsar «Crear sala online».
- Rendimiento: unos 2,5 ms por paquete en Ruby 1.8.7 de 64 bits y **5,1 ms en 32 bits** (como el juego), con 4-8 paquetes por segundo en sesión.

## Qué falta por probar (en Windows, dentro del juego)

1. Que `sendto`/`recvfrom` con las firmas `lpllpl`/`lpllpp` de `Win32API` funcionen en mkxp-z 1.3.0. Siguen el mismo patrón que el juego (`006 - Sockets.rb`), pero no se han ejecutado en Windows.
2. El portapapeles (`OpenClipboard`/`GetClipboardData`/`SetClipboardData`) desde el hilo de Ruby de mkxp-z. Si falla, el código se ve en pantalla y se puede teclear.
3. El aviso del firewall de Windows al abrir el socket UDP, y si el tráfico pasa aunque se pulse «Cancelar».
4. `Kernel.pbMessage` y `Kernel.pbMessageFreeText` con un código de 39 caracteres (ancho de la ventana).
5. **Dos PCs en redes distintas.** Es la prueba que de verdad importa: hay que apuntar la línea `NAT: …` de los dos `p2p.log`.
6. Un solo PC con dos copias del juego (conecta por IP local).

## Qué mirar en `P2P\p2p.log`

    P2P Link [host] STUN ...: puerto publico N     <- STUN funciona (UDP sale a Internet)
    P2P Link [host] NAT: mapeo ...                 <- tipo de NAT de este jugador
    P2P Link [host] probando A:p y B:q             <- a donde se envian los paquetes
    P2P Link [host] paquete autenticado de ...     <- ha llegado el otro: hay agujero
    P2P Link [host] conectado en N ms; enlace cifrado
    P2P Session [host] handshake OK con ...

Si se queda en `probando ...` y acaba con `no se pudo conectar`, hacen falta los dos logs para saber qué lado bloquea.
