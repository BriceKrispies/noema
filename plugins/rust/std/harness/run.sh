#!/usr/bin/env bash
# Agreement run (WG-6442): generates the cases, builds the Rust harness (2 compile jobs, private target),
# runs it under the sandbox with a memory cap, and runs the Noema side under the sandbox too.
#   plugins/rust/std/harness/run.sh [--only SUBSTRING] [--no-rust]
# Outputs in out/std/: cases.txt, rust_out.txt, agreement.tsv
set -euo pipefail
cd "$(dirname "$0")/../../../.."
ROOT="$PWD"
OUT="$ROOT/out/std"
W() { cygpath -w "$1"; }
ONLY=()
NORUST=0
while [ $# -gt 0 ]; do
  case "$1" in
    --only) ONLY=(--only "$2"); shift 2;;
    --no-rust) NORUST=1; shift;;
    *) echo "unexpected $1" >&2; exit 2;;
  esac
done
mkdir -p "$OUT"
python plugins/rust/std/harness/gen.py "$OUT" "${ONLY[@]}"
lake build noemaruststd 2>&1 | grep -v '^✔' | grep -v '^trace' | grep -v 'Build completed' || true
if [ "$NORUST" = 0 ]; then
  ( cd "$OUT/rs" && RUST_MIN_STACK=1073741824 CARGO_BUILD_JOBS=2 CARGO_TARGET_DIR="$ROOT/out/rs-target" cargo build --release --offline 2>&1 | grep -v '^\s*Compiling\|^\s*Finished' || true )
  # the file-system cases (specs_io.py) read their fixture, and nothing else
  mkdir -p "$OUT/fsfix"
  .lake/build/bin/noema-sandbox-demo.exe "$(W "$ROOT/out/rs-target/release/ruststd-harness.exe")" \
    --grant-r "$(W "$OUT/fsfix")" --mem 8000000000 --cpu 900000 --wall 600000 -- > "$OUT/rust_out.txt" 2> "$OUT/rust_err.txt" || true
  tail -n 1 "$OUT/rust_out.txt"
fi
scripts/rustmir-sandboxed.sh noema-rust-std --ro plugins/rust/std/models --ro plugins/rust/std/census --ro out/std --rw out/std -- agree \
  --models "$(W "$ROOT/plugins/rust/std/models")" --ids "$(W "$ROOT/plugins/rust/std/census/ids.tsv")" --extra "$(W "$OUT/support.nm")" \
  --cases "$(W "$OUT/cases.txt")" --expected "$(W "$OUT/rust_out.txt")" --out "$(W "$OUT/agreement.tsv")" 2>&1
