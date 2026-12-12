#!/usr/bin/env bash
# The whole ingest of one TypeScript project, every stage traced (WG-6711). Any TypeScript project in a git checkout:
#   TSLIB=<dir of the pinned typescript lib> scripts/ts-ingest.sh PROJECT OUT [BUDGET_MS]
# PROJECT is a directory holding tsconfig.json inside a git checkout; OUT must not exist. Stages, in dependency order:
#   files    the tracked files under PROJECT (`git ls-files -s -z`, the input of every layer-1 ingest)
#   kinds    the node-kind tables of the grammars (nsyn-export kinds)
#   toolchain the TypeScript compiler the repository declares (plugins/typescript/export/toolchain.cjs, WG-6726)
#   bundle   layer 1: every tracked file parsed by its grammar (nsyn-export bundle)
#   plan     the programs of the project, as its build finds them (tsexport.cjs --plan-out, WG-6725, WG-6733): every
#            tsconfig*.json of PROJECT and of each workspace package inside it, and every project reference; each file
#            is tried with the configurations that include it, the most specific first, falling back level by level
#   then, for each program N (the smallest, most specific first):
#   export   the checker export of program N with the compiler it declares (Node, tsexport.cjs); a file its checker
#            rejects is refused by name, its errors in OUT/export-N.tsx1.refused.tsv
#            A program with no file to check is skipped, recorded with its configuration path in stages.tsv; one whose roots and
#            options are those of an earlier program, and whose files that program rejected, reads its check (check-<hash>.json
#            beside the exports) instead of checking the whole program again (WG-6761).
#   census   the TypeScript census (noema-ts census)
#   jscensus the layer-3 translation of every function and class (noema-ts js-census)
#   commit   layer 1 into a fresh store OUT/store.db (noema-syntax commit)
#   l2       for each program: the ts-checked constructs and their links into the store (noema-ts query-l2)
# The exports, census and translation run before the store commit: they need no store; l2 needs both.
# Every program runs under the sandbox launcher with an 8 GB memory cap and a wall limit; the launcher writes its own
# trace (the job's CPU, peak memory, wall, limits hit). The checkout and PROJECT are read through tree grants (WG-6713):
# granted on first use, kept and reused by later launches and runs (`noema-sandbox-demo --tree-list`, `--tree-revoke
# DIR`), so no launch rewrites the ACLs of the whole checkout. BUDGET_MS (default: none) is the wall budget of the stages:
# each stage gets what is left, and the run stops at the first stage killed at a limit or when the budget is spent (a
# stage that fails is recorded and the run goes on; a later stage whose input is missing fails by name).
# Telemetry (WG-6760): the run is a folder of the run journal, printed by `noema runs begin` (its path is the first line of
# the driver's header in the profile). Every stage writes its NN-STAGE*.jsonl there; this script writes 00-driver.jsonl (one
# span per stage); `noema telemetry profile` of that folder merges them (OUT/profile.txt). `noema runs list` shows the run.
# Needs: lake build noemacli noemats noemasyntax noemasandboxdemo; plugins/syntax/exporter built.
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -ge 2 ] && [ ! -e "$2" ] || { echo "usage: $0 PROJECT OUT (not existing) [BUDGET_MS]" >&2; exit 2; }
: "${TSLIB:?set TSLIB to the directory holding the pinned typescript.js (plugins/typescript/pins.json), the fallback}"
PROJECT="$(cd "$1" && pwd)"; OUT="$2"; BUDGET="${3:-0}"
mkdir -p "$OUT/kinds"
OUT="$(cd "$OUT" && pwd)"
ROOT="$(git -C "$PROJECT" rev-parse --show-toplevel)"
REL="$(realpath --relative-to="$ROOT" "$PROJECT")"; [ "$REL" = . ] && REL=""
REPO="$(basename "$ROOT")"; REV="$(git -C "$ROOT" rev-parse HEAD)"
# WG-6760: the run is a run of the run journal (%LOCALAPPDATA%\Noema\runs, or NOEMA_RUNS_DIR): its folder holds every
# stage's trace, and run.json records the command, exit code and peaks. The owner is this script (its Windows pid, from
# /proc). NOEMA_JOURNAL=off keeps the traces in OUT/telemetry instead.
NOEMA_CLI=.lake/build/bin/noema.exe
if [ "${NOEMA_JOURNAL:-}" = off ]; then
  mkdir -p "$OUT/telemetry"; T="$OUT/telemetry"; RUN="ts-ingest-$(date +%Y%m%dT%H%M%S)-$$"
