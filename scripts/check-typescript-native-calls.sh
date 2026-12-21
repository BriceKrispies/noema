#!/usr/bin/env bash
# One checked program deliberately contains working and refused call targets,
# multiple module entries, cycles, and a separate importer with a refused effect.
# Compare each positive entry against a fresh TypeScript emit and Node module graph.
set -euo pipefail
cd "$(dirname "$0")/.."
root="${1:?pass a new output directory}"
mkdir "$root"
check_mode() {
  local mode="$1" out="$root/$1"
  export PROJECT=plugins/typescript/adversarial/native-calls
  if [ "$mode" = legacy ]; then PROJECT="$PROJECT/legacy"; fi
  export CASES="$PROJECT/cases.tsv"
  export NODEREC="$PROJECT/node.tsv"
  bash scripts/ts-coverage.sh "$out"
  winpath() { cygpath -m "$(realpath "$1")"; }
  dir=$(winpath "$out")
  src=$(winpath "$PROJECT")
  sbx() {
    bash plugins/syntax/scripts/sandboxed.sh noema-ts --ro "$out" --rw "$out" --ro "$PROJECT" -- "$@" | tr -d '\r'
  }
  sbx js-observe "$dir/web.tsx1" "$src" "$src/refusals.tsv" > "$out/negative.jsonl"
  sbx js-census "$dir/web.tsx1" "$src" "$dir/validated.tsv" --validate-reuse > "$out/validated.log"
  cmp "$out/up.tsv" "$out/validated.tsv"
  python - "$out" "$PROJECT" <<'PY'
import json, sys
from pathlib import Path
out, project = map(Path, sys.argv[1:])
def lines(path):
    return path.read_text(encoding='utf8').splitlines()
inputs = [row.split('\t') for row in lines(project/'cases.tsv')]
cases = [row[0] for row in inputs]
fresh = lines(out/'web.node.fresh.tsv')
oracle = [row.split('\t') for row in fresh]
if fresh != lines(project/'node.tsv'):
    raise SystemExit('TypeScript execution differs from the recorded observations')
if not cases or len(set(cases)) != len(cases) or cases != [row[0] for row in oracle]:
    raise SystemExit('Incomplete TypeScript observations')
for case, result in zip(inputs, oracle):
    if len(result) not in (2, 3) or not result[1] or result[1] in ('nohost', 'fuel', 'invalid-host-event') or result[1].startswith(('fail:', 'stuck:')):
        raise SystemExit(f'Incomplete outcome for {case[0]}: {result}')
    if 'reflect' in case[2:] and (len(result) != 3 or not result[2]):
        raise SystemExit(f'Missing reflection observations for {case[0]}')
for report in ('validated.log', 'negative.jsonl'):
    if not any(s.startswith('EXIT 0 timedOut=false mem=false cpu=false ') for s in lines(out/report)):
        raise SystemExit(f'Sandbox failure in {report}')
if (lines(out/'tsc.txt') or any(s.startswith('UNTYPED ') for s in lines(out/'js-census.txt'))
        or not any(s.startswith('JS-CENSUS-OK ') for s in lines(out/'validated.log'))):
    raise SystemExit('Compiler or native validation failed')
observed = [json.loads(s) for s in lines(out/'negative.jsonl') if s.startswith('{')]
expected = [s.split('\t') for s in lines(project/'refusals.tsv')]
if [(r['id'],r['key']) for r in observed] != [tuple(row[:2]) for row in expected]:
    raise SystemExit('Missing refusal controls')
legacy = project.name == 'legacy'
reasons = ({'replacement': 'decorator-result', 'override': 'reflect-decorate',
            'descriptorKind': 'decorator-descriptor', 'descriptorRead': 'decorator-descriptor-read'}
           if legacy else
           {'direct': 'callee-refused', 'dynamic': 'callee-refused', 'replacement': 'decorator-result',
            'poison': 'module-evaluation-refused', 'contextOperation': 'decorator-context-operation',
            'shadowedCall': 'shadowed-call', 'namespaceReceiver': 'namespace-receiver',
            'refusedResult': 'callee-refused', 'invalidTarget': 'not-callable',
            'namespaceTag': 'namespace-receiver', 'missingPrototype': 'function-property',
            'missingBind': 'function-property', 'hasPrototype': 'function-property',
            'unlinkedSide': 'module-evaluation-refused', 'nsMethod': 'module-evaluation-refused',
            'sparseConversion': 'sparse-array-conversion', 'asyncParent': 'function-property',
            'deletedPush': 'array-prototype-property', 'appendFrozenArgument': 'assignment-failure',
            'stackVisible': 'error-property', 'pushOverride': 'array-method-receiver', 'pushReadOnlyLength': 'assignment-failure',
            'ownRowIterator': 'pattern-iterator', 'ownOuterIterator': 'pattern-iterator',
            'skipElidedGetter': 'pattern-iterator', 'skipDoneGetter': 'pattern-iterator',
            'capturedNextMethod': 'pattern-iterator', 'getterConstructor': 'new-expression',
            'collectionPrototypeMember': 'collection-prototype-property',
            'collectionBrandSize': 'collection-dispatch', 'collectionBrandCall': 'collection-dispatch',
            'collectionPrototypeSize': 'reflect-set-prototype-of', 'collectionPrototypeCall': 'reflect-set-prototype-of',
            'readEarlyClass': 'module-evaluation-refused', 'collectionPrototypeSwap': 'reflect-set-prototype-of',
            'refusedFunctionEscape': 'callee-refused', 'refusedFunctionInvoke': 'callee-refused',
            'earlyLexicalCapture': 'closure-capture', 'refusedLocalEscape': 'callee-refused',
            'errorOptions': 'error-options', 'errorCoercion': 'error-message-coercion',
            'brokenLink': 'module-evaluation-refused', 'patternEntry': 'module-evaluation-refused',
            'guardedCall': 'module-evaluation-refused', 'guardedType': 'module-evaluation-refused',
            'mixedUse': 'module-evaluation-refused',
            'blockedAlias': 'module-evaluation-refused', 'blockedEntry': 'module-evaluation-refused'})
if not legacy:
    trace = [s.split(' ', 7) for s in lines(out/'js-census.txt') if s.startswith('CAUSE ')]
    report = lines(out/'js-census.txt')
    blocked = {s.split(' ', 2)[2] for s in report if s.startswith('ENTRY-BLOCKED ')}
    entries = {s.split(' ', 2)[1]: s.split(' ', 2)[2] for s in report if s.startswith('ENTRY-BLOCKED ')}
    barriers = [s.split(' ', 6) for s in report if s.startswith('ENTRY-BARRIER ')]
    if sorted(entries) != sorted(row[1] for row in barriers):
        raise SystemExit('Missing or duplicated entry barrier')
    plans = {entries[row[1]]: (row[2], row[6], int(row[5])) for row in barriers}
    for file, phase, prior in [('stateLink', 'link', 0), ('statePattern', 'evaluation', 0),
                               ('stateBarrier', 'evaluation', 1), ('stateBlocked', 'evaluation', 2)]:
        path = 'src/' + file + '.ts'
        if plans.get(path) != (phase, path, prior):
            raise SystemExit(f'Incorrect entry order for {path}: {plans.get(path)}')
    source = (project/'src/stateLink.ts').read_bytes().decode('utf-8')
    prefix = source[:source.index('import "./side-types.js"')]
    if int(next(row[4] for row in barriers if entries[row[1]] == 'src/stateLink.ts')) != len(prefix.encode('utf-16-le')) // 2:
        raise SystemExit('Link barrier lost the unresolved request location')
    for name in ['guardedCall', 'guardedType']:
        if 'TRANSLATED src/stateBlocked.ts:' + name not in report:
            raise SystemExit(f'Lost immutable binding observation {name}')
    if not any(r[7] == 'src/stateBlocked.ts:mixedUse' and r[5] == 'js.refused.module-state-unknown'
               for r in trace):
        raise SystemExit('Identity observation authorized a later property read')
    if not any(r[7].startswith('src/statePattern.ts:#stmt') and r[5] == 'js.refused.module-binding-pattern'
               for r in trace):
        raise SystemExit('Missing destructuring evaluation')
    if 'src/moduleEffectsBlocked.ts' not in blocked or 'src/moduleEffects.ts' in blocked:
        raise SystemExit(f'Incorrect module evaluation gate: {blocked}')
    # Entry evaluation fails before invocation. Independently require the
    # body's own refusal, even when the entry failure masks it at runtime.
    for key, reason in (('src/moduleEffectsBlocked.ts:blockedAlias', 'module-state-unknown'),
                        ('src/objectDispatchEarly.ts:readEarlyClass', 'new-expression')):
        [body] = [r for r in trace if r[7] == key]
        if body[5] != 'js.refused.' + reason:
            raise SystemExit(f'Incorrect body refusal: {body}')
    if 'TRANSLATED src/moduleEffectsBlocked.ts:blockedEntry' not in report:
        raise SystemExit('Independent primitive lost its body translation')
    [alias] = [r[1] for r in trace if r[7] == 'src/moduleEffectsBlocked.ts:blockedAlias']
    [state] = [s.split() for s in report if s.startswith(f'STATE {alias} ')]
    [effects] = [s.split() for s in report if s.startswith(f'EFFECTS {state[4]} ')]
    nodes = {r[1] for r in trace if r[7].startswith('src/moduleEffectsBlocked.ts:#stmt')
             and r[5] == 'js.refused.namespace-initializer'}
    if len(nodes) != 2 or effects[2] != '2' or set(effects[3].split(',')) != nodes:
        raise SystemExit(f'Incomplete state witness: {state}, {effects}, {nodes}')
    keys = {r[7].split(':')[-1]: r for r in trace if r[7].startswith('src/blocked-chain.ts:')}
    if set(keys) != {'firstCaller', 'secondCaller', 'via', 'leaf'}:
        raise SystemExit(f'Incomplete named dependency chain: {keys}')
    for caller, target in [('firstCaller', 'via'), ('secondCaller', 'via'), ('via', 'leaf')]:
        if keys[caller][2:5] != [keys[target][1], 'stop', keys['leaf'][1]]:
            raise SystemExit(f'Incorrect dependency chain: {keys}')
    if (keys['leaf'][2] != '-' or keys['leaf'][5] != 'js.refused.switch-declaration' or
            f"IMPACT 4 stop {keys['leaf'][1]}" not in lines(out/'js-census.txt')):
        raise SystemExit(f'Incorrect terminal or dependent count: {keys}')
if len(expected) != len(reasons) or {row[0] for row in expected} != set(reasons):
    raise SystemExit('Missing or duplicate refusal controls')
def probe(key):
    return '[get,hostfn:' + 'Reflect'.encode('utf-16-be').hex() + ',str:' + key.encode('utf-16-be').hex() + ']'
if legacy:
    for source in ('object', 'shadowed'):
        guards = [s for s in lines(out/'validated.log') if s.startswith('REFUSED src/' + source + '.ts:')
                  and '#dec js.refused.decorator-helper-shadowed at ' in s]
        if len(guards) != 1:
            raise SystemExit(f'Expected one shadowed helper in {source}, got {guards}')
    results = {row[0]: row[1:] for row in oracle}
    if (results['metadataAbsent'][0] != results['metadataPresent'][0] or
            results['metadataAbsent'][1] != probe('metadata') + ';' + probe('decorate') or
            '[apply,' not in results['metadataPresent'][1]):
        raise SystemExit('Installed and absent metadata probes were not independently observed')
for row in observed:
    reason = 'js.refused.' + reasons[row['id']]
    if legacy:
        count = {'replacement': 0, 'override': 0, 'descriptorKind': 2, 'descriptorRead': 3}[row['id']]
        log = ';'.join([probe('metadata')] * count + [probe('decorate')])
        if row['outcome'] != 'fail:' + reason + '\t' + log:
            raise SystemExit(f'Expected runtime refusal {reason} after {log}, got {row}')
    elif row.get('refusal') != reason and row['outcome'] != 'fail:' + reason:
        raise SystemExit(f'Expected {reason}, got {row}')
summary = f'AGREE {len(cases)} of {len(cases)} cases; disagreements 0'
if summary not in lines(out/'agree.txt'):
    raise SystemExit((out/'agree.txt').read_text(encoding='utf8'))
print(summary, 'and',len(expected),'named refusals')
PY
}
check_mode standard
check_mode legacy
bash scripts/check-typescript-helpers.sh "$root/imported"
