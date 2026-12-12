#!/usr/bin/env bash
# Any application written in the Noema language, as a desktop app on the egui host (WG-6703, WG-6728).
#
#   scripts/app.sh store   DB FILE.nl...              commit the sources to a fresh store DB
#   scripts/app.sh checks  DB INIT STEP VIEW          holes from the three exports (none allowed) and the gate audit
#   scripts/app.sh emit    DB OUTDIR INIT STEP VIEW   emit the exports as a crate graph in OUTDIR (crates nm_*); STEP `-` is
#                                                     the view-only mode (crates nmv_*)
#   scripts/app.sh install OUTDIR [view]              replace the host's app/ (app-view/) with the crate graph in OUTDIR
#   scripts/app.sh run     OUTDIR [view]              build the host, record a scripted trace, replay it, take the screenshot
#
# INIT, STEP and VIEW are the store ids of the application's exports.  Programs run under the Noema sandbox (8 GB cap,
# wall limit); one heavy process (lake or cargo) at a time.  CARGO_TARGET_DIR defaults to out/target; the crate's
# vendored dependencies come from runtime/noema-host-egui/vendor.  `view` selects the view-only host (feature view-only).
# The emitter writes only changed files and keeps their times, so emitting straight into the host's app/
# (`scripts/app.sh emit DB runtime/noema-host-egui/app ...`) rebuilds only the crates that changed (WG-6776).  The host's
# Cargo.lock lists the application's path crates, so `run` builds without --locked: only path entries can change, the
# registry crates come from the vendored directory.
# The window run takes the host's `--one-pixel-per-point` and `--no-dither` (see runtime/noema-host-egui/src/bin/noema-app.rs); set
# APP_WINDOW_FLAGS to pass them, e.g. APP_WINDOW_FLAGS="--one-pixel-per-point --no-dither".
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"
export LEAN_NUM_THREADS="${LEAN_NUM_THREADS:-2}" CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$ROOT/out/target}"
CRATE=runtime/noema-host-egui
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
  "$ROOT/.lake/build/bin/noema-sandbox-demo.exe" "$exe" "${opts[@]}" --mem 8000000000 --cpu "${CPU_MS:-300000}" --wall "${WALL_MS:-300000}" -- "$@"
}
case "$1" in
  store)
    db="$2"; shift 2
    for f in "$@"; do
      lang commit --in "$ROOT/$f" --db "$ROOT/$db" --author app --message "$(basename "$f")"
    done ;;
  checks)
    lang holes --db "$2" --root "$3" --root "$4" --root "$5"
    lang gates --db "$2" ;;
  emit)
    if [ "$5" = "-" ]; then
      lake exe noemaemitapp --db "$2" --out "$3" --export "$4=init" --export "$6=view" --crate-prefix nmv
    else
      lake exe noemaemitapp --db "$2" --out "$3" --export "$4=init" --export "$5=step" --export "$6=view" --command-type std.app.Command
    fi ;;
  install)
    if [ "${3:-}" = view ]; then dst=app-view; else dst=app; fi
    src="$(cd "$2" && pwd)"
    case "$src" in "$ROOT/$CRATE/$dst") exit 0;; esac
    rm -rf "$CRATE/$dst"
    cp -rp "$src" "$CRATE/$dst" ;;
  run)
    out="$2"; mkdir -p "$out"; out="$(cygpath -m "$(cd "$out" && pwd)")"
    feat=(); [ "${3:-}" = view ] && feat=(--no-default-features --features window,view-only)
    (cd "$CRATE" && cargo build --release --offline "${feat[@]}")
    exe="$CARGO_TARGET_DIR/release/noema-app.exe"
    if [ "${3:-}" != view ]; then
      # The application operations are denied unless granted per run.  The demo needs these; the host's files go under
      # app-files of the working directory, which is OUT, the one directory the run may write.  The trace records the
      # grants; replay uses them (and refuses other ones named on its command line).
      grants=(--grant app.open_url --grant app.pick_file --grant-write app-files)
      (cd "$out" && sandboxed "$exe" --rw "$out" -- record "$out/app.trace" "$out/app.transcript" "${grants[@]}")
      (cd "$out" && sandboxed "$exe" --ro "$out" -- replay "$out/app.trace" "$out/app.transcript" "${grants[@]}")
    fi
    WALL_MS=90000 sandboxed "$exe" --ro "$out" --rw "$out" -- window --size 1920x1080 ${APP_WINDOW_FLAGS:-} --shot "$out/shot.png:30" --frames 400 ;;
  *) echo "usage: $0 store DB FILE... | checks DB INIT STEP VIEW | emit DB OUTDIR INIT STEP VIEW | install OUTDIR [view] | run OUTDIR [view]" >&2; exit 2;;
esac
