#!/usr/bin/env python3
"""Draw the stratified sample of formal criteria that the measurement of WG-6982 classified.

    python -I docs/criterion-harness/sample.py NAMES.jsonl N SEED OUT.jsonl

NAMES.jsonl is the output of names.py. The sample is proportional to the number of formal criteria of each area (the first
directory of the file under spec/), with at least one criterion per area, drawn with Python's `random.Random(SEED)`.
"""
import json
import random
import sys
from collections import defaultdict

rows = [json.loads(l) for l in open(sys.argv[1], encoding="utf-8")]
n, seed, out = int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
by = defaultdict(list)
for r in rows:
    by[r["area"]].append(r)
total = len(rows)
quota = {a: max(1, round(n * len(v) / total)) for a, v in by.items()}
while sum(quota.values()) > n:
    a = max(quota, key=lambda k: quota[k] - n * len(by[k]) / total)
    quota[a] -= 1
while sum(quota.values()) < n:
    a = max(quota, key=lambda k: n * len(by[k]) / total - quota[k])
    quota[a] += 1
rng = random.Random(seed)
pick = []
for a in sorted(by):
    pick += rng.sample(sorted(by[a], key=lambda r: r["id"]), quota[a])
with open(out, "w", encoding="utf-8") as f:
    for r in pick:
        f.write(json.dumps(r) + "\n")
print({a: quota[a] for a in sorted(quota)})
