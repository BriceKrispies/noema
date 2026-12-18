"""Adversarial wire controls for the diagnostic join. No Lean replay or proof credit."""
import unittest

from inventory_audit import parse
from inventory_receipts import GRAPH, SOURCE, _data_hash, _data_parts, receipt_id
from inventory_store import digest, encode, snapshot_hash, string
from shared_theorem_join import join_shared_theorems


def pack(value):
    return b"".join(_data_parts(value))


def value(node):
    return b"\x0e\x07" + string(node[0]) + b"\0" + pack(node)


def terms(helper, extra=False):
    # One archive has an additional unrelated name before the selected DAG.
    names = (["unused"] if extra else []) + ["law", "P", helper]
    rows = [{"in": i, "str": dict(pre=0, str=n)} for i, n in enumerate(names, 1)]
    i = names.index("law") + 1
    return rows + [dict(ie=0, const=dict(name=i + 1, us=[])), dict(ie=1, const=dict(name=i + 2, us=[])),
                   dict(thm=dict(name=i, levelParams=[], type=0, value=1, all=[i]))]


def fixture(*, mixed=False):
    pin = "leanprover/lean4:v4.36.0"
    sources = {"lean-toolchain": pin.encode(), "lakefile.lean": b""}
    catalog, headers, entries, records = [], [], [], []
    objects = {"root": b"root"}
    # Import order deliberately disagrees with both catalog and alphabetical order.
    # X realizes the same name in an unrelated executable.
    for m, imports in (("A", []), ("X", []), ("Z", []), ("Join", ["Z", "A"])):
        path, source = m + ".lean", m.encode()
        sources[path] = source
        sha = digest(source)
        name, refs = ("use", ["law"]) if m == "Join" else ("law", ["P", m])
        body = refs if m == "Join" else [m]
        kind = 1 if m == "X" or (mixed and m == "Z") else 2
        decl = ("lean.graph.Declaration", kind, [name, False, 3, 7, [], refs[:1], refs])
        model = ("lean.graph.Module", 0, [m, imports, [decl]])
        node = ("lean.graph.SourceModule", 0, [path, sha, "4.36.0", model])
        graph = GRAPH + _data_hash(node)
        roles = [("Roles", 0, [name, body, [], False])]
        payload = pack(("DependencyRoles", 0, [graph, roles]))
        outputs = {graph: value(node), "lean.roles:" + digest(payload): b"\x0e\x0f" + pack(payload)}
        proofs = []
        if m == "A":
            archive = terms(m, extra=True)
            data = b"".join(encode(r) + b"\n" for r in archive)
            checked = ("lean.proof.CheckedDeclaration", 0, [name, "P", [], []])
            proofs = [("lean.proof.ReplayedModule", 0, [m, "4.36.0", sha, False, [], [checked],
                       ("lean.proof.KernelTerms", 0, [len(archive), data]), _data_hash(model), True])]
            proof = receipt_id(proofs)
            outputs[proof] = value(proofs[0])
            outputs[SOURCE + sha + ":" + path] = value(("lean.proof.Source", 0,
                [path, sha, proof, graph, digest(outputs[graph])]))
        objects.update(outputs)
        entries.append(dict(path=path, sha256=sha, steps=[dict(plugin="elaborator:lean-compiler-syntax",
                            outputs=[dict(id=k, content=digest(v)) for k, v in outputs.items()])]))
        blob = pack(("Module", 1, [model, proofs, [], [("DependencyRoles", 0, [roles])]]))
        catalog.append(("Entry", 0, [m, path, sha, imports, [], blob]))
        headers.append(dict(module=m, path=path, sourceSha256=sha, payloadSha256=digest(blob), isModule=False,
                            imports=[dict(module=n, importAll=False, isExported=True, isMeta=False)
                                     for n in imports]))
        if m in ("A", "Z"):
            raw = encode(dict(typeHash="3", bodyHash="7", terms=terms(m)))
            records.insert(0, dict(owner=m, recordSha256=digest(raw), record=raw.decode()))
    for p in ("lean-toolchain", "lakefile.lean"):
        entries.append(dict(path=p, sha256=digest(sources[p]), steps=[]))
    catalog = pack(("Catalog", 0, [pin, digest(b""), catalog]))
    ids = {k: digest(v) for k, v in objects.items()}
    inventory = dict(root="root", rootContent=ids["root"], snapshot=snapshot_hash(sorted(ids.items())),
                     toolHashes=[digest(catalog)], leanVersion="4.36.0", entries=entries)
    law = dict(name="law", selectedOwner="Z", proofOwner="A",
               selectedRecordSha256=records[-1]["recordSha256"], realizations=records)
    observation = dict(schema="lean.sharedTheorems.v1", compiler="4.36.0", toolchain=pin,
                       catalogSha256=digest(catalog), diagnosticOnly=True, modules=headers,
                       consumers=[dict(module="Join", theorems=[] if mixed else [law])])
    deps = [dict(name=n, type=n == "P", body=n == "Z", family=False, ownerCandidates=[]) for n in ("P", "Z")]
    edge = dict(name="law", type=True, body=True, family=False, ownerCandidates=["A", "Z"])
    rows = [dict(module=m, name=n, kind="theorem", unsafe=False, path=m + ".lean", dependencies=ds,
                 unknown=["dependencyOwner"]) for m, n, ds in [("Z", "law", deps), ("Join", "use", [edge])]]
    if mixed:
        rows[0]["kind"] = "definition"
    diagnostic = dict(root="root", subtree="", target=dict(module="Z", name="law"),
                      scope="conservativeIndexedDependencies", possibleDeclarations=rows,
                      ambiguousOwners=[dict(scope="Join", name="law", ownerCandidates=["A", "Z"])],
                      unindexedLean=["lakefile.lean"], unindexedImports=[])
    return dict(root="root", target=("Z", "law"), consumers=["Join"], inventory=inventory, sources=sources,
                ids=ids, get=objects.__getitem__, catalog=catalog, catalog_sha256=digest(catalog),
                observation=encode(observation), observation_sha256=digest(encode(observation)),
                diagnostic=diagnostic)


