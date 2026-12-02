# Kit de Pokémon Añil

Copia sin cambios de `dist/P2P` de la rama `feat/pokemon-anil`, commit
`e7da623e994a025c53f9d2e66b5cb3d71fbe6807` (PokePeer 0.4.0-beta.4 adaptado a
Pokémon Añil, Essentials v21).

El kit de Pokémon Z no se copia: se toma directamente de `dist/P2P` de este mismo
árbol al compilar.

Para actualizarlo:

```sh
git ls-tree -r --name-only origin/feat/pokemon-anil dist/P2P | while read f; do
  git show "origin/feat/pokemon-anil:$f" > "desktop/payloads/anil/${f#dist/}"
done
```