else
  RUNDIR_WIN="$("$NOEMA_CLI" runs begin "$(cat /proc/$$/winpid)" bash scripts/ts-ingest.sh "$PROJECT" "$OUT")"
  RUNDIR="$(cygpath -u "$RUNDIR_WIN")"; T="$RUNDIR"; RUN="$(basename "$RUNDIR")"
  export NOEMA_RUN_DIR="$RUNDIR_WIN"
fi
# the run ends (exit code, peaks, run.json) however the script ends
trap 'rc=$?; if [ -n "${RUNDIR_WIN:-}" ]; then "$NOEMA_CLI" runs end "$RUNDIR_WIN" "$rc" >/dev/null || true; fi' EXIT
NODE='C:\Program Files\nodejs\node.exe'
S=plugins/syntax/scripts/sandboxed.sh
m() { cygpath -m "$1"; }
w() { cygpath -w "$1"; }

# the driver's own trace: one span per stage, on the run's timeline
T0=$(date +%s%N); DRV="$T/00-driver.jsonl"; SPAN=0
printf '{"schema":"noema-telemetry","version":1,"unit":"ns","clock":"date","pid":%d,"epoch_ns":%s,"run":"%s","process":"driver"}\n' $$ "$T0" "$RUN" > "$DRV"
now() { echo $(( $(date +%s%N) - T0 )); }
tb() { SPAN=$((SPAN + 1)); printf '{"k":"b","id":%d,"p":0,"n":"stage.%s","t":%s,"tid":1}\n' $SPAN "$1" "$(now)" >> "$DRV"; }
te() { printf '{"k":"e","id":%d,"t":%s,"tid":1}\n' $SPAN "$(now)" >> "$DRV"; }
left() { if [ "$BUDGET" -gt 0 ]; then echo $(( BUDGET - ($(date +%s%N) - B0) / 1000000 )); else echo 600000; fi; }
: > "$OUT/stages.tsv"
# `stage NN NAME CMD...`: runs one launch with what is left of the budget; records its EXIT line; stops the run when the
# stage was killed at a limit or the budget is spent
stage() {
  local nn="$1" name="$2"; shift 2
  local wall; wall=$(left)
  if [ "$wall" -le 1000 ]; then echo "budget spent before stage $name" | tee -a "$OUT/stages.tsv"; finish; fi
  echo "== $name (wall limit ${wall} ms)"
  tb "$name"
  export NOEMA_WALL_MS="$wall" NOEMA_LAUNCHER_TELEMETRY="$(m "$T/$nn-$name.launcher.jsonl")"
  "$@" > "$OUT/$nn-$name.out" 2> "$OUT/$nn-$name.err" || true
  te
  local ex; ex=$(tr -d '\r' < "$OUT/$nn-$name.out" | grep '^EXIT' | tail -1 || true)
  # a launch the sandbox refused (e.g. `sandbox.output-limit`, WG-6742) has no EXIT line: record the refusal
  [ -n "$ex" ] || ex=$(tr -d '\r' < "$OUT/$nn-$name.err" | grep '^LAUNCH-ERROR' | tail -1 || true)
  printf '%s\t%s\n' "$name" "${ex:-no EXIT line}" >> "$OUT/stages.tsv"
  echo "   ${ex:-no EXIT line}"
  case "$ex" in
    *timedOut=true*|*mem=true*|*cpu=true*) echo "stage $name hit a limit: the run stops here" | tee -a "$OUT/stages.tsv"; finish;;
    "EXIT 0 "*) ;;
    *) echo "stage $name did not succeed (see $OUT/$nn-$name.out, .err)" | tee -a "$OUT/stages.tsv";;
  esac
}
finish() {
  echo "== profile"
  NOEMA_WALL_MS=600000 NOEMA_LAUNCHER_TELEMETRY="" bash "$S" noema --ro "$T" -- telemetry profile "$(m "$T")" \
    | tr -d '\r' | grep -v '^EXIT' > "$OUT/profile.txt" || true
  echo "profile: $OUT/profile.txt"
  exit 0
}
tel() { echo "--telemetry=$(m "$T/$1.jsonl")" "--telemetry-run=$RUN"; }

