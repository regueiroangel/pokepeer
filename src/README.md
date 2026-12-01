# Código

## Estado

Fase 1.5 implementada. La vía principal es `p2p_preload.rb`, que se activa con
`"preloadScript": ["P2P/p2p_preload.rb"]` en `mkxp.json` y carga el resto desde
la carpeta `P2P/` junto a `Game.exe`; no necesita Ruby. La inyección de
`p2p_loader.rb` en `Scripts.rxdata` se mantiene como alternativa.

    p2p_preload.rb   # entrada de preloadScript; carga p2p_loader.rb
    p2p_loader.rb    # loader diferido (preload) o inmediato (inyección) + parche de Scene_Map#update (recepcionista en Z; F7 en Añil)
    p2p/
      game.rb        # perfil Z/Añil: versión, entrenador ($Trainer/$player) y tecla de menú
      core.rb        # sockets, framing, server/connection (hecho)
      protocol.rb    # tipos, esquemas y codec binario con lista blanca (hecho)
      transport.rb   # send_frame/poll/closed? + adaptador + FakeTransport (hecho)
      session.rb     # handshake, heartbeat, desconexión, pausa al reconectar (hecho)
      runtime.rb     # crear sala / unirse / update / log (hecho)
      menu.rb        # menú Online: modelo + escena RGSS (hecho)
      npc.rb         # opción «Online» en la recepcionista (solo Z; en Añil no se instala)
      presence.rb    # mapa/posición de jugadores remotos (Fase posterior)
      trade.rb       # intercambio de Pokémon (Fase 2, no empezado)
      battle.rb      # batallas link (Fase 3, no empezado)

## Restricciones del runtime

- Ruby **1.8.7** en Pokémon Z y **3.x** en Pokémon Añil; el código es compatible con ambos (nada de `require_relative`, argumentos con nombre ni gems).
- Sin gems.
- Sin `require_relative`.
- Sin hilos para lógica de juego.
- No bloquear el hilo principal: usar `poll`/`select` y `Graphics.update` en esperas.
- Los `Bitmap`/`Sprite` solo desde el hilo principal.
