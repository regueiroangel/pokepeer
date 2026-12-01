# Cómo contribuir

¡Gracias por el interés! PokePeer es un proyecto pequeño y experimental.

## Antes de empezar

- Abre un *issue* para comentar cambios grandes. Para fallos, usa la plantilla de bug.
- **No subas nunca archivos del juego:** ni `Game.exe`, DLLs, `.rxdata`, gráficos, audio, mapas, datos PBS, partidas guardadas ni scripts extraídos de `Scripts.rxdata`. El `.gitignore` ya los excluye; no lo evites. Los PR con material del juego se rechazan.

## Reglas del código

- El código corre dentro de **Ruby 1.8.7** (32 bits): sin `require_relative`, sin argumentos con nombre, sin gems, sin sintaxis nueva de hash (`{a: 1}`).
- **Sin hilos** para la lógica del juego y **sin bloquear**: usa `select`/poll y bombea una vez por frame (gancho de `Graphics.update` en `p2p_loader.rb`).
- Los resultados de `Win32API` pueden llegar sin signo: conviértelos.
- El fuente está en `src/`; **copia los `.rb` a `dist/P2P/`** (deben ser idénticos byte a byte) y mantén los `.bat` con saltos de línea CRLF.
- El protocolo usa lista blanca de mensajes y **no usa `Marshal`** para datos recibidos de la red.

## Tests

```
ruby test/run_all.rb
```

Deben quedar todos en verde, sin gems y sin el juego. Añade un test con cada cambio. Si tienes Ruby 1.8.7, ejecuta también la suite con él.

## Pull requests

- Una cosa por PR, con una descripción breve de qué cambia y cómo lo probaste.
- Documentación y mensajes de usuario en español.