tb files
( cd "$ROOT" && git ls-files -s -z -- "${REL:-.}" ) > "$OUT/lsfiles.bin"
( cd "$ROOT" && git ls-files -- "${REL:-.}" ) | LC_ALL=C sort > "$OUT/files.txt"
te
echo "files: $(wc -l < "$OUT/files.txt") tracked under ${REL:-the root} of $REPO at $REV"

tb kinds
for g in bash css csharp go html javascript json markdown python rust sql toml tsx typescript yaml; do
  NOEMA_LAUNCHER_TELEMETRY="" bash "$S" nsyn --rw "$OUT/kinds" -- kinds --grammar $g | grep -P '^\d+\t' > "$OUT/kinds/$g.tsv"
done
te
# the compiler the repository declares (WG-6726, plugins/typescript/TOOLCHAIN.md): from the verified store, fetched
# once on a miss; the pinned TSLIB when the repository declares none. Not sandboxed: a miss reaches the npm registry.
tb toolchain
TC="$(node "$(w "$PWD/plugins/typescript/export/toolchain.cjs")" resolve --repo "$(w "$ROOT")" --project "$(w "$PROJECT")" \
  --pinned "$TSLIB" --out "$(w "$OUT/toolchain.json")" $(tel 00-toolchain) | tr -d '\r')" \
  || { te; echo "toolchain refused (see above)" | tee -a "$OUT/stages.tsv"; exit 1; }
te
echo "$TC" | sed 's/^/toolchain: /'
TSUSE="$(echo "$TC" | sed -n 's/^TSLIB //p')"
# the programs (WG-6725): only the project's configuration files are read, with the declared compiler's config parser
tb plan
NOEMA_WALL_MS=120000 NOEMA_LAUNCHER_TELEMETRY="" .lake/build/bin/noema-sandbox-demo.exe "$NODE" \
  --grant-tree-r "$(w "$ROOT")" --grant-r "$(w "$PWD/plugins/typescript/export")" --grant-r "$TSUSE" --grant-w "$(w "$OUT")" \
  --mem 2000000000 --cpu 120000 --wall 120000 -- --preserve-symlinks --preserve-symlinks-main \
  "$(w "$PWD/plugins/typescript/export/tsexport.cjs")" --tslib "$TSUSE" --project "$(w "$PROJECT/tsconfig.json")" \
  --repo "$(w "$ROOT")" --plan-out "$(w "$OUT/plan.json")" $(tel 00-plan) | tr -d '\r' | grep -v '^EXIT' | tee "$OUT/plan.txt"
te
NPROG=$(grep -c '^PROGRAM ' "$OUT/plan.txt" || true)
[ "$NPROG" -gt 0 ] || { echo "no programs (see $OUT/plan.txt)" | tee -a "$OUT/stages.tsv"; exit 1; }
# the budget covers the stages over the codebase; the file list, the kind tables and the toolchain come before it
B0=$(date +%s%N)

stage 01 bundle bash "$S" nsyn --ro-tree "$ROOT" --rw "$OUT" -- bundle --base "$(m "$ROOT")" --out "$(m "$OUT/l1.nsyb")" \
  --refusals "$(m "$OUT/refusals.tsv")" --list "$(m "$OUT/files.txt")" $(tel 01-bundle)

