#!/usr/bin/env bash
# The inputs of a valley bake, by content hash (WG-6470): the texture sources, the NMIR of every tool, the flags, the tools'
# executables.  The world is reproducible from this list and the chain script; no path is part of the record (the texture
# directory is any directory holding the same files under the same relative names).
#
#   plugins/nyn/scripts/bake-inputs.sh TEXTURE_DIR NMIR_DIR TOOLS_DIR > plugins/nyn/BAKE-INPUTS.tsv
#
# Rows: kind <TAB> sha256 <TAB> name.  Kinds: texture (relative name), nmir (<tool>.nmir), exe (<tool>.exe), flags (the flags
# of the reference round, the sha256 of their text), program (what the chain passes positionally: see bake-chain.sh).
set -eu
TEX="$1"; NM="$2"; TL="$3"
(cd "$TEX" && find . -type f | LC_ALL=C sort | while read -r f; do printf 'texture\t%s\t%s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "${f#./}"; done)
for t in valley_export bake_assets world_index_valley bake_textures bake_placement bake_terrain bake_aggregates bake_impostor bake_light; do
  [ -f "$NM/$t/$t.nmir" ] && printf 'nmir\t%s\t%s.nmir\n' "$(sha256sum "$NM/$t/$t.nmir" | cut -d' ' -f1)" "$t"
  [ -f "$TL/$t/$t.exe" ] && printf 'exe\t%s\t%s.exe\n' "$(sha256sum "$TL/$t/$t.exe" | cut -d' ' -f1)" "$t"
done
for kv in "export:--ranges-r3 --hero-r4" "terrain:--meadow-r2 --flowers-s2 --hero-r4 --snow-r4" "placement:kit2" "bake_assets-heap-cap:12288" "textures-kit:kit2 lit_leaves lit_bark" "aggregates-kit:kit" "aggregates-skip:skip=15"; do
  printf 'flags\t%s\t%s = %s\n' "$(printf '%s' "${kv#*:}" | sha256sum | cut -d' ' -f1)" "${kv%%:*}" "${kv#*:}"
done
