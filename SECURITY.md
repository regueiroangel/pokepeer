# Seguridad

PokePeer es **beta experimental**: no lo uses con gente que no conozcas.

## Qué protege el cifrado

El enlace directo cifra y autentica cada paquete con **ChaCha20-Poly1305**. En la práctica:

- Quien espíe la red no puede leer la partida ni modificarla sin que se detecte.
- Los paquetes falsos o repetidos se descartan sin procesarlos.
- Para entrar en una sala hacen falta **los dos códigos**: con solo el del anfitrión no se conecta.
- Solo se aceptan los mensajes de una lista cerrada de PokePeer; no es un túnel genérico y no se deserializa `Marshal` de la red.

## Qué NO protege

- **Los códigos son secretos:** quien vea los dos códigos mientras os los pasáis puede unirse. Compártelos solo por un canal privado, con la persona que quieres.
- La implementación criptográfica está en Ruby puro y **no ha sido auditada** (solo validada con los vectores del RFC 8439). No hay secreto hacia adelante.
- **No protege de un juego modificado o de un rival tramposo.** Los Pokémon que llegan por la red se validan contra los datos de tu juego y el intercambio es en dos fases, pero un cliente modificado podría mandar un equipo elegido a mano.
- La IP pública de cada jugador va dentro del código y el otro jugador la conoce.
- En el modo LAN / IP:puerto (TCP) el tráfico **no va cifrado**; úsalo solo en redes de confianza o dentro de Tailscale.
- El kit instala archivos junto al juego: descárgalo solo desde las [Releases](../../releases) de este repositorio.

## Cómo avisar de un fallo de seguridad

Usa **Security -> Report a vulnerability** (aviso privado de GitHub) en este repositorio. Si no está disponible, abre un issue **sin detalles técnicos** pidiendo un contacto. Por favor, no publiques el fallo antes de que se pueda corregir.

## Versiones

Solo la última versión de prueba recibe correcciones.
