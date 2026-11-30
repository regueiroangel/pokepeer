# Código

## Estado

Fase 1 implementada. `p2p_loader.rb` es el único script que se inyecta en `Scripts.rxdata`; carga el resto desde la carpeta `P2P/` junto a `Game.exe`.

    p2p_loader.rb    # loader + parche de Scene_Map#update (F8 abre el menú)
    p2p/
      core.rb        # sockets, framing, server/connection (hecho)
      protocol.rb    # tipos, esquemas y codec binario con lista blanca (hecho)
      transport.rb   # send_frame/poll/closed? + adaptador + FakeTransport (hecho)
      session.rb     # handshake, heartbeat, desconexión (hecho)
      runtime.rb     # crear sala / unirse / update / log (hecho)
      menu.rb        # menú Online: modelo + escena RGSS (hecho)
      presence.rb    # mapa/posición de jugadores remotos (Fase posterior)
      trade.rb       # intercambio de Pokémon (Fase 2, no empezado)
      battle.rb      # batallas link (Fase 3, no empezado)

## Restricciones del runtime

- Ruby **1.8.7**.
- Sin gems.
- Sin `require_relative`.
- Sin hilos para lógica de juego.
- No bloquear el hilo principal: usar `poll`/`select` y `Graphics.update` en esperas.
- Los `Bitmap`/`Sprite` solo desde el hilo principal.
