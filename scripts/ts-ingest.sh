#!/usr/bin/env bash
# NOEMA_TS7=.../node_modules optionally publishes read-only compiler observations
# under OUT/early/preview. Set NOEMA_TS7_DEMAND_MS to serve on-demand facts
# for a bounded window instead of extracting every root. NOEMA_TS7_CONFIG and NOEMA_TS7_FOCUS are project paths.
# The whole ingest of one TypeScript project, every stage traced (WG-6711). Any TypeScript project in a git checkout:
#   TSLIB=<dir of the pinned typescript lib> scripts/ts-ingest.sh PROJECT OUT [BUDGET_MS]
# PROJECT is a directory holding tsconfig.json inside a git checkout; OUT must not exist. Stages, in dependency order:
#   files    the tracked files under PROJECT (`git ls-files -s -z`, the input of every layer-1 ingest)
#   kinds    the node-kind tables of the grammars (nsyn-export kinds)
#   toolchain the TypeScript compiler the repository declares (plugins/typescript/export/toolchain.cjs, WG-6726)
#   bundle   layer 1: every tracked file parsed by its grammar (nsyn-export bundle)
#   plan     the build units of the project (tsexport.cjs --units-out, WG-6725, WG-6733, WG-7273: the project's tsconfig.json,
#            every tracked tsconfig*.json under PROJECT and every project reference, with the files each includes) and the programs
#            the language-neutral planner makes of them (noema units plan, WG-6772, docs/design/build-units.md): each file is
#            offered to the units that include it, the most specific first, falling back level by level
#   then, for each unit (the most specific first):
#   export   the checker export of the unit with the compiler it declares (Node, tsexport.cjs): its program is created once,
#            checks only the files offered to it, and exports every program of the plan that is its own; a file its checker
#            rejects is refused by name, its errors in OUT/export-N.tsx1.refused.tsv. A unit offered no file is not built,
#            recorded with its configuration path in stages.tsv. Each active unit checks its own program.
#   census   the TypeScript census (noema-ts census)
#   jscensus the layer-3 translation of every function and class (noema-ts js-census)
#   commit   layer 1 into a fresh store OUT/store.db (noema-syntax commit)
#   l2       census and ordered program commits on one checked store (noema-ts checked-batch)
#            Native failures appear as both-N RESULT 1 in stages.tsv. NOEMA_COMPUTE=off separates the consumers.
# Exports precede the source commit. On the shared path each checked program then feeds its reports and its layer-2 facts.
# Every program runs under the sandbox launcher with an 8 GB memory cap and a wall limit; the launcher writes its own
# trace (the job's CPU, peak memory, wall, limits hit). The checkout and PROJECT are read through tree grants (WG-6713):
# granted on first use, kept and reused by later launches and runs (`noema-sandbox-demo --tree-list`, `--tree-revoke
# DIR`), so no launch rewrites the ACLs of the whole checkout. BUDGET_MS (default: none) is the wall budget of the stages:
# each stage gets what is left, and the run stops at the first stage killed at a limit or when the budget is spent (a
# failed export or indexing batch stops the run. Other failures are recorded and later stages run).
# Telemetry (WG-6760): the run is a folder of the run journal, printed by `noema runs begin` (its path is the first line of
# the driver's header in the profile). Every stage writes its NN-STAGE*.jsonl there; this script writes 00-driver.jsonl (one
# span per stage); `noema telemetry profile` of that folder merges them (OUT/profile.txt). `noema runs list` shows the run.
# Needs: lake build noemacli noemats noemasyntax noemasandboxdemo; plugins/syntax/exporter built.
set -euo pipefail
if [[ -v NOEMA_SHARE_SOURCES || -v NOEMA_SHARE_WINDOW ]]; then
  echo "compiler sharing has been removed; unset the sharing options" >&2
  exit 2
