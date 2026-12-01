# Relay de PokePeer (prototipo)

Empareja a dos jugadores por un código de sala de 6 caracteres y reenvía los bytes. Diseño, decisión y costes: [`docs/conexion-sin-friccion.md`](../../docs/conexion-sin-friccion.md).

- `pokepeer_relay.py`: servidor (Python 3.8+, solo stdlib). `python3 -I pokepeer_relay.py --port 45690`
- `test_relay.py`: prueba con sockets reales en localhost. `python3 -I test_relay.py`
- `pokepeer-relay.service`: unidad systemd sin root.

Estado: prototipo probado en local. **No está desplegado** y el cliente del juego todavía no lo usa (es la siguiente fase).
