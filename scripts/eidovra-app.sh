#!/usr/bin/env bash
# The first Eidovra slice as a desktop app emitted from a store (WG-6703).
#
#   scripts/eidovra-app.sh store  BASE_DB DB   copy the Eidovra spec store BASE_DB to DB and commit the app sources
#   scripts/eidovra-app.sh checks DB           holes from the app roots (none allowed) and the gate audit
#   scripts/eidovra-app.sh emit   DB           emit init/step/view to runtime/noema-host-egui/src/eidovra/
#   scripts/eidovra-app.sh agree  DB           the store's eid.impl.case.* against the reference machine (compiles, heavy)
#   scripts/eidovra-app.sh run    OUTDIR       build the host, record the scripted trace, replay it, take the screenshots
#
# Programs run under the Noema sandbox (8 GB cap, wall limit); one heavy process (lake or cargo) at a time.
# CARGO_TARGET_DIR defaults to out/wg6703-target; the crate's vendored dependencies come from runtime/noema-host-egui/vendor.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
export LEAN_NUM_THREADS="${LEAN_NUM_THREADS:-2}" CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$ROOT/out/wg6703-target}"
EXPORTS=(--export eid.impl.app.init=init --export eid.impl.app.step=step --export eid.impl.app.view=view)
lang() { NOEMA_WALL_MS=500000 plugins/syntax/scripts/sandboxed.sh noema-lang --ro examples --rw out -- "$@"; }
sandboxed() {  # EXE [--ro DIR] [--rw DIR] -- ARGS
  local exe; exe="$(cygpath -w "$1")"; shift
  local opts=()
  while [ "$1" != "--" ]; do
    case "$1" in
      --rw) opts+=(--grant-w "$(cygpath -w "$2")"); shift 2;;
      --ro) opts+=(--grant-r "$(cygpath -w "$2")"); shift 2;;
      *) echo "unexpected $1" >&2; return 2;;
    esac
  done
  shift
  .lake/build/bin/noema-sandbox-demo.exe "$exe" "${opts[@]}" --mem 8000000000 --cpu "${CPU_MS:-300000}" --wall "${WALL_MS:-300000}" -- "$@"
}
case "$1" in
  store)
    cp "$2" "$3"
    for f in examples/noema-lang/eidovra-app/[1-4]-*.nl; do
      lang commit --in "$ROOT/$f" --db "$3" --author eidovra-app --message "$(basename "$f")"
    done ;;
  checks)
    lang holes --db "$2" --root eid.impl.app.init --root eid.impl.app.step --root eid.impl.app.view
    lang gates --db "$2" ;;
  emit)
    lake exe noemaemitapp --db "$2" --out out/wg6703-emit "${EXPORTS[@]}" --command-type eid.impl.Command
    cp out/wg6703-emit/emitted.rs out/wg6703-emit/interface.txt runtime/noema-host-egui/src/eidovra/ ;;
  agree)
    lake exe noemarustagree --store "$2" --run ;;
  run)
    out="$2"; mkdir -p "$out"; out="$(cd "$out" && pwd)"
    (cd runtime/noema-host-egui && cargo build --release --locked --offline)
    exe="$CARGO_TARGET_DIR/release/eidovra-app.exe"
    sandboxed "$exe" --rw "$out" -- record "$out/app.trace" "$out/app.transcript" "$out/app.marks"
    sandboxed "$exe" --ro "$out" -- replay "$out/app.trace" "$out/app.transcript"
    n_created="$(awk '$1=="created"{print $2}' "$out/app.marks")"; n_saving="$(awk '$1=="saving"{print $2}' "$out/app.marks")"
    WALL_MS=90000 sandboxed "$exe" --ro "$out" --rw "$out" -- window --preload "$out/app.trace:$n_created" --shot "$out/eidovra-created.png:20" --frames 400
    WALL_MS=90000 sandboxed "$exe" --ro "$out" --rw "$out" -- window --preload "$out/app.trace:$((n_saving + 3))" --shot "$out/eidovra-saving.png:3" --frames 400 ;;
  *) echo "usage: $0 store BASE_DB DB | checks DB | emit DB | agree DB | run OUTDIR" >&2; exit 2 ;;
esac
