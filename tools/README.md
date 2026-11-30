# Herramientas

## extract_scripts.rb

Extrae `Data/Scripts.rxdata` a archivos `.rb` y genera un índice.

    ruby tools/extract_scripts.rb "RUTA/Data/Scripts.rxdata" "salida/scripts"

## inject_script.rb

Inserta (o reemplaza) un script antes de `Main` en `Scripts.rxdata`. Hace backup `.bak` la primera vez.

    ruby tools/inject_script.rb "RUTA/Data/Scripts.rxdata" "P2P Loader" "ruta/loader.rb"

Para eliminar un script por nombre:

    ruby tools/inject_script.rb "RUTA/Data/Scripts.rxdata" "P2P Loader" --remove

## net_smoke_test.rb + peer_smoke.js

Prueba el núcleo P2P dentro de mkxp-z:

1. Copia `core.rb` y `net_smoke_test.rb` a una carpeta con `Game.exe` y las DLLs.
2. Crea un `mkxp.json` con `"customScript": "test.rb"`.
3. Arranca `peer_smoke.js` con Node.
4. Arranca `Game.exe`.
5. Lee `result.txt` y `peer_log.txt`.

Resultado esperado: el juego conecta como cliente, recibe una respuesta, acepta una conexión como servidor y responde.
