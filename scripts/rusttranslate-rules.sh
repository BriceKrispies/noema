#!/usr/bin/env bash
# Rule-level evidence for the integer rules (WG-6441): Rust writes the expected result of every rule case, the
# translation's rule expression is evaluated on the reference machine for the same case, the outputs must be identical.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=out/rules; mkdir -p "$OUT"
W="$(cygpath -m "$PWD")"; WOUT="$(cygpath -w "$PWD/$OUT")"
rustc +nightly-2026-04-16 -O --edition 2021 plugins/rust/translate/harness/rules.rs -o "$OUT/rules-expected.exe"
.lake/build/bin/noema-sandbox-demo.exe "$WOUT\rules-expected.exe" --mem 8000000000 --cpu 600000 --wall 300000 \
  | grep -v '^EXIT' | tr -d '\r' > "$OUT/expected.txt"
scripts/rustmir-sandboxed.sh noema-rust-translate --ro "$OUT" -- rules-run "$W/$OUT/expected.txt" \
  | grep -v '^EXIT' | tr -d '\r' > "$OUT/lean.txt"
diff "$OUT/expected.txt" "$OUT/lean.txt" && echo "AGREE: $(wc -l < "$OUT/expected.txt") rule cases"
