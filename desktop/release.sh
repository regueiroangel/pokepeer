#!/bin/bash
# Genera los paquetes de una release desde Linux: prueba el instalador y
# compila Linux y Windows a la vez dentro de un contenedor. Necesita podman.
#   desktop/release.sh        deja los .zip y .sha256 en desktop/dist
# La cache (~5 GB) esta en ~/.cache/pokepeer-build; se puede borrar.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "${1:-}" != --dentro ]; then
  cache="${XDG_CACHE_HOME:-$HOME/.cache}/pokepeer-build"
  mkdir -p "$cache"/{target,registry,git} desktop/dist
  for f in src/p2p/*.rb; do
    cmp -s "$f" "dist/P2P/$(basename "$f")" || { echo "dist/P2P no coincide con $f" >&2; exit 1; }
  done
  podman build -q -t pokepeer-build desktop/release >/dev/null
  exec podman run --rm --memory 7g --security-opt label=disable \
    -v "$PWD:/w:ro" -v "$PWD/desktop/dist:/salida" -v "$cache/target:/target" \
    -v "$cache/registry:/opt/cargo/registry" -v "$cache/git:/opt/cargo/git" \
    pokepeer-build nice -n 10 bash /w/desktop/release.sh --dentro
fi

cd desktop
version=$(sed -n 's/^version = "\([^"]*\)"/\1/p' Cargo.toml | head -n 1)
grep -q "MOD_VERSION = \"$version\"" ../dist/P2P/protocol.rb ||
  { echo "Cargo.toml dice $version y dist/P2P/protocol.rb otra version" >&2; exit 1; }
win=x86_64-pc-windows-gnu
export CARGO_BUILD_JOBS=$(( ($(nproc) + 2) / 3 ))

# Cada compilacion con su carpeta: si la compartieran, cargo las pondria en cola.
tarea() { # nombre, orden...
  local nombre=$1 inicio=$SECONDS; shift
  if CARGO_TARGET_DIR=/target/$nombre "$@" >"/tmp/$nombre.log" 2>&1; then
    echo "$nombre: bien ($((SECONDS - inicio)) s)"
  else
    cat "/tmp/$nombre.log" >&2; echo "$nombre: FALLO" >&2; return 1
  fi
}
tarea pruebas cargo test --locked --workspace & p1=$!
tarea linux cargo build --locked --release -p pokepeer-desktop & p2=$!
tarea windows cargo build --locked --release -p pokepeer-desktop --target "$win" & p3=$!
fallo=0; for p in $p1 $p2 $p3; do wait "$p" || fallo=1; done
[ $fallo = 0 ] || exit 1
grep "test result" /tmp/pruebas.log

[ "$(/target/linux/release/pokepeer --version)" = "PokePeer $version" ] ||
  { echo "el binario de Linux no dice $version" >&2; exit 1; }

empaquetar() { # sistema, binario
  local nombre="pokepeer-v$version-$1-x64" dir
  dir=$(mktemp -d)
  cp "$2" LEEME.txt "$dir/"
  chmod 755 "$dir/$(basename "$2")"; chmod 644 "$dir/LEEME.txt"
  rm -f "/salida/$nombre.zip"
  # Deflate de siempre (lo abre cualquier descompresor), buscando mas.
  (cd "$dir" && 7z a -tzip -mm=Deflate -mx=9 -mfb=258 -mpass=15 "/salida/$nombre.zip" ./* >/dev/null)
  (cd /salida && sha256sum "$nombre.zip" | tee "$nombre.sha256")
}
empaquetar linux /target/linux/release/pokepeer & z1=$!
empaquetar windows "/target/windows/$win/release/pokepeer.exe" & z2=$!
wait $z1; wait $z2