class Join(unittest.TestCase):
    def test_cannot_omit_a_visible_mixed_collision(self):
        with self.assertRaisesRegex(ValueError, "non-theorem collision"):
            join_shared_theorems(**fixture(mixed=True))

    def test_preserves_different_proofs_and_overlapping_roles(self):
        result = join_shared_theorems(**fixture())
        law, = result["consumers"][0]["theorems"]
        first, last = law["realizations"]
        self.assertEqual((first["owner"], last["owner"]), ("Z", "A"))
        self.assertIsNone(first["checkedMember"])
        self.assertIn("checkedMember", first["unknown"])
        self.assertTrue(last["checkedMember"].startswith("lean.proof.checked:"))
        self.assertEqual([r["dependencies"][1]["name"] for r in (first, last)], ["Z", "A"])
        self.assertEqual(law["edges"], [dict(caller="use", type=True, body=True, family=False,
                                             ownerCandidates=["A", "Z"])])
        self.assertIs(result["diagnosticOnly"], True)
        self.assertNotIn("impactSha256", result)

    def test_wrong_pin_or_incomplete_diagnostic(self):
        for key in ("observation_sha256", "catalog_sha256", "root", "consumers"):
            args = fixture()
            args[key] = ["A"] if key == "consumers" else "stale"
            with self.subTest(key=key), self.assertRaises(ValueError):
                join_shared_theorems(**args)
        for field in ("ambiguousOwners", "possibleDeclarations", "unindexedLean"):
            args = fixture()
            args["diagnostic"][field].pop()
            with self.subTest(field=field), self.assertRaises(ValueError):
                join_shared_theorems(**args)
        for field, v in (("ownerCandidates", ["A"]), ("body", False), ("family", 0), ("type", None)):
            args = fixture()
            args["diagnostic"]["possibleDeclarations"][-1]["dependencies"][0][field] = v
            with self.subTest(field=field), self.assertRaises(ValueError):
                join_shared_theorems(**args)

    def test_inconsistent_capture_even_with_recomputed_digest(self):
        def rewrite(law, change):
            row = law["realizations"][-1]
            obj = parse(row["record"])
            change(obj["terms"])
            row["record"] = encode(obj).decode()
            row["recordSha256"] = law["selectedRecordSha256"] = digest(encode(obj))

        def swap_term(rows):
            rows.insert(-1, dict(ie=2, app=dict(fn=1, arg=1)))
            rows[-1]["thm"]["value"] = 2

        for change in (lambda o, t: o["modules"][-1]["imports"].reverse(),
                       lambda o, t: o["modules"][0].update(isModule=True),
                       lambda o, t: o["consumers"][0].update(theorems=[]),
                       lambda o, t: t.update(selectedOwner="A"),
                       lambda o, t: t.update(proofOwner="Z"),
                       lambda o, t: t.update(selectedRecordSha256=t["realizations"][0]["recordSha256"]),
                       lambda o, t: t["realizations"].pop(),
                       lambda o, t: t["realizations"].reverse(),
                       lambda o, t: t["realizations"][0].update(owner="X"),
                       lambda o, t: rewrite(t, lambda rows: rows[-1]["thm"].update(levelParams={})),
                       lambda o, t: rewrite(t, swap_term)):
            args = fixture()
            obs = parse(args["observation"])
            change(obs, obs["consumers"][0]["theorems"][0])
            args.update(observation=encode(obs), observation_sha256=digest(encode(obs)))
            with self.subTest(change=change), self.assertRaises(ValueError):
                join_shared_theorems(**args)


if __name__ == "__main__":
    unittest.main()
