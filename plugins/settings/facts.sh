#!/usr/bin/env bash
# The settings facts of the cross-language queries (WG-6596): every use of a settings key that plugins/settings/links.sh finds
# (a string literal of a source file whose text is exactly the key, from the layer-1 tree), as fact lines for
# `noema-query commit-facts`. The construct holding the literal is `@enclosing`. A template that names a key with `{{key}}`
# has no pinned grammar: it is an unknown `reads` of the key, at the line of the placeholder, never dropped.
#   plugins/settings/facts.sh > out/settings-facts.tsv
set -eu
cd "$(dirname "$0")/../.."
while IFS=$'\t' read -r key file kind range status; do
  case "$status" in
    linked) printf 'edge\treads\t@enclosing\tsetting:%s\tlayer1-string-literal\t%s\tb%s\n' "$key" "$file" "${range/../-}" ;;
    *) line="$(grep -n -F "{{$key}}" "corpus/$file" | head -1 | cut -d: -f1)"
       printf 'unknown\treads\tfile:%s\tsetting:%s\t%s\t%s\t%s:1-%s:1\n' "$file" "$key" "template placeholder {{$key}} in a file no layer-1 grammar parses ($status)" "$file" "$line" "$line" ;;
  esac
done < plugins/settings/expected/links.txt
