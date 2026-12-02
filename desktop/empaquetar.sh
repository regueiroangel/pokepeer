#!/bin/sh
# Compila PokePeer Desktop para Linux y deja el paquete en desktop/dist.
set -eu
cd "$(dirname "$0")"

cargo build --release -p pokepeer-desktop
target="${CARGO_TARGET_DIR:-target}"

version=$(sed -n 's/^version = "\([^"]*\)"/\1/p' Cargo.toml | head -n 1)
name="pokepeer-desktop-v$version-linux-x64"
mkdir -p "dist/$name"
cp "$target/release/pokepeer" LEEME.txt "dist/$name/"
chmod 755 "dist/$name/pokepeer"
rm -f "dist/$name.zip"
(cd "dist/$name" && zip -q -X "../$name.zip" pokepeer LEEME.txt)
(cd dist && sha256sum "$name.zip" > "$name.sha256")
echo "Listo: dist/$name.zip"
cat "dist/$name.sha256"
