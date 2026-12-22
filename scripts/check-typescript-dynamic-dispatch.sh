#!/usr/bin/env bash
# Ordinary mutable-realm differential checks. Every disagreement is fatal.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$1
project=plugins/typescript/adversarial/dynamic-dispatch
mkdir "$out"
cat "$project"/*.tsv | tr -d '\r' > "$out/cases.tsv"
test -s "$out/cases.tsv"
win() { cygpath -m "$(realpath "$1")"; }
wo=$(win "$out")
wp=$(win "$project")
node() {
  .lake/build/bin/noema-sandbox-demo.exe 'C:\Program Files\nodejs\node.exe' --env TZ=UTC \
    --grant-r "$wp" --grant-r "$TSLIB" --grant-r "$(win plugins/typescript/export)" \
    --grant-r "$(win runtime/telemetry)" --grant-r "$(win runtime/inputs)" --grant-r "$(win runtime/compute)" \
    --grant-r "$wo" --grant-w "$wo" --mem 6000000000 --cpu 120000 --wall 180000 -- \
    --preserve-symlinks --preserve-symlinks-main "$@" | tr -d '\r'
}
native() {
  bash plugins/syntax/scripts/sandboxed.sh noema-ts --ro "$wo" --ro "$wp" --rw "$wo" -- "$@" | tr -d '\r'
}
node "$TSLIB/tsc.js" -v > "$out/version.txt"
grep -Eq '^EXIT 0 timedOut=false mem=false cpu=false ' "$out/version.txt"
grep -Fx 'Version 6.0.3' "$out/version.txt"
node "$(win plugins/typescript/export/tsexport.cjs)" --tslib "$TSLIB" --project "$wp/tsconfig.json" --out "$wo/export.tsx1" > "$out/export.txt"
grep -Eq '^EXIT 0 timedOut=false mem=false cpu=false ' "$out/export.txt"
node "$TSLIB/tsc.js" -p "$wp/tsconfig.json" --outDir "$wo/dist" > "$out/tsc.txt"
grep -E '^EXIT 0 timedOut=false mem=false cpu=false' "$out/tsc.txt"
test -s "$out/export.tsx1"
test ! -s "$out/export.tsx1.refused.tsv"
echo '{"type":"module"}' > "$out/dist/package.json"
node "$wp/reference.mjs" "$wo/cases.tsv" "$wo/dist" > "$out/ordinary.log"
grep -E '^EXIT 0 timedOut=false mem=false cpu=false' "$out/ordinary.log"
grep -v '^EXIT ' "$out/ordinary.log" > "$out/oracle.tsv"
native js-census "$wo/export.tsx1" "$wp" "$wo/up.tsv" > "$out/census.txt"
grep -Eq '^EXIT 0 timedOut=false mem=false cpu=false ' "$out/census.txt"
native js-observe "$wo/export.tsx1" "$wp" "$wo/cases.tsv" > "$out/observed.jsonl"
grep -Eq '^EXIT 0 timedOut=false mem=false cpu=false ' "$out/observed.jsonl"
python - "$out" "$project" <<'PY'
from pathlib import Path
import sys,json,collections
out,project=map(Path,sys.argv[1:])
cases = [line.split('\t') for line in (out/'cases.tsv').read_text().splitlines()]
expected = [line.split('\t') for line in (out/'oracle.tsv').read_text().splitlines()]
refusals={l.split(" ",2)[1]:l.split(" ",3)[2] for l in (out/'census.txt').read_text().splitlines() if l.startswith("REFUSED ")}
observed = [json.loads(line) for line in (out/'observed.jsonl').read_text().splitlines() if not line.startswith('EXIT ')]
if not cases or len(set(k for k,_ in cases))!=len(cases) or len(cases)!=len(observed) or len(expected)!=len(cases):
    raise SystemExit("invalid case set")
limits=project/'unsupported.txt'
known=dict(l.split('\t') for l in limits.read_text().splitlines() if l) if limits.exists() else {}
states=collections.Counter()
with (out/'results.tsv').open('w', encoding='utf8') as results:
    for (k,key),(eid,want),got in zip(cases, expected, observed):
        if not (eid==k==got['id'] and key==got['key']): raise SystemExit("misaligned cases")
        actual=got['outcome']
        if actual=="stuck:unknown definition" and key in refusals:
            actual="fail:"+refusals[key]
        state='agree' if actual==want else 'refused' if actual.startswith('fail:js.refused.') else 'wrong'
        states[state]+=1
        print(k,state,actual,sep='\t',file=results)
        if state=='refused' and known.get(k)==actual: del known[k]
        elif state!='agree':
            print('investigate',k,actual)
            states['unexpected']+=1
print(states)
import subprocess
subprocess.run([sys.executable,"-B",project/"generate.py","--minimize",out/"results.tsv"], stdout=(out/"minimized.json").open("w"),check=True)
if known or states['unexpected'] or not states['agree']: raise SystemExit(1)
PY
