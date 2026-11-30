# PokePeer

**Modo online P2P para Pokémon Z** — proyecto privado de investigación y desarrollo.

> **Estado:** viabilidad técnica validada. Todavía no hay modo online jugable.
> El objetivo es batallas link e intercambios sin depender de un servidor pagado por el creador.

## Qué es esto

PokePeer investiga y desarrolla una capa online peer-to-peer para **Pokémon Z v2.19** (fan game de Eric Lostie, sobre Pokémon Essentials v16.x y mkxp-z).

La idea es que dos jugadores puedan:

- Verse y hablar en el mapa (fase posterior).
- **Intercambiar Pokémon.**
- **Combatir en batallas link.**

Sin un servidor central de juego: un jugador hace de host y el otro se conecta, o se usa una red virtual gratuita tipo Tailscale/ZeroTier cuando el NAT lo impide.

## Estado actual

| Área | Estado |
|---|---|
| Análisis del juego | Hecho |
| Extracción/repack de `Scripts.rxdata` | Hecho y probado |
| Inyección de scripts antes de `Main` | Hecho y probado |
| TCP cliente/servidor dentro del juego | Hecho y probado |
| UDP y modo no bloqueante | Hecho y probado |
| HTTP / IP pública | Hecho y probado |
| Núcleo P2P (`src/p2p/core.rb`) | Hecho y probado |
| Sesión/handshake | Pendiente |
| Intercambios | Pendiente |
| Batallas link | Pendiente |

## Evidencia técnica

Todo esto se probó dentro del runtime real del juego, no en teoría:

- `Game.exe` es **mkxp-z 1.3.0** con **Ruby 1.8.7** (no el player original de RMXP).
- Win32API y Winsock funcionan.
- No hace falta `WSAStartup`: Windows/mkxp ya lo inicializa.
- El juego trae `Data/Scripts.rxdata` con 255 scripts y unos 507 mapas.
- Una party de 6 Pokémon + entrenador serializa en **13.257 bytes** con `Marshal`.
- El núcleo P2P se ha probado como cliente y como servidor contra un peer Node.

## Estructura del repo

    docs/
      analysis-pokemon-z.md   # informe completo del análisis
      architecture.md         # diseño técnico del online
      roadmap.md              # plan por fases
    src/p2p/core.rb           # núcleo TCP no bloqueante + framing
    tools/
      extract_scripts.rb      # extrae Scripts.rxdata a .rb
      inject_script.rb        # inserta un script antes de Main
      net_smoke_test.rb       # prueba del núcleo dentro de mkxp-z
      peer_smoke.js           # peer Node para la prueba
    NOTICE.md

## Qué NO incluye el repo

- El juego completo.
- Assets, gráficos, audio, mapas, datos PBS.
- Los scripts originales extraídos de `Scripts.rxdata`.
- DLLs, ejecutables o partidas guardadas.
- Ruby portable.

El juego original se queda fuera por tamaño y por derechos de autor. Las herramientas permiten extraerlo/parchearlo en local.

## Empezar

1. Copia tu instalación original de Pokémon Z a una carpeta de trabajo.
2. Instala Ruby (RubyInstaller portable o el que prefieras).
3. Extrae los scripts:

       ruby tools/extract_scripts.rb "RUTA/Data/Scripts.rxdata" "salida/scripts"

4. Prepara un script de integración y insértalo antes de `Main`:

       ruby tools/inject_script.rb "RUTA/Data/Scripts.rxdata" "P2P Loader" "ruta/al/loader.rb"

5. Para probar solo el núcleo, usa `tools/net_smoke_test.rb` con un `customScript` de mkxp-z y el peer Node.

## Hoja de ruta

1. **Sesión P2P + handshake.**
2. **Intercambios.**
3. **Batalla link singles** (movimientos y cambios; sin objetos en la v1).
4. **Pulido:** objetos, mega, dobles, espejado de UI, reconexión.
5. **Internet fácil:** UPnP, Tailscale, packaging.

Detalle en `docs/roadmap.md`.

## Legal

Proyecto privado de fan. Pokémon y sus nombres son propiedad de Nintendo, Game Freak y Creatures. Pokémon Z pertenece a Eric Lostie y sus colaboradores. No se redistribuyen assets ni código del juego. Ver `NOTICE.md`.