fi
cd "$(dirname "$0")/.."
[ $# -ge 2 ] && [ ! -e "$2" ] || { echo "usage: $0 PROJECT OUT (not existing) [BUDGET_MS]" >&2; exit 2; }
: "${TSLIB:?set TSLIB to the directory holding the pinned typescript.js (plugins/typescript/pins.json), the fallback}"
# the project and the checkout root are both taken from git, so a junction or symlink on the way to PROJECT is resolved the
# same way for both (WG-6782): tracked paths are resolved under ROOT and compared with PROJECT
ROOT="$(git -C "$1" rev-parse --show-toplevel)"; PFX="$(git -C "$1" rev-parse --show-prefix)"; PFX="${PFX%/}"
PROJECT="$ROOT${PFX:+/$PFX}"; OUT="$2"; BUDGET="${3:-0}"
# The optional map is a caller-selected runtime contract at the image
# root. Never treat checker paths or an arbitrary discovered map as one.
map_args=(); map_name=()
if [[ -n "${NOEMA_ESM_IMPORT_MAP:-}" ]]; then
  map_args=(--esm-import-map "$NOEMA_ESM_IMPORT_MAP")
  map_name=("$NOEMA_ESM_IMPORT_MAP")
fi
mkdir -p "$OUT/kinds"
OUT="$(cd "$OUT" && pwd)"
REL="$PFX"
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
profile_pid=
profile_ctl=
preview_pid=
join_preview() {
  if [ -n "$preview_pid" ]; then
    local pid="$preview_pid"
    preview_pid=
    if [ -n "${NOEMA_TS7_DEMAND_MS:-}" ] && [ -d "$OUT/early/preview" ]; then
      : > "$OUT/early/preview/stop"
    fi
    if ! wait "$pid" || ! grep -q '^EXIT 0 ' "$OUT/00-preview.out"; then
      echo "TypeScript 7 preview failed (see 00-preview.err and 00-preview.out)" >&2
      return 1
    fi
  fi
}
end_run() {
  local rc=$?
  trap - EXIT
  if [ -n "$profile_pid" ]; then close_profile || true; fi
  join_preview || rc=1
  if [ -n "${RUNDIR_WIN:-}" ]; then "$NOEMA_CLI" runs end "$RUNDIR_WIN" "$rc" >/dev/null || true; fi
  exit "$rc"
}
trap end_run EXIT
NODE='C:\Program Files\nodejs\node.exe'
# Plan and export each run a single Node process. Reserve 1/8 of its sandbox cap for memory outside V8 old space.
heap_for() { echo "--max-old-space-size=$(( $1 / 8 * 7 / 1048576 ))"; }
S=plugins/syntax/scripts/sandboxed.sh
m() { cygpath -m "$1"; }
w() { cygpath -w "$1"; }
# When journaling is enabled, the trace directory is outside the output tree.
# Grant only this run's directory, just as the preview does.
trace_node=()
trace_stage=()
if [ -n "${RUNDIR_WIN:-}" ]; then
  trace_node=(--grant-v "$(w "$T")")
  trace_stage=(--rw "$T")
fi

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
    *) echo "stage $name did not succeed (see $OUT/$nn-$name.out, .err)" | tee -a "$OUT/stages.tsv"
       # No census or commit may consume outputs from a failed input batch.
       if [[ "$name" == export-b* || "$name" == l2-batch || "$name" == runtime-* ]]; then exit 1; fi;;
  esac
}
# The follower has read-only access. Keep its stop signal outside the
# writers' grants. A failed or timed-out speculation always falls back to
# the normal sandboxed report over the same journal.
start_profile() {
  [ "${NOEMA_COMPUTE:-on}" != off ] && [ "${NOEMA_PROFILE_FOLLOW:-1}" = 1 ] || return 0
  profile_ctl=$(mktemp -d) || return 0
  # TMPDIR can be configured inside a writer's output tree. Compare actual
  # Windows paths (including junctions) before granting or accepting signals.
  if ! "$NODE" -e '
    const fs=require("node:fs"), path=require("node:path");
    const [dir,...roots]=process.argv.slice(1).map(p=>fs.realpathSync.native(p));
    for (const root of roots) {
      const rel=path.relative(root,dir);
      if (!path.isAbsolute(rel) && rel!==".." && !rel.startsWith(".."+path.sep)) process.exit(1);
    }' "$(w "$profile_ctl")" "$(w "$OUT")" "$(w "$T")"; then
    rmdir -- "$profile_ctl" || true
    return 0
  fi
  # Record the observer separately so it never profiles its own open trace.
  NOEMA_WALL_MS=590000 NOEMA_LAUNCHER_TELEMETRY="$(m "$profile_ctl/launcher.jsonl")" bash "$S" noema --ro "$T" --ro "$profile_ctl" -- \
    telemetry profile --follow-until "$(m "$profile_ctl/done")" "$(m "$T")" > "$profile_ctl/result" &
  profile_pid=$!
}
close_profile() {
  [ -n "$profile_pid" ] || return 1
  local pid="$profile_pid" ok=1
  profile_pid=
  : > "$profile_ctl/done"
  if wait "$pid" && tr -d '\r' < "$profile_ctl/result" | tail -1 | grep -q '^EXIT 0 timedOut=false mem=false cpu=false '; then
    if tr -d '\r' < "$profile_ctl/result" | grep -v '^EXIT' > "$OUT/profile.txt"; then ok=0; fi
  fi
  if [ -f "$profile_ctl/launcher.jsonl" ]; then
    cp -- "$profile_ctl/launcher.jsonl" "$OUT/profile.launcher.jsonl" || true
  fi
  rm -f -- "$profile_ctl/done" "$profile_ctl/result" "$profile_ctl/launcher.jsonl"
  rmdir -- "$profile_ctl" || true
  return "$ok"
}
finish() {
  echo "== profile"
  if ! close_profile; then
    NOEMA_WALL_MS=600000 NOEMA_LAUNCHER_TELEMETRY="$(m "$OUT/profile-replay.launcher.jsonl")" bash "$S" noema --ro "$T" -- telemetry profile "$(m "$T")" \
      | tr -d '\r' | grep -v '^EXIT' > "$OUT/profile.txt" || true
  fi
  echo "profile: $OUT/profile.txt"
  exit 0
}
reuse_args=()
if [ "${NOEMA_VALIDATE_REUSE:-0}" = 1 ]; then reuse_args=(--validate-reuse); fi
trace_file() { m "$T/$1.jsonl"; }

