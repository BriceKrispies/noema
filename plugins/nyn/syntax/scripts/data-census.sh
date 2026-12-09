#!/usr/bin/env bash
# The data inputs of the valley's ten programs, as one TSV (WG-6645). Rows: role, class, format, readers, root, rel,
# bytes, sha256. `class` is json (held as its tree), text (held as lossless text, format named) or bin (held as bytes,
# format named; blob when over the store limit). `readers` names the programs that read the file (comma list, `-` when
# none reads it: the chain runs it, or it is compared by hash). `root` is one of: rho, nemora, target, inputs, plugin.
#
#   plugins/nyn/syntax/scripts/data-census.sh > plugins/nyn/syntax/DATA-INPUTS.tsv
#
# Roots default to the checkouts named in the task; override with RHO=, NEMORA=, TARGET=, INPUTS=. The chain logs in
# TARGET/world (top level) are not read by any program and are not in the census.
set -eu
HERE=$(cd "$(dirname "$0")/../../../.." && pwd)
RHO=${RHO:-/c/dev/rho}
NEMORA=${NEMORA:-/c/dev/nemora}
TARGET=${TARGET:-/c/dev/target3-r4}
INPUTS=${INPUTS:-C:/dev/noema/out/inputs}
PLUGIN=$HERE/plugins/nyn

rootdir() {
  case "$1" in
    rho) echo "$RHO";; nemora) echo "$NEMORA";; target) echo "$TARGET";;
    inputs) echo "$INPUTS";; plugin) echo "$PLUGIN";; *) echo "unknown root $1" >&2; exit 1;;
  esac
}

# class and format of a file, by its name
classify() {
  case "$1" in
    *.json) echo "json json";;
    *.ncam) echo "text nyn.ncam";;
    *.scene) echo "text nyn.scene";;
    *.names) echo "text nyn.names";;
    *.tsv) echo "text tsv";;
    */manifest.txt|manifest.txt) echo "text nyn.export.manifest";;
    */water.txt|water.txt) echo "text nyn.export.water";;
    architecture.txt) echo "text nyn.export.architecture";;
    opens.txt) echo "text nyn.log.opens";;
    *.txt) echo "text text";;
    *.py) echo "text python";;
    *.jpg) echo "bin jpeg";;
    *.png) echo "bin png";;
    *.pak) echo "bin pak";;
    *.f32) echo "bin f32-grid";;
    *.u8) echo "bin u8-grid";;
    *.f64) echo "bin f64-array";;
    placements_*.bin) echo "bin nyn.placements";;
    rock_shape_*.bin) echo "bin nyn.rock_shape";;
    impostor_*.bin) echo "bin nyn.impostor";;
    trees_canopy.bin) echo "bin nyn.trees_canopy";;
    *.bin) echo "bin bin";;
    *.idx) echo "bin world.idx";;
    *.exe) echo "bin pe-exe";;
    *.nmir) echo "bin nmir";;
    *) echo "bin unknown";;
  esac
}

# emit ROLE READERS ROOT REL: one row, read from the file (its size and hash), class and format by name
emit() {
  local role=$1 readers=$2 root=$3 rel=$4
  local path; path="$(rootdir "$root")/$rel"
  if [ ! -f "$path" ]; then
    printf '%s\t%s\t%s\t%s\t%s\t%s\tMISSING\tMISSING\n' "$role" "-" "-" "$readers" "$root" "$rel"
    return
  fi
  local cf; cf=$(classify "$rel")
  local bytes sha
  bytes=$(wc -c < "$path" | tr -d ' ')
  sha=$(sha256sum "$path" | cut -d' ' -f1)
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$role" "${cf% *}" "${cf#* }" "$readers" "$root" "$rel" "$bytes" "$sha"
}

printf 'role\tclass\tformat\treaders\troot\trel\tbytes\tsha256\n'

# textures: the 21 of BAKE-INPUTS.tsv, read by bake_textures and by bake_assets (--textures)
while IFS=$'\t' read -r kind sha name; do
  [ "$kind" = texture ] && emit texture "bake_textures,bake_assets" nemora "assets/source/polyhaven_textures/$name"
done < "$PLUGIN/BAKE-INPUTS.tsv"
# BAKE-INPUTS.tsv exe and nmir rows are not census rows: the record's files (out/build-noema4) are absent from the
# checkout, the NMIRs are not on disk, and the executables under TARGET/bake-tools hash differently from the record.
# No program reads them (the chain runs them).
# golden-1 and reference inputs of the render (CUTOVER-INPUTS.tsv): the scene, camera and names are read by nemora_render
while IFS=$'\t' read -r kind sha name; do
  case "$kind" in
    scene|ncam|names|manifest) emit golden1 nemora_render inputs "$name";;
    png) emit golden1-frame "-" inputs "$name";;
    reference) emit reference "-" inputs "$name";;
    tool) emit tool "-" plugin "${name#plugins/nyn/}";;
  esac
done < "$PLUGIN/CUTOVER-INPUTS.tsv"
# the valley's authored data: scenes, cameras, the floor table (nemora_render), the art looks (packed into looks.bin)
(cd "$RHO" && find tools/nemora_render/scenes tools/nemora_render/bench tools/nemora_render/floor -type f \( -name '*.scene' -o -name '*.ncam' -o -name '*.tsv' \) | LC_ALL=C sort) |
  while read -r rel; do emit scene-or-camera nemora_render rho "$rel"; done
(cd "$RHO" && find assets/art-looks -maxdepth 1 -type f -name '*.json' | LC_ALL=C sort) |
  while read -r rel; do emit art-look nemora_render rho "$rel"; done
# the bake chain's products, read by the later programs (BAKE.md section 6): directory decides the readers
(cd "$TARGET/world" && find export -type f | LC_ALL=C sort) |
  while read -r rel; do emit chain-product bake_assets,bake_placement,bake_terrain,bake_aggregates target "world/$rel"; done
(cd "$TARGET/world" && find assets -type f | LC_ALL=C sort) |
  while read -r rel; do emit chain-product world_index_valley,bake_textures target "world/$rel"; done
(cd "$TARGET/world" && find world -type f | LC_ALL=C sort) |
  while read -r rel; do emit chain-product bake_placement,bake_terrain,bake_aggregates target "world/$rel"; done
(cd "$TARGET/world" && find world_imp -type f | LC_ALL=C sort) |
  while read -r rel; do emit chain-product bake_impostor,nemora_render target "world/$rel"; done
