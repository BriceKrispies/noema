#!/usr/bin/env bash
# Per-function agreement run of the Rust translation rules (WG-6441).  Both programs run under the sandbox
# (8 GB memory cap, wall limit), foreground.  Usage: scripts/rusttranslate-agreement.sh RHO_DIR NMRX_DIR
#   RHO_DIR   the Rust workspace the exports were made from (read only; a copy is patched, never the original)
#   NMRX_DIR  the 33 exported .nmrx blobs, typenum.lib.nmrx and the export of plugins/rust/translate/harness/fixtures
#             (nyn_fixtures.lib.nmrx, with NOEMA_MODEL_CRATES=generic_array)
# Steps: plan (Lean) -> patched copy + harness crate (python) -> cargo build, 2 jobs, private target (Rust)
#        -> run both sides under the sandbox -> diff.  Identical outputs are agreement.
set -euo pipefail
cd "$(dirname "$0")/.."
RHO="$1"; NMRX="$2"; OUT=out/agreement; mkdir -p "$OUT/corpus" "$OUT/rho"
W="$(cygpath -m "$PWD")"; WOUT="$(cygpath -w "$PWD/$OUT")"
STDARG=""; STDRO=""
if [ -n "${NOEMA_STD:-}" ]; then STDARG="--std $NOEMA_STD"; STDRO="--ro $NOEMA_STD"; fi
scripts/rustmir-sandboxed.sh noema-rust-translate --ro "$NMRX" --rw "$OUT/corpus" $STDRO -- \
  $STDARG corpus-plan "$W/$OUT/corpus/plan.txt" "$NMRX"/*.nmrx
cp "$RHO/Cargo.toml" "$RHO/Cargo.lock" "$OUT/rho/"; cp -r "$RHO/crates" "$RHO/modules" "$OUT/rho/"
# the fixture crate (&mut, cells, closures, trait objects); NMRX_DIR holds its export, nyn_fixtures.lib.nmrx
mkdir -p "$OUT/rho/crates/nyn-fixtures"; cp -r plugins/rust/translate/harness/fixtures/Cargo.toml plugins/rust/translate/harness/fixtures/src "$OUT/rho/crates/nyn-fixtures/"
python plugins/rust/translate/harness/gen_harness.py "$OUT/corpus/plan.txt" "$OUT/rho"
( cd "$OUT/rho" && CARGO_BUILD_JOBS=2 CARGO_TARGET_DIR="$W/$OUT/target" RUSTFLAGS="--cap-lints allow" \
    cargo +nightly-2026-04-16 build --release --offline -p noema-harness )
.lake/build/bin/noema-sandbox-demo.exe "$WOUT\target\release\noema-harness.exe" --grant-r "$WOUT\corpus" \
  --mem 8000000000 --cpu 600000 --wall 300000 -- "$WOUT\corpus\plan.txt" | grep -v '^EXIT' | tr -d '\r' > "$OUT/rust.txt"
# the reference side runs in SHARDS processes (functions dealt round-robin), each under its own caps, and the outputs
# are put back in plan order: a body that runs threads is run under four schedules (WG-6545), so one process no longer
# fits its CPU cap (each process: 2.3 GB peak, under the 8 GB cap; one hour of CPU)
SHARDS="${NOEMA_AGREE_SHARDS:-2}"
awk -v n="$SHARDS" -v dir="$OUT/corpus" '/^fn /{k=(k+1)%n} {print > (dir "/plan." k ".txt")}' "$OUT/corpus/plan.txt"
for k in $(seq 0 $((SHARDS - 1))); do
  ( RUSTMIR_CPU=3600000 NOEMA_WALL_MS=4200000 scripts/rustmir-sandboxed.sh noema-rust-translate --ro "$NMRX" --ro "$OUT/corpus" $STDRO -- \
      $STDARG corpus-run "$W/$OUT/corpus/plan.$k.txt" "$NMRX"/*.nmrx > "$OUT/lean.$k.txt" 2> "$OUT/lean.$k.err" || true ) &
done
wait
for k in $(seq 0 $((SHARDS - 1))); do
  grep -q '^EXIT 0 ' "$OUT/lean.$k.txt" || { echo "reference side, shard $k: $(grep '^EXIT' "$OUT/lean.$k.txt")"; exit 1; }
done
cat "$OUT"/lean.[0-9]*.txt | grep -v '^EXIT' | tr -d '\r' | sort -s -n -k1,1 > "$OUT/lean.txt"
sort -s -n -k1,1 "$OUT/rust.txt" -o "$OUT/rust.txt"
# a function the harness cannot call (not public) is reported NOFN by the Rust side: its cases are not comparable
awk '$NF=="NOFN"{print $1}' "$OUT/rust.txt" | sort -u > "$OUT/nofn.txt"
echo "not callable from the harness: $(wc -l < "$OUT/nofn.txt") functions, $(awk '$NF=="NOFN"' "$OUT/rust.txt" | wc -l) cases (not compared)"
awk 'FILENAME==ARGV[1]{skip[$1]=1; next} !($1 in skip)' "$OUT/nofn.txt" "$OUT/rust.txt" > "$OUT/rust.cmp.txt"
awk 'FILENAME==ARGV[1]{skip[$1]=1; next} !($1 in skip)' "$OUT/nofn.txt" "$OUT/lean.txt" > "$OUT/lean.cmp.txt"
diff "$OUT/rust.cmp.txt" "$OUT/lean.cmp.txt" && echo "AGREE: $(wc -l < "$OUT/rust.cmp.txt") cases"
