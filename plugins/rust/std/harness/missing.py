"""Lists the census items without a model or a refusal, heaviest first.  usage: missing.py MODELLED.txt [N]"""
import json, sys, re
items = json.load(open('plugins/rust/std/census/std_items.json'))
done = {}
for l in open(sys.argv[1], encoding='utf-8'):
    p = l.rstrip('\n').split('\t')
    if len(p) >= 2: done[p[1]] = p[0]
n = int(sys.argv[2]) if len(sys.argv) > 2 else 80
miss = sorted([e for e in items if e['path'] not in done], key=lambda e: -e['calls'])
tot = sum(e['calls'] for e in items)
print('modelled/refused:', sum(1 for e in items if e['path'] in done), 'of', len(items), 'items;',
      'weight missing', sum(e['calls'] for e in miss), 'of', tot)
for e in miss[:n]:
    print(e['calls'], e['path'][:150])