# Launch before enumeration and planning. This independent snapshot never
# authorizes a write or replaces a declared-toolchain check.
if [ -n "${NOEMA_TS7:-}" ]; then
  modules=$(cygpath -u "$NOEMA_TS7")
  cfg="${NOEMA_TS7_CONFIG:-tsconfig.json}"
  focus=()
  if [ -n "${NOEMA_TS7_FOCUS:-}" ]; then focus=(--focus "$NOEMA_TS7_FOCUS"); fi
  if [ -n "${NOEMA_TS7_DEMAND_MS:-}" ]; then focus+=(--demand-ms "$NOEMA_TS7_DEMAND_MS"); fi
  mkdir "$OUT/early"
  preview_wall=$BUDGET
  if [ "$preview_wall" -eq 0 ]; then preview_wall=600000; fi
  NOEMA_LAUNCHER_TELEMETRY="" .lake/build/bin/noema-sandbox-demo.exe "$NODE" \
    --grant-tree-r "$(w "$ROOT")" --grant-tree-r "$(w "$PWD/plugins/typescript")" \
    --grant-r "$(w "$PWD/runtime/demand")" --grant-r "$(w "$PWD/runtime/telemetry")" --grant-tree-r "$(w "$modules/typescript")" \
    --grant-tree-r "$(w "$modules/@typescript/typescript-win32-x64")" --grant-w "$(w "$OUT/early")" --grant-w "$(w "$T")" \
    --child-pipes --procs 2 --mem 5000000000 --cpu 1800000 --wall "$preview_wall" --temp -- \
    --preserve-symlinks --preserve-symlinks-main "$(w "$PWD/plugins/typescript/export/preview.cjs")" \
    --checkout "$(w "$ROOT")" --modules "$(w "$modules")" --config "$(w "$PROJECT/$cfg")" --out "$(w "$OUT/early/preview")" \
    "${focus[@]}" "--telemetry=$(trace_file 00-preview)" "--telemetry-run=$RUN" > "$OUT/00-preview.out" 2> "$OUT/00-preview.err" &
  preview_pid=$!
fi

tb files
( cd "$ROOT" && git ls-files -s -z -- "${REL:-.}" ) > "$OUT/lsfiles.bin"
# Keep UTF-8 paths literal for both the syntax bundle and TypeScript configuration discovery.
( cd "$ROOT" && git -c core.quotePath=false ls-files -- "${REL:-.}" ) | LC_ALL=C sort > "$OUT/files.txt"
te
echo "files: $(wc -l < "$OUT/files.txt") tracked under ${REL:-the root} of $REPO at $REV"

tb kinds
# every grammar's table in one launch
NOEMA_LAUNCHER_TELEMETRY="" bash "$S" nsyn --rw "$OUT/kinds" -- kinds --out-dir "$(m "$OUT/kinds")" --all >/dev/null
te
# the compiler the repository declares (WG-6726, plugins/typescript/TOOLCHAIN.md): from the verified store, fetched
# once on a miss; the pinned TSLIB when the repository declares none. Not sandboxed: a miss reaches the npm registry.
tb toolchain
TC="$(node "$(w "$PWD/plugins/typescript/export/toolchain.cjs")" resolve --repo "$(w "$ROOT")" --project "$(w "$PROJECT")" \
  --pinned "$TSLIB" --out "$(w "$OUT/toolchain.json")" "--telemetry=$(trace_file 00-toolchain)" "--telemetry-run=$RUN" | tr -d '\r')" \
  || { te; echo "toolchain refused (see above)" | tee -a "$OUT/stages.tsv"; exit 1; }