# node under the launcher directly (the limits and the launcher's trace are read when the stage runs); program $1 of the
# plan with the compiler its own directory declares (toolchain.cjs resolve, a store hit after the first)
node_export() {
  local i="$1" dir tc tsl
  local line; line="$(grep "^PROGRAM $i " "$OUT/plan.txt")"
  local cfg rank prior=()
  cfg="$(echo "$line" | sed 's/^PROGRAM [0-9]* \(.*\) [0-9]* files rank [0-9]*\/[0-9]*$/\1/')"
  rank="$(echo "$line" | sed 's/.* rank \([0-9]*\)\/.*/\1/')"
  # a later configuration of a tie group checks only what the previous one rejected (WG-6733)
  if [ "$rank" -gt 0 ]; then prior=(--prior "$(w "$OUT/export-$((i - 1)).tsx1.retry.tsv")"); fi
  dir="$(dirname "$PROJECT/$cfg")"
  tc="$(node "$(w "$PWD/plugins/typescript/export/toolchain.cjs")" resolve --repo "$(w "$ROOT")" --project "$(w "$dir")" \
    --pinned "$TSLIB" --out "$(w "$OUT/toolchain-$i.json")" | tr -d '\r')" || { echo "toolchain of program $i refused"; return 1; }
  tsl="$(echo "$tc" | sed -n 's/^TSLIB //p')"
  .lake/build/bin/noema-sandbox-demo.exe "$NODE" --telemetry="$NOEMA_LAUNCHER_TELEMETRY" \
    --grant-tree-r "$(w "$ROOT")" --grant-r "$(w "$PWD/plugins/typescript/export")" --grant-r "$tsl" --grant-w "$(w "$OUT")" \
    --mem 8000000000 --cpu 1800000 --wall "$NOEMA_WALL_MS" -- --preserve-symlinks --preserve-symlinks-main \
    "$(w "$PWD/plugins/typescript/export/tsexport.cjs")" --tslib "$tsl" --project "$(w "$PROJECT/tsconfig.json")" \
    --plan "$(w "$OUT/plan.json")" --program "$i" "${prior[@]}" \
    --toolchain "$(w "$OUT/toolchain-$i.json")" --out "$(w "$OUT/export-$i.tsx1")" $(tel "02-export-$i")
}
# whether program $1 has files to check: a later configuration of a tie group has none when the previous one accepted all
has_files() {
  local i="$1"
  grep -q "^PROGRAM $i .* rank 0/" "$OUT/plan.txt" && return 0
  [ -s "$OUT/export-$((i - 1)).tsx1.retry.tsv" ] && grep -qv $'^-\t' "$OUT/export-$((i - 1)).tsx1.retry.tsv"
}
for i in $(seq 0 $((NPROG - 1))); do
  if ! has_files "$i"; then
    printf 'export-%s\tskipped (%s): the earlier configurations of its tie group accepted every file, it owns none\n' "$i" \
      "$(grep "^PROGRAM $i " "$OUT/plan.txt" | sed 's/^PROGRAM [0-9]* \(.*\) [0-9]* files rank .*$/\1/')" >> "$OUT/stages.tsv"; continue
  fi
  stage 02 "export-$i" node_export "$i"
  stage 04 "census-$i" bash "$S" noema-ts --ro "$OUT" --ro-tree "$PROJECT" --rw "$T" -- census "$(m "$OUT/export-$i.tsx1")" \
    "$(m "$PROJECT")" $(tel "04-census-$i")
  stage 05 "jscensus-$i" bash "$S" noema-ts --ro "$OUT" --ro-tree "$PROJECT" --rw "$OUT" -- js-census "$(m "$OUT/export-$i.tsx1")" \
    "$(m "$PROJECT")" "$(m "$OUT/up-$i.tsv")" $(tel "05-jscensus-$i")
done

stage 03 commit bash "$S" noema-syntax --ro-tree "$ROOT" --ro "$OUT" --rw "$OUT" -- commit --db "$(m "$OUT/store.db")" \
  --repo "$REPO" --commit "$REV" --base "$(m "$ROOT")" --files "$(m "$OUT/lsfiles.bin")" --bundle "$(m "$OUT/l1.nsyb")" \
  --refusals "$(m "$OUT/refusals.tsv")" --kinds "$(m "$OUT/kinds")" --batch 50 $(tel 03-commit)

for i in $(seq 0 $((NPROG - 1))); do
  [ -f "$OUT/export-$i.tsx1" ] || continue
  stage 06 "l2-$i" bash "$S" noema-ts --ro "$OUT" --rw "$OUT" -- query-l2 --db "$(m "$OUT/store.db")" --repo "$REPO" \
    --export "$(m "$OUT/export-$i.tsx1")" --prefix "${REL:+$REL/}" $(tel "06-l2-$i")
done

finish
