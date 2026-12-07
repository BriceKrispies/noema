#!/usr/bin/env bash
# A bake of the valley's light with another sun, into a fresh directory, from Noema-built tools under the sandbox (WG-6470).
#
#   plugins/nyn/scripts/bake-sun.sh --tools DIR --world WORLD --export EXPORT --out FRESH --azimuth DEG --elevation DEG
#                                   [--mem BYTES] [--wall MS] [--products 123] [--switches] [--telemetry [HZ]]
#
# The sun is not a flag of valley_export: it is the constant `sun_dir()` (tools/valley_export/src/world.nyn:16, direction
# (0.66, 0.60, -0.45), azimuth 55.713124, elevation 36.910792) which `valley_export` writes as the `[[sun_key]]` of
# `camera_hero.ncam` (world.nyn:152-153), and `bake_light` reads only that key (engine/bake_light/src/sun.nyn:39-40; no other
# bake tool reads it).  So a bake with another sun is `bake_light` over a copy of the export whose sun_key says so; the
# baked world (WORLD, e.g. world_imp of the chain) and the export are inputs and are not touched.
#   OUT/export/   the export's files (hard links) except camera_hero.ncam, written with the new sun (same 6-decimal text)
#   OUT/light/    light_atlas.bin, light_assets.bin, light_instances.bin
set -eu
HERE="$(cd "$(dirname "$0")/../../.." && pwd -W)"
DEMO="$HERE/.lake/build/bin/noema-sandbox-demo.exe"
TOOLS=""; WORLD=""; EXP=""; OUT=""; AZ=""; EL=""; MEM=17179869184; WALL=7200000; PRODUCTS=123; SW=0; TEL=0; HZ=200
while [ $# -gt 0 ]; do case "$1" in
  --tools) TOOLS="$2"; shift 2;; --world) WORLD="$2"; shift 2;; --export) EXP="$2"; shift 2;; --out) OUT="$2"; shift 2;;
  --azimuth) AZ="$2"; shift 2;; --elevation) EL="$2"; shift 2;; --mem) MEM="$2"; shift 2;; --wall) WALL="$2"; shift 2;;
  --products) PRODUCTS="$2"; shift 2;; --switches) SW=1; shift;;
  --telemetry) TEL=1; if [ "${2:-}" -eq "${2:-}" ] 2>/dev/null; then HZ="$2"; shift; fi; shift;;
  *) echo "unknown option $1" >&2; exit 2;; esac; done
[ -n "$TOOLS$WORLD$EXP$OUT$AZ$EL" ] && [ -n "$TOOLS" ] && [ -n "$WORLD" ] && [ -n "$EXP" ] && [ -n "$OUT" ] && [ -n "$AZ" ] && [ -n "$EL" ] || { echo "usage: see the header" >&2; exit 2; }
if [ -e "$OUT" ] && [ -n "$(ls -A "$OUT")" ]; then echo "$OUT is not empty: use a fresh dir" >&2; exit 2; fi
WORLD="$(cd "$WORLD" && pwd -W)"; EXP="$(cd "$EXP" && pwd -W)"; TOOLS="$(cd "$TOOLS" && pwd -W)"
mkdir -p "$OUT/export" "$OUT/light"; OUT="$(cd "$OUT" && pwd -W)"
for f in "$EXP"/*; do b="$(basename "$f")"; [ "$b" = camera_hero.ncam ] || ln "$f" "$OUT/export/$b" 2>/dev/null || cp "$f" "$OUT/export/$b"; done
python -I - "$EXP/camera_hero.ncam" "$OUT/export/camera_hero.ncam" "$AZ" "$EL" <<'P'
import sys
src, dst, az, el = sys.argv[1:5]
t = open(src, newline='').read()
out = []
for line in t.split('\n'):
    if line.startswith('azimuth_deg = '): line = 'azimuth_deg = %.6f' % float(az)
    elif line.startswith('elevation_deg = '): line = 'elevation_deg = %.6f' % float(el)
    out.append(line)
open(dst, 'w', newline='').write('\n'.join(out))
P
sw=(); [ "$SW" = 1 ] && sw=(--allow-read "$WORLD" --allow-read "$OUT/export" --allow-write "$OUT")
[ "$TEL" = 1 ] && sw+=(--telemetry "$OUT/light.ntel" --telemetry-hz "$HZ")
exe="$TOOLS/bake_light/bake_light.exe"; [ -f "$exe" ] || exe="$TOOLS/bake_light.exe"
"$DEMO" "$exe" --grant-r "$WORLD" --grant-r "$OUT/export" --grant-w "$OUT" --mem "$MEM" --cpu 36000000 --wall "$WALL" -- \
  "${sw[@]}" "$WORLD" "$OUT/export" "$OUT/light" "$PRODUCTS" --ticks 1000000000 | tee "$OUT/bake_light.log"