te
echo "$TC" | sed 's/^/toolchain: /'
TSUSE="$(echo "$TC" | sed -n 's/^TSLIB //p')"
# the units (WG-6725, WG-6772): only the project's configuration files are read, with the declared compiler's config parser;
# the plugin reports its units and their files, and the language-neutral planner (noema units plan) decides which unit owns
# which file
tb plan
plan_mem=2000000000
NOEMA_WALL_MS=120000 NOEMA_LAUNCHER_TELEMETRY="" .lake/build/bin/noema-sandbox-demo.exe "$NODE" \
  --grant-tree-r "$(w "$ROOT")" --grant-r "$(w "$PWD/plugins/typescript/export")" --grant-r "$(w "$PWD/runtime/telemetry")" --grant-r "$(w "$PWD/runtime/compute")" --grant-r "${TSUSE%\\lib}" --grant-w "$(w "$OUT")" \
  "${trace_node[@]}" --mem "$plan_mem" --cpu 120000 --wall 120000 -- "$(heap_for "$plan_mem")" --preserve-symlinks --preserve-symlinks-main \
  "$(w "$PWD/plugins/typescript/export/tsexport.cjs")" --tslib "$TSUSE" --project "$(w "$PROJECT/tsconfig.json")" \
  --repo "$(w "$ROOT")" --tracked "$(w "$OUT/files.txt")" --units-out "$(w "$OUT/units.tsv")" "--telemetry=$(trace_file 00-plan)" "--telemetry-run=$RUN" | tr -d '\r' | grep -v '^EXIT' > "$OUT/units.txt"
"$NOEMA_CLI" units plan "$(w "$OUT/units.tsv")" "$(w "$OUT/plan.json")" | tr -d '\r' | tee "$OUT/plan.txt"
te
NPROG=$(grep -c '^PROGRAM ' "$OUT/plan.txt" || true)
[ "$NPROG" -gt 0 ] || { echo "no programs (see $OUT/plan.txt)" | tee -a "$OUT/stages.tsv"; exit 1; }
NUNITS=$(( $(sed -n 's/.* unit \([0-9]*\)\( alias [0-9]*\)\?$/\1/p' "$OUT/plan.txt" | sort -n | tail -1) + 1 ))
# the budget covers the stages over the codebase; the file list, the kind tables and the toolchain come before it
B0=$(date +%s%N)

stage 01 bundle bash "$S" nsyn --ro-tree "$ROOT" --rw "$OUT" "${trace_stage[@]}" -- bundle --base "$(m "$ROOT")" --out "$(m "$OUT/l1.nsyb")" \
  --refusals "$(m "$OUT/refusals.tsv")" --list "$(m "$OUT/files.txt")" "--telemetry=$(trace_file 01-bundle)" "--telemetry-run=$RUN"

