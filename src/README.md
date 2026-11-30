# Código

## Estado

- `p2p/core.rb`: núcleo de transporte probado.

## Módulos previstos

    p2p/
      core.rb        # sockets, framing, server/connection (hecho)
      protocol.rb    # tipos de mensaje y serialización
      session.rb     # handshake, heartbeat, estado de sesión
      presence.rb    # mapa/posición de jugadores remotos
      trade.rb       # intercambio de Pokémon
      battle.rb      # batallas link
      ui.rb          # menús y avisos

## Restricciones del runtime

- Ruby **1.8.7**.
- Sin gems.
- Sin `require_relative`.
- Sin hilos para lógica de juego.
- No bloquear el hilo principal: usar `poll`/`select` y `Graphics.update` en esperas.
- Los `Bitmap`/`Sprite` solo desde el hilo principal.
