# Prompt: interfaz Online con el look del juego

> Prompt listo para dar a un agente en una sesión futura. Trabaja SOLO en esto:
> dar al menú Online y sus pantallas el mismo formato visual que el resto del
> juego, extrayendo y reutilizando los gráficos del propio juego.

---

Eres el responsable de la capa visual de **PokePeer**, el mod online de
Pokemon Z (mkxp-z + Pokémon Essentials). Todo lo funcional ya funciona y está
en verde: conexión por código de sala, LAN/IP, intercambio con confirmación en
dos fases y combate link con lockstep. Tu única tarea es que **se vea como el
juego**, no como una ventana de sistema.

## Contexto del proyecto (léelo antes de tocar nada)

- Repositorio del mod: `D:\Dev\PokePeer\pokepeer-online` (rama `main`).
  - `src/p2p/*.rb` es la fuente; `dist/` es el kit espejo que se instala en el
    juego (`test/test_dist_kit.rb` comprueba que espejo y fuente son iguales:
    si tocas `src/`, regenera/copiar a `dist/`).
  - Suite: `ruby test/run_all.rb` con el Ruby 1.8.7 de 32 bits del juego:
    `D:\Dev\PokePeer\analysis\tools\ruby187\ruby-1.8.7-p374-i386-mingw32\bin\ruby.exe`.
    Estado actual: **279 tests, 0 fallos**. Deben seguir en verde.
  - El menú Online está en `src/p2p/menu.rb`: usa `Window_CommandPokemon`
    (comandos) y `Window_UnformattedTextPokemon` (estado), con el skin por
    defecto de mkxp. Los menús se eligen por nombre
    (`P2P::MenuModel::COMMANDS.index("Salir")`), nunca por índice fijo.
  - `src/p2p/trade_ui.rb` (intercambio) y `src/p2p/battle_engine.rb` (combate)
    ya reutilizan pantallas del juego; no las rompas.
  - `src/p2p_loader.rb` distingue `PURE_FILES` / `UI_FILES`: solo `menu.rb` (y
    lo que añadas de UI) carga tarde, cuando el juego ya tiene las ventanas.
- Copia del juego instalada con la beta actual:
  `D:\Dev\PokePeer\Pokemon Z v2.19` (no abras su `Game.exe` sin pedirlo antes:
  puede estar el PC en uso).
- Copias de prueba donde puedes lanzar el juego sin miedo:
  `D:\Dev\PokePeer\analysis\onlinetest`, `analysis\tradetest_a`,
  `analysis\tradetest_b` (instálales el kit igual: ver `dist/README.md`).

## Objetivo

Que **todas** las pantallas de PokePeer tengan el formato visual del juego:

1. **Menú Online (F7)**: hoy es una lista de texto. Tiene que parecerse al
   resto de menús de Essentials (mismo windowskin que usan los menús del
   juego, mismo tipo de letra, cursor de selección con flecha, fondo
   semitransparente como los letreros de diálogo).
2. **Ventana de estado** (`connected`, `esperando...`): formato de letrero de
   diálogo del juego (bordes y fondo de `Graphics/Windowskins/`).
3. **Pantallas de código de sala** (mostrar el código, pegar el de vuelta):
   mismo estilo que los cuadros de texto del juego.
4. **Aviso de reto a combate** en el mapa («X te reta… ¿Aceptas?»): debe ser
   indistinguible de un diálogo nativo.
5. Si el juego tiene imágenes UI reutilizables (marcos de letreros, marcos de
   confirmación, fondo de menú), **extraerlas de las carpetas del juego y
   usarlas**, no dibujar nada a mano que choque con el estilo.

## Dónde están los gráficos del juego

- `Graphics/Windowskins/` (118 ficheros): skins de ventana usables con
  `self.skin = "nombre"` (sin extensión). Mirad cuál usan los menús del juego.
- `Graphics/Pictures/` (1063 ficheros): marcos, fondos y letreros (ojo a
  `Jess_Letreros`).
- `Graphics/Titles/`, `Graphics/Battlebacks/`: solo si justificas su uso.
- El how-to de ventanas del juego está en sus scripts: `051 - SpriteWindow.rb`
  (clases `Window_*Pokemon`, cómo se aplica el skin, `newWithSize`) y en los
  scripts de menús/UI que vienen después. En el juego los scripts viven
  empaquetados en `Data/Scripts.rxdata`; hay herramientas para leerlos en
  `D:\Dev\PokePeer\pokepeer-online\tools\extract_scripts.rb` y copias ya
  extraídas del análisis en `D:\Dev\PokePeer\analysis\`.

## Cómo trabajar (en este orden)

1. **Inventario**: lista las windowskins/Pictures candidatas, identifica con
   qué skin y fuente dibuja el juego sus menús nativos (lee los scripts del
   juego, no supongas). Escribe el resultado en `docs/interfaz.md` junto con
   el diseño elegido (mockup textual: posición, tamaños, qué imagen va dónde).
2. **Implementa** en `src/p2p/menu.rb` (y ficheros nuevos de UI si hace
   falta, añadiéndolos a `UI_FILES` en el loader):
   - Reutiliza las clases de ventana del juego cuando existan
     (`Window_CommandPokemon`, `Window_UnformattedTextPokemon`) y solo cambia
     skin/fuente/posición; crea clases propias solo si es imposible así.
   - Todo dentro de `if defined?(Window_...)` con fallback al texto simple
     actual: si el skin no carga, el menú tiene que seguir funcionando.
   - Respeta Ruby 1.8.7: sin `Encoding`, sin `__dir__`, sin llamadas
     encadenadas nuevas, sin `Symbol#to_proc` con argumentos, etc.
3. **Pruebas**: la suite debe seguir en 279+ verde. Añade tests que
   comprueben lo verificable sin juego (p. ej. que el menú asigna el skin,
   que el fallback funciona si la clase no existe). Nada de testear píxeles.
4. **Prueba en el juego** (solo en las copias de `analysis/`, nunca en la
   carpeta del juego real mientras se use): instala el kit, lanza `Game.exe`,
   entra con F7 y haz capturas (`tools/ingame_shots.ps1` ya existe). Si el
   usuario está con el PC, pregunta antes de abrir ventanas.
5. **Cierra**: CHANGELOG (sección nueva), `dist/` sincronizado, merge a
   `main`, tag `vX.Y.Z` nuevo, zip del kit en
   `D:\Dev\PokePeer\analysis\release\` y, si supera la prueba en el juego,
   aplica el kit a `D:\Dev\PokePeer\Pokemon Z v2.19`.

## Líneas rojas (no negociables)

- No repaquear `Data/Scripts.rxdata`: solo la carpeta `P2P\` y `mkxp.json`.
- No tocar el flujo de red ni los protocolos (tipos de mensaje, codecs,
  lockstep): esto es SOLO presentación. Si algo de UI obliga a cambiar un
  protocolo, para y propón antes.
- Los errores del menú siguen explicándose en pantalla (no silenciar `rescue`).
- Ctrl+V en el prompt (hook de `Window_TextEntry_Keyboard`) tiene que seguir
  funcionando.
- La suite completa en verde es un requisito para cualquier merge.
- El idioma de todo el repo (código, comentarios, docs, commits) es español.
