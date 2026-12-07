#!/usr/bin/env bash
# The golden-1 and reference inputs of the valley render, by content hash (WG-6471): the camera file, the scene, the
# golden-1 manifest and frames, the reference image and the contact-sheet tool.  The data lives in Noema's out area
# (out/inputs, git-ignored); the hashes are tracked in plugins/nyn/CUTOVER-INPUTS.tsv.  No path is part of the record.
#
#   plugins/nyn/scripts/cutover-inputs.sh INPUT_DIR > plugins/nyn/CUTOVER-INPUTS.tsv     # regenerate the record
#   plugins/nyn/scripts/cutover-inputs.sh --check INPUT_DIR                             # verify INPUT_DIR against the record
#
# INPUT_DIR is the directory laid out as out/inputs (golden1/..., reference/...); the tracked tool is read from
# plugins/nyn/tools.  Rows: kind <TAB> sha256 <TAB> name, where name is relative to INPUT_DIR (or to plugins/nyn for tools).
# The golden-1 frames are also checked against the manifest's '## png' section (the reference's own hashes).
set -eu
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
CHECK=0; if [ "${1:-}" = "--check" ]; then CHECK=1; shift; fi
IN="$1"
rows() {
  printf 'scene\t%s\tgolden1/scenes/golden1.scene\n' "$(sha256sum "$IN/golden1/scenes/golden1.scene" | cut -d' ' -f1)"
  printf 'ncam\t%s\tgolden1/scenes/golden.ncam\n' "$(sha256sum "$IN/golden1/scenes/golden.ncam" | cut -d' ' -f1)"
  printf 'names\t%s\tgolden1/scenes/golden.names\n' "$(sha256sum "$IN/golden1/scenes/golden.names" | cut -d' ' -f1)"
  printf 'manifest\t%s\tgolden1/manifest.txt\n' "$(sha256sum "$IN/golden1/manifest.txt" | cut -d' ' -f1)"
  (cd "$IN/golden1/render/g1" && LC_ALL=C ls | grep -E '^still_[0-9]+\.png$' | while read -r f; do
     printf 'png\t%s\tgolden1/render/g1/%s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "$f"; done)
  printf 'reference\t%s\treference/valley-target.png\n' "$(sha256sum "$IN/reference/valley-target.png" | cut -d' ' -f1)"
  printf 'tool\t%s\ttools/contact_sheet.py\n' "$(sha256sum "$ROOT/plugins/nyn/tools/contact_sheet.py" | cut -d' ' -f1)"
}
if [ "$CHECK" = 0 ]; then
  echo "# golden-1 and reference inputs (WG-6471); regenerate with plugins/nyn/scripts/cutover-inputs.sh INPUT_DIR"
  rows
  exit 0
fi
# --check: the record (tracked) against the files, and the golden-1 frames against the manifest's '## png' section
REC="$ROOT/plugins/nyn/CUTOVER-INPUTS.tsv"
rows | grep -v '^#' > "${TMPDIR:-/tmp}/cutover-now.$$" || true
bad=0
while IFS=$'\t' read -r k h n; do
  grep -qxF "$(printf '%s\t%s\t%s' "$k" "$h" "$n")" "${TMPDIR:-/tmp}/cutover-now.$$" || { echo "MISMATCH $k $n"; bad=1; }
done < <(grep -v '^#' "$REC")
awk '/^## png/{p=1;next} /^## /{p=0} p && NF==2 {sub(/^\*/,"",$2); print $2" "$1}' "$IN/golden1/manifest.txt" | while read -r n h; do
  got=$(sha256sum "$IN/golden1/render/g1/$n" | cut -d' ' -f1); [ "$got" = "$h" ] || echo "FRAME-MISMATCH $n"; done
rm -f "${TMPDIR:-/tmp}/cutover-now.$$"
[ "$bad" = 0 ] && echo "cutover inputs: record matches" || exit 1
