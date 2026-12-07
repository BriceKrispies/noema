#!/usr/bin/env bash
# The valley's world bake chain, run from Noema-built tools, every step under noema-sandbox-demo (WG-6470).
#
# The steps, flags and positional arguments are those of nyn's scripts/valley_bake_chain.ps1 at the reference round
# (round 4: export `--ranges-r3 --hero-r4`, terrain `--meadow-r2 --flowers-s2 --hero-r4 --snow-r4`, placement `kit2`),
# written out in docs form in plugins/nyn/BAKE.md section 5.  Nothing here reads nyn: the tools are executables Noema built
# from NMIR (plugins/nyn/NynBuild.lean), the texture sources are a directory of JPEG files.
#
#   plugins/nyn/scripts/bake-chain.sh --tools DIR --out FRESH_DIR --textures DIR [options]
#
#   --tools DIR       holds <tool>/<tool>.exe as written by noemanynbuild (--out DIR/..), or <tool>.exe directly
#   --out DIR         a fresh directory (must not exist or be empty): export/ assets/ world/ world_imp/ and the step logs
#   --textures DIR    the Poly Haven texture sets (<set>/<set>_{diff,nor_gl,arm}_2k.jpg)
#   --only N[,N...]   run only these steps (1..9), for a resumed run; the earlier steps' outputs must be in --out
#   --mem BYTES       memory cap of every step (default 17179869184 = 16 GiB; bake runs may use 16 GiB)
#   --wall MS         wall limit of every step (default 3600000)
#   --export-flags S  default '--ranges-r3 --hero-r4'
#   --terrain-flags S default '--meadow-r2 --flowers-s2 --hero-r4 --snow-r4'
#   --placement S     default 'kit2'
#   --heap-cap MIB    bake_assets state heap reservation (default 12288)
#   --switches        pass --allow-read/--allow-write (tools built with Noema's own file effects, which are default deny)
#   --telemetry [HZ]  also pass --telemetry <out>/NN-name.ntel (and --telemetry-hz HZ) to every step (WG-6472); needs --switches;
#                     read a trace with `noema-telreport <file> --exe <tool.exe>`
#
# Each step runs `noema-sandbox-demo <exe> --grant-w OUT [--grant-r TEXTURES] --mem .. --cpu .. --wall .. -- <args>`: an
# AppContainer with a Job Object; the only write grant is the output directory.  The step's standard output and error are
# written to <out>/NN-name.log and NN-name.err, the sandbox's EXIT line to NN-name.exit; the chain stops at the first step
# whose exit is not 42 (or 0 for valley_export).
set -u
HERE="$(cd "$(dirname "$0")/../../.." && pwd -W)"
DEMO="$HERE/.lake/build/bin/noema-sandbox-demo.exe"
TOOLS=""; OUT=""; TEX=""; ONLY="1,2,3,4,5,6,7,8,9"; MEM=17179869184; WALL=3600000; CPU=36000000
XF='--ranges-r3 --hero-r4'; TF='--meadow-r2 --flowers-s2 --hero-r4 --snow-r4'; PF='kit2'; HEAP=12288; SW=0; TEL=0; TELHZ=1000
while [ $# -gt 0 ]; do
  case "$1" in
    --tools) TOOLS="$2"; shift 2;; --out) OUT="$2"; shift 2;; --textures) TEX="$2"; shift 2;;
    --only) ONLY="$2"; shift 2;; --mem) MEM="$2"; shift 2;; --wall) WALL="$2"; shift 2;;
    --export-flags) XF="$2"; shift 2;; --terrain-flags) TF="$2"; shift 2;; --placement) PF="$2"; shift 2;;
    --heap-cap) HEAP="$2"; shift 2;; --switches) SW=1; shift;; --telemetry) TEL=1; if [ "${2:-}" -eq "${2:-}" ] 2>/dev/null; then TELHZ="$2"; shift; fi; shift;;
    *) echo "unknown option $1" >&2; exit 2;;
  esac
