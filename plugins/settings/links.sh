#!/usr/bin/env bash
# Settings-key links (WG-6552, criterion 2): every string literal of a reader source file whose text is exactly a key of
# the settings table (corpus/db/seeds/settings.csv) links that file to that key. The literal and its byte range come from
# the layer-1 tree of the file (`nsyn-export tree`, the tree-sitter grammars pinned in plugins/syntax/exporter), not from
# the text of the contract. Templates have no pinned grammar, so their uses of a key are listed as unlinked.
#
#   plugins/settings/links.sh     print the links; compare with plugins/settings/expected/links.txt
set -eu
cd "$(dirname "$0")/../.."
EXP="$PWD/plugins/syntax/exporter/target/release/nsyn-export.exe"
KEYS="$(tail -n +2 corpus/db/seeds/settings.csv | cut -d, -f1)"
ALT="$(echo "$KEYS" | sed 's/[.]/[.]/g' | paste -sd'|' -)"
cd corpus
for f in $(git ls-files '*.rs' '*.ts' '*.tsx' '*.cs' '*.mts' '*.cts' | sort); do
  case "$f" in
    *.rs) g=rust ;; *.cs) g=csharp ;; *.tsx) g=tsx ;; *) g=typescript ;;
  esac
  "$EXP" tree --grammar "$g" --file "$f" 2>/dev/null \
    | sed -E 's/^ *//' \
    | grep -E " [0-9]+\.\.[0-9]+ \"($ALT)\"$" \
    | while read -r kind range text; do
        key="${text#\"}"; key="${key%\"}"
        printf '%s\t%s\t%s\t%s\t%s\n' "$key" "$f" "$kind" "$range" "linked"
      done || true
done
for f in $(git ls-files 'server/templates/*.html' | sort); do
  grep -o "{{[a-z.]*}}" "$f" | sort -u | while read -r ref; do
    key="${ref#\{\{}"; key="${key%\}\}}"
    if echo "$KEYS" | grep -qx "$key"; then
      printf '%s\t%s\t-\t-\t%s\n' "$key" "$f" "unlinked: no pinned grammar for templates"
    fi
  done || true
done