# node under the launcher directly (the limits and the launcher's trace are read when the stage runs); the units $1 (a comma
# list, in plan order) with the compiler $2, which their own directories declare (toolchain.cjs resolve, a store hit after the
# first). One process per run of units with one compiler: each unit's program is created once, every program of the plan that
# is the unit's own is exported from it, and the files the units share are parsed once (WG-6772)
node_export() {
  local units="$1" tsl="$2" export_mem=8000000000
  .lake/build/bin/noema-sandbox-demo.exe "$NODE" --telemetry="$NOEMA_LAUNCHER_TELEMETRY" \
    --grant-tree-r "$(w "$ROOT")" --grant-r "$(w "$PWD/plugins/typescript/export")" --grant-r "$(w "$PWD/runtime/telemetry")" --grant-r "$(w "$PWD/runtime/compute")" --grant-r "$(w "$PWD/runtime/inputs")" --grant-r "${tsl%\\lib}" --grant-w "$(w "$OUT")" \
    "${trace_node[@]}" --mem "$export_mem" --cpu 1800000 --wall "$NOEMA_WALL_MS" -- "$(heap_for "$export_mem")" --expose-gc --preserve-symlinks --preserve-symlinks-main \
    "$(w "$PWD/plugins/typescript/export/tsexport.cjs")" --tslib "$tsl" --project "$(w "$PROJECT/tsconfig.json")" \
    --plan "$(w "$OUT/plan.json")" --runtime-links "${map_args[@]}" --unit "$units" --out-dir "$(w "$OUT")" --toolchain-dir "$(w "$OUT")" $([ "${NOEMA_COMPUTE:-on}" = off ] && echo --no-compute) \
    "${reuse_args[@]}" "--telemetry=$(trace_file "02-export-$BATCH")" "--telemetry-run=$RUN"
}
# the programs of unit $1, from the plan
programs_of() { sed -n "s/^PROGRAM \([0-9]*\) .* unit $1\( alias [0-9]*\)\?$/\1/p" "$OUT/plan.txt"; }
# The cold path runs independent censuses here. The shared path consumes
# the same exports alongside their ordered layer-2 transactions.
flush_batch() {
  [ -n "$BUNITS" ] || return 0
  BATCH=$((BATCH + 1))
  stage 02 "export-b$BATCH" node_export "${BUNITS#,}" "$BTSL"
  for u in ${BUNITS//,/ }; do
    for i in $(programs_of "$u"); do
      if [ ! -f "$OUT/export-$i.tsx1" ]; then
        printf 'export-%s\tskipped (%s): the earlier configurations of its chain accepted every file, it owns none\n' "$i" \
          "$(grep "^PROGRAM $i " "$OUT/plan.txt" | sed 's/^PROGRAM [0-9]* \(.*\) [0-9]* files rank .*$/\1/')" >> "$OUT/stages.tsv"
        continue
      fi
      if [ "${NOEMA_COMPUTE:-on}" = off ]; then
        stage 04 "census-$i" bash "$S" noema-ts --ro "$OUT" --ro-tree "$PROJECT" --rw "$T" -- census "$(m "$OUT/export-$i.tsx1")" \
          "$(m "$PROJECT")" "${reuse_args[@]}" "--telemetry=$(trace_file "04-census-$i")" "--telemetry-run=$RUN"
        stage 05 "jscensus-$i" bash "$S" noema-ts --ro "$OUT" --ro-tree "$PROJECT" --rw "$OUT" "${trace_stage[@]}" -- js-census "$(m "$OUT/export-$i.tsx1")" \
          "$(m "$PROJECT")" "$(m "$OUT/up-$i.tsv")" "${reuse_args[@]}" "--telemetry=$(trace_file "05-jscensus-$i")" "--telemetry-run=$RUN"
      fi
    done
  done
  BUNITS=""
}
# the units in processing order (the most specific first): every file's earlier chain members have run before its unit. A unit
# offered no file is not built (the export finds that from the earlier units' retry lists)
# every unit's compiler in one node process (toolchain.cjs resolve-batch: each unit resolved and verified on its own)
: > "$OUT/toolchain-units.tsv"
for u in $(seq 0 $((NUNITS - 1))); do
  [ -n "$(programs_of "$u")" ] || continue
  cfg="$(grep -m1 " unit $u\( alias [0-9]*\)\?$" "$OUT/plan.txt" | sed 's/^PROGRAM [0-9]* \(.*\) [0-9]* files rank .*$/\1/')"
  printf '%s\t%s\t%s\n' "$u" "$(w "$(dirname "$PROJECT/$cfg")")" "$(w "$OUT/toolchain-u$u.json")" >> "$OUT/toolchain-units.tsv"
done
tb toolchain-units
node "$(w "$PWD/plugins/typescript/export/toolchain.cjs")" resolve-batch --repo "$(w "$ROOT")" --pinned "$TSLIB" \
  --list "$(w "$OUT/toolchain-units.tsv")" > "$OUT/toolchain-units.out" \
  || { te; echo "toolchain resolve-batch failed (see above)" | tee -a "$OUT/stages.tsv"; exit 1; }
te
declare -A UTSL
while IFS=$'\t' read -r u tsl why; do
  if [ "$tsl" = REFUSED ]; then echo "toolchain of unit $u refused: $why"; else UTSL[$u]="$tsl"; fi
done < <(tr -d '\r' < "$OUT/toolchain-units.out")
BATCH=0; BUNITS=""; BTSL=""
for u in $(cut -f1 "$OUT/toolchain-units.tsv"); do
  [ -n "${UTSL[$u]:-}" ] || continue
  tsl="${UTSL[$u]}"
  if [ -n "$BUNITS" ] && [ "$tsl" != "$BTSL" ]; then flush_batch; fi
  BUNITS="$BUNITS,$u"; BTSL="$tsl"
done
flush_batch

join_preview
start_profile
stage 03 commit bash "$S" noema-syntax --ro-tree "$ROOT" --ro "$OUT" --rw "$OUT" "${trace_stage[@]}" -- commit --db "$(m "$OUT/store.db")" \
  --repo "$REPO" --commit "$REV" --base "$(m "$ROOT")" --files "$(m "$OUT/lsfiles.bin")" --bundle "$(m "$OUT/l1.nsyb")" \
  --refusals "$(m "$OUT/refusals.tsv")" --kinds "$(m "$OUT/kinds")" --batch 50 "--telemetry=$(trace_file 03-commit)" "--telemetry-run=$RUN"

: > "$OUT/l2-list.tsv"
for i in $(seq 0 $((NPROG - 1))); do
  [ -f "$OUT/export-$i.tsx1" ] || continue
  printf 'l2-%s\t%s\t%s\n' "$i" "$(m "$OUT/export-$i.tsx1")" "${REL:+$REL/}" >> "$OUT/l2-list.tsv"
done
if [ -s "$OUT/l2-list.tsv" ]; then
  args=(--db "$(m "$OUT/store.db")" --repo "$REPO" --list "$(m "$OUT/l2-list.tsv")" --commit-only
        "--telemetry=$(trace_file 06-l2-batch)" "--telemetry-run=$RUN")
  if [ "${NOEMA_COMPUTE:-on}" = off ]; then
    stage 06 l2-batch bash "$S" noema-ts --ro "$OUT" --rw "$OUT" "${trace_stage[@]}" -- query-batch "${args[@]}"
  else
    # Share one decoded compiler document at a time, with a live input
    # recheck between consumers. Keep one real launcher result. Subprogram
    # statuses are census results, including native type failures.
    stage 06 l2-batch bash "$S" noema-ts --ro "$OUT" --ro-tree "$PROJECT" --rw "$OUT" "${trace_stage[@]}" -- \
      checked-batch "$(m "$PROJECT")" "$(m "$OUT")" "${reuse_args[@]}" "${args[@]}"
    while IFS=$'\t' read -r name _; do
      i="${name#l2-}"
      status=$(tr -d '\r\n' < "$OUT/04-both-$i.status")
      case "$status" in 0|1) ;; *) echo "invalid census status for $name" >&2; exit 1;; esac
      printf 'both-%s\tRESULT %s\n' "$i" "$status" >> "$OUT/stages.tsv"
      awk -v a="$OUT/04-census-$i.out" -v b="$OUT/05-jscensus-$i.out" '
        /^NOEMA-JS-CENSUS-BEGIN\r?$/ { splitAt++; next }
        { print > (splitAt ? b : a) }
        END { if (splitAt != 1) exit 1 }
      ' "$OUT/04-both-$i.out" || exit 1
    done < "$OUT/l2-list.tsv"
  fi
  # Ownership, diagnostics and the complete unlinked facts remain intact.
  # Admit a separate shared-heap image only after every owning export is
  # available. Apply the same decoder, source checks and native typecheck.
  runtime_links() {
    .lake/build/bin/noema-sandbox-demo.exe "$NODE" --telemetry="$NOEMA_LAUNCHER_TELEMETRY" \
      --grant-r "$(w "$PWD/plugins/typescript/export")" --grant-tree-r "$(w "$PROJECT")" --grant-w "$(w "$OUT")" \
      "${trace_node[@]}" --mem 4000000000 --cpu 300000 --wall "$NOEMA_WALL_MS" -- \
      --preserve-symlinks --preserve-symlinks-main "$(w "$PWD/plugins/typescript/export/link.cjs")" "$(w "$OUT")" "$(w "$PROJECT")" "${map_name[@]}"
  }
  stage 07 runtime-links runtime_links
  while read -r label i edges; do
    [ "$label" = LINKED ] || continue
    [[ "$i" =~ ^[0-9]+$ ]] || exit 1
    stage 08 "runtime-$i" bash "$S" noema-ts --ro "$OUT" --ro-tree "$PROJECT" --rw "$OUT" "${trace_stage[@]}" -- \
      census-both "$(m "$OUT/candidate-$i.tsx1")" "$(m "$PROJECT")" "$(m "$OUT/linked-$i.tsv")" "${reuse_args[@]}" \
      "--telemetry=$(trace_file "08-runtime-$i")" "--telemetry-run=$RUN"
  done < "$OUT/07-runtime-links.out"
fi

finish
