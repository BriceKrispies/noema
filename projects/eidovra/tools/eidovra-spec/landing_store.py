#!/usr/bin/env python3
"""The store-commit step of the landing check (WG-6998, WG-7016): commit the whole translation of the specification into a store.

`translate.py roots-check`, the holes and the pin checks all read the translation; none of them hands it to a store, and a
store refuses what they accept (a name the specification's store does not hold, an unknown id, a type error).  This step commits
the specification's notes and every unit of the translation the landing's roots step kept, in dependency order, into a store, so a
translation the store refuses never lands.

    python tools/eidovra-spec/landing_store.py --translation DIR [--cache DIR] [--all] [--digest]

The commit is a chain of items committed into an empty store:

  * the root item: the root object, `eid.Option`, `eid.Result`, the translated type ADTs and the command schema (they depend on
    the specification's type and cmd records only);
  * the translation units: the strongly connected components of the file dependency graph, in a canonical order, by height (the foundations
    first, the units nothing depends on last) and then by first file name;
  * the note items: an empty note for every id a unit refers to, grouped by the first unit of the order that refers to it, in
    spans of `UNIT_SPAN` units, and committed right before the first unit of the span (a unit needs the notes to exist, not
    their text); then, last, every note with its text (`load_store.plan`), by file.  A new REQ, AC or ADR id that only late units
    refer to is a change of a late span, and a change of a text changes the last items only.

Both orders depend on the translation and the specification only, never on history, so a full commit and an incremental one
commit the same items in the same order and reach the same revisions.  The store is copied every `--segment` items and the
copy is named by the chain of the hashes of the items committed so far (the root and note operations, the units' translated
text) and by the Noema pin and the text of the scripts that decide what is committed.  A warm run restores the longest chain it
holds and commits the rest: the first item that changed and the items after it in the order.  A new pin or changed scripts name
another checkpoint directory (a full commit).  `--all` commits everything and writes the checkpoints again.  `--digest` prints
the head snapshot and the hash of the latest revisions (it loads the store: about a minute).

Exit status 0 when every item committed.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
KEY_INPUTS = ["landing_store.py", "export_spec.py", "load_store.py", "fingerprint.py"]
MEM = 6 * 10**9       # the cap of every program this step runs, bytes
NOTE_BATCH = 2000     # notes per transaction (a transaction costs about as much as a unit; the notes in it cost little)
UNIT_SPAN = 44        # the notes first referred to by this many consecutive units are one item, committed before the first of them (a switch between notes and units reloads the store, about 10 s)
sys.path.insert(0, str(HERE))

TOKEN = re.compile(r"[A-Za-z][A-Za-z0-9_]*[:\-][A-Za-z0-9_.\-]*[A-Za-z0-9_]")


def scripts_key(pin: str) -> str:
    h = hashlib.sha256(pin.encode())
    for f in KEY_INPUTS:
        h.update((HERE / f).read_bytes())
    return h.hexdigest()[:20]


def unit_order(tr, manifest):
    """The units of the translation in the canonical commit order, each with the text it commits.

    A unit is a strongly connected component of the file dependency graph.  The order is by height, the longest chain of units that
    depend on a unit (the foundations first, the units nothing depends on last), then by the unit's first file.  A listing or
    requirements file that only others read comes late, so the usual landing, which changes such files, changes late items only; the
    order is a topological one (a unit has a greater height than every unit that depends on it)."""
    from translate import commit_order
    comps = commit_order(manifest, None)          # dependencies first
    of = {f: i for i, c in enumerate(comps) for f in c}
    users = {i: set() for i in range(len(comps))}
    for i, c in enumerate(comps):
        for f in c:
            for d in manifest[f]["deps"]:
                if d in of and of[d] != i:
                    users[of[d]].add(i)
    height = {}
    for i in reversed(range(len(comps))):         # a unit's users come after it in `comps`
        height[i] = 1 + max((height[u] for u in users[i]), default=-1)
    order = sorted(range(len(comps)), key=lambda i: (-height[i], comps[i][0]))
    units = []
    for i in order:
        c = comps[i]
        text = b"".join(f.encode() + b"\0" + (tr / "nl" / (f[:-3] + ".nl")).read_bytes() + b"\0" for f in c)
        units.append((c, text))
    return units


def referenced_ids(text: bytes, ids: set) -> set:
    """The specification ids a unit's text names (an over-approximation: any token that is an id, or an id followed by `.N` parts)."""
    found = set()
    for t in set(TOKEN.findall(text.decode("utf-8", "replace"))):
        while t:
            if t in ids:
                found.add(t)
                break
            if "." not in t:
                break
            t = t.rsplit(".", 1)[0]
    return found