done
[ -n "$TOOLS" ] && [ -n "$OUT" ] && [ -n "$TEX" ] || { echo "usage: bake-chain.sh --tools DIR --out DIR --textures DIR" >&2; exit 2; }
TOOLS="$(cd "$TOOLS" && pwd -W)"; TEX="$(cd "$TEX" && pwd -W)"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd -W)"
if [ "$ONLY" = "1,2,3,4,5,6,7,8,9" ] && [ -n "$(ls -A "$OUT")" ]; then echo "$OUT is not empty: use a fresh dir" >&2; exit 2; fi
E="$OUT/export"; A="$OUT/assets"; V="$OUT/world"; VI="$OUT/world_imp"
mkdir -p "$E" "$A" "$V"
TK="--ticks 1000000000"
exe() { if [ -f "$TOOLS/$1/$1.exe" ]; then echo "$TOOLS/$1/$1.exe"; else echo "$TOOLS/$1.exe"; fi; }
want() { case ",$ONLY," in *",$1,"*) return 0;; esac; return 1; }
# one step: NN name tool read-grants... -- arguments
step() {
  local nn="$1" name="$2" tool="$3"; shift 3
  local grants=(); while [ "$1" != "--" ]; do grants+=("$1"); shift; done; shift
  local t0=$(date +%s)
  local sw=()
  if [ "$SW" = 1 ]; then sw=(--allow-read "$OUT" --allow-write "$OUT"); for g in "${grants[@]}"; do sw+=(--allow-read "$g"); done; fi
  if [ "$TEL" = 1 ]; then sw+=(--telemetry "$OUT/$nn-$name.ntel" --telemetry-hz "$TELHZ"); fi
  local gr=(); for g in "${grants[@]}"; do gr+=(--grant-r "$g"); done
  "$DEMO" "$(exe "$tool")" --grant-w "$OUT" "${gr[@]}" --mem "$MEM" --cpu "$CPU" --wall "$WALL" -- "${sw[@]}" "$@" \
    > "$OUT/$nn-$name.raw" 2> "$OUT/$nn-$name.err"
  grep -a '^EXIT ' "$OUT/$nn-$name.raw" > "$OUT/$nn-$name.exit"
  grep -a -v '^EXIT ' "$OUT/$nn-$name.raw" > "$OUT/$nn-$name.log"; rm -f "$OUT/$nn-$name.raw"
  local code; code=$(sed -n 's/^EXIT \([0-9]*\) .*/\1/p' "$OUT/$nn-$name.exit")
  echo "$nn-$name exit=$code wall_s=$(( $(date +%s) - t0 )) $(cat "$OUT/$nn-$name.exit")" | tee -a "$OUT/times.txt"
  if [ "$code" != 42 ] && [ "$code" != 0 ]; then echo "$nn-$name failed with exit $code; see $OUT/$nn-$name.err" >&2; exit 1; fi
}
spill() { for f in "$1"/spill_*.bin; do [ -f "$f" ] && { echo "removing bake scratch $f" | tee -a "$OUT/times.txt"; rm -f "$f"; }; done; }
asset_args() {
  local a="$A"
  for t in beech:7 beech:21 oak:3 oak:17 lime:5 lime:29 beech_forest:11 beech_forest:13 oak_edge:1 lime_edge:2 beech_edge:3 hazel:1 hazel:4 hawthorn:1 hawthorn:6; do a="$a procedural:broadleaf:$t"; done
  for s in 0 1 2 3 4 5 6 7 8 9; do for v in 0 1 2; do a="$a mesh:rock:$E/rock_shape_$s.bin:$v"; done; done
  for k in log2:3 log2:11 log2:19 fern:5 fern:17; do a="$a procedural:kit:$k"; done
  echo "$a procedural:cliff:$E --lit-leaves --lit-bark --pos-error --textures=$TEX --heap-cap $HEAP --ticks 1000000000"
}
T0=$(date +%s)
echo "tools $TOOLS; export flags '$XF'; terrain flags '$TF'; placement '$PF'" | tee -a "$OUT/times.txt"
want 1 && step 01 valley_export valley_export -- "$E" $XF $TK
want 2 && step 02 bake_assets bake_assets "$TEX" -- $(asset_args)
want 3 && step 03 world_index_valley world_index_valley -- "$A" "$V" $TK
if want 4; then
  [ -e "$V/assets.pak" ] || ln "$A/assets.pak" "$V/assets.pak"
  step 04 bake_textures bake_textures "$TEX" -- "$V" "$TEX" "$V" kit2 lit_leaves lit_bark $TK
fi
want 5 && step 05 bake_placement bake_placement -- valley "$V" "$V" "$E" $PF $TK
want 6 && step 06 bake_terrain bake_terrain -- valley "$V" "$V" "$E" "$V/trees_canopy.bin" $TF $TK
want 7 && { step 07 bake_aggregates bake_aggregates -- "$V" "$V" "$V/positions.f64" valley "$E" kit $TK; spill "$V"; }
if want 8; then
  mkdir -p "$VI"
  for f in "$V"/*; do b="$(basename "$f")"; case "$b" in cells_L*.pak|world.idx) ;; *) [ -f "$f" ] && [ ! -e "$VI/$b" ] && ln "$f" "$VI/$b";; esac; done
  [ -e "$VI/world.idx" ] || cp "$V/world.idx" "$VI/world.idx"
  step 08 bake_aggregates_skip15 bake_aggregates -- "$V" "$VI" "$V/positions.f64" valley "$E" kit skip=15 $TK; spill "$VI"
fi
want 9 && step 09 bake_impostor bake_impostor -- "$VI" "$VI" $TK
echo "total wall_s=$(( $(date +%s) - T0 ))" | tee -a "$OUT/times.txt"
echo "done: world $VI"