def build_items(tr, manifest, doc):
    """The chain: [(kind, payload, text)], kind `txn` (a list of operations) or `unit` (a list of spec files)."""
    import load_store
    root_ops, id_ops, def_ops, _ref, _rd, _types, _cmds = load_store.plan(doc)
    ops_of = {i: op for i, op in id_ops}
    file_of = {r["id"]: r["file"] for r in doc["definitions"]}
    units = unit_order(tr, manifest)
    ids = set(ops_of)
    first = {}
    for p, (_c, text) in enumerate(units):
        for i in referenced_ids(text, ids):
            first.setdefault(i, p)
    spans = {}
    for i in sorted(first):
        spans.setdefault(first[i] // UNIT_SPAN, []).append(i)

    def stub(i):
        oid = ops_of[i]["put"][0]
        return {"put": [oid, {"note": {"target": "eid.spec.root", "text": ""}}]}

    def txns(ops):
        return [("txn", ops[k:k + NOTE_BATCH]) for k in range(0, len(ops), NOTE_BATCH)]

    # a unit needs the notes it refers to to exist, nothing of their text: each is committed as an empty note before the first unit
    # that refers to it, and every note is committed with its text at the end, so a change of a text (the files that refer to an
    # id, the fields of a work package) changes the last items only
    items = [("txn", root_ops)]
    for p, (c, _text) in enumerate(units):
        if p % UNIT_SPAN == 0:
            items += txns([stub(i) for i in spans.get(p // UNIT_SPAN, [])])
        items.append(("unit", c))
    items += txns([ops_of[i] for i in sorted(ids, key=lambda i: (file_of[i], i))])
    items += txns(def_ops)
    text_of = {tuple(c): t for c, t in units}
    out = []
    for kind, payload in items:
        body = json.dumps(payload, sort_keys=True).encode() if kind == "txn" else text_of[tuple(payload)]
        out.append((kind, payload, hashlib.sha256(kind.encode() + b"\0" + body).hexdigest()))
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--translation", required=True, help="the directory `translate.py roots-check --out` kept")
    ap.add_argument("--cache", default=str(Path(os.environ.get("LOCALAPPDATA", tempfile.gettempdir())) / "eidovra-landing-cache"))
    ap.add_argument("--digest", action="store_true", help="print the head snapshot and the digest of the latest revisions (loads the store: about a minute)")
    ap.add_argument("--all", action="store_true", help="a full commit: restore no checkpoint (the checkpoints are written again)")
    ap.add_argument("--segment", type=int, default=50, help="items between two checkpoints of the store")
    ap.add_argument("--wall", type=int, default=600)
    a = ap.parse_args()
    import fingerprint
    import noema_pin
    from load_store import Rpc
    from translate import run_capped
    try:
        lang = noema_pin.pinned_noema_lang()
    except noema_pin.Refused as f:
        print(f"REFUSED {f}")
        return 2
    # the store commit needs only the core shell: noema-core.exe (Noema since 6128552e) has no plugin and no Lean
    # runtime dependency; older pins have only noema.exe, which was then the core
    core = lang.parent / "noema-core.exe"
    noema = str(core if core.exists() else lang.parent / "noema.exe")
    pin = noema_pin.read_pin()
    tr = Path(a.translation)
    t0 = time.time()
    with tempfile.TemporaryDirectory(prefix="eid-landing-store-") as td:
        exp = Path(td) / "export.json"
        r = subprocess.run([sys.executable, str(HERE / "export_spec.py"), "--eidovra", str(ROOT), "--out", str(exp)],
                           cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace")
        if r.returncode != 0:
            print((r.stdout + r.stderr)[-1500:])
            print("store-commit: the specification export failed")
            return 1
        doc = json.loads(exp.read_text(encoding="utf-8"))
        manifest = json.loads((tr / "manifest.json").read_text(encoding="utf-8"))
        items = build_items(tr, manifest, doc)
        key = scripts_key(pin)
        chain = ["scripts:" + key]
        for _k, _p, h in items:
            chain.append(hashlib.sha256((chain[-1] + h).encode()).hexdigest()[:24])
        kdir = Path(a.cache) / key / "ckpt"
        kdir.mkdir(parents=True, exist_ok=True)
        marks = list(range(0, len(items), a.segment)) + [len(items)]
        fp = fingerprint.read(tr / "spec-fingerprint.json")

        def ck(i):
            return kdir / (chain[i] + ".db")

        start = 0
        if not a.all:
            for i in reversed(marks):
                if i and ck(i).exists():
                    start = i
                    break
        nunit = sum(1 for k, _p, _h in items if k == "unit")
        nunit_done = sum(1 for k, _p, _h in items[:start] if k == "unit")
        print(f"store-commit: {len(items)} items ({nunit} translation units) in canonical order, prepared in {time.time() - t0:.1f} s; "
              + ("--all: full commit" if a.all else f"{start} restored from a checkpoint, {len(items) - start} to commit "
                 f"({nunit - nunit_done} translation units)"))
        t1 = time.time()
        db = Path(td) / "c.db"
        if start:
            shutil.copyfile(ck(start), db)
        stage = {}
        failed = False
        lo = start
        for hi in [m for m in marks if m > start]:
            # a segment is runs of notes (one rpc session) and runs of units (one `translate.py commit`)
            k = lo
            while k < hi:
                kind = items[k][0]
                e = k
                while e < hi and items[e][0] == kind:
                    e += 1
                if kind == "txn":
                    rpc = Rpc(noema, str(db))
                    for _k, ops, _h in items[k:e]:
                        rpc.call("txn.commit", {"author": "eidovra-spec-importer", "message": "eidovra spec", "ops": ops})
                    rpc.close()
                else:
                    if fp is not None:
                        fingerprint.write(Path(str(db) + fingerprint.SUFFIX), fp)
                    order = Path(td) / "order.json"
                    order.write_text(json.dumps([p for _k, p, _h in items[k:e]]), encoding="utf-8")
                    rc, out, err = run_capped([sys.executable, str(HERE / "translate.py"), "commit", "--out", a.translation, "--db", str(db),
                                               "--noema", str(lang), "--mem", str(MEM), "--wall", str(a.wall), "--order", str(order),
                                               "--batch-size", str(e - k), "--run-dir", str(Path(td) / f"run{k}")], a.wall + 120, MEM, {})
                    text = out + err
                    for l in text.strip().splitlines():
                        if "FAIL" in l or "REFUSED" in l:
                            print(l[:1500])
                        m = re.match(r"\s+((?:lang|store)\.\w+)\s+([0-9.]+) s", l)
                        if m:
                            stage[m.group(1)] = stage.get(m.group(1), 0) + float(m.group(2))
                    if rc != 0 or " failed 0" not in text:
                        print(f"store-commit: FAILED in items {k}..{e} (rc {rc})")
                        failed = True
                        break
                k = e
            if failed:
                break
            tmp = Path(str(ck(hi)) + ".part")
            shutil.copyfile(db, tmp)
            os.replace(tmp, ck(hi))
            lo = hi
        print(f"store-commit: commit {time.time() - t1:.1f} s; " + ", ".join(f"{k} {v:.0f} s" for k, v in sorted(stage.items(), key=lambda kv: -kv[1])[:4]))
        if failed:
            return 1
        if a.digest:
            r = subprocess.run([noema, "--db", str(db), "call", "rev.log", "{}"], capture_output=True, text=True, encoding="utf-8")
            log = json.loads(r.stdout)["result"]["log"]
            digest = hashlib.sha256("\n".join(f"{e['rev']} {e['snapshot']}" for e in sorted(log, key=lambda e: e["rev"])).encode()).hexdigest()
            print(f"store-commit: head revision {max(e['rev'] for e in log)}, snapshot {max(log, key=lambda e: e['rev'])['snapshot']}; "
                  f"digest of the {len(log)} latest revisions {digest}")
    # keep the checkpoints of this chain and of the previous run's chain, drop the rest
    cj = kdir.parent / "chains.json"
    chains = json.loads(cj.read_text()) if cj.exists() else []
    chains = ([chain] + [c for c in chains if c != chain])[:2]
    cj.write_text(json.dumps(chains))
    live = {h + ".db" for c in chains for h in c[1:]}
    for f in kdir.iterdir():
        if f.name not in live:
            f.unlink()
    print("store-commit: every item of the translation committed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
