"""Adversarial wire controls for the diagnostic join. No Lean replay or proof credit."""
import unittest

from inventory_audit import parse
from inventory_lean import _decode
from inventory_receipts import GRAPH, PROOF, SOURCE, _data_hash, _data_parts, receipt_id
from inventory_store import digest, encode, fields_of, snapshot_hash, string
from shared_theorem_join import _catalog, join_shared_theorems


def pack(value):
    return b"".join(_data_parts(value))


def value(node):
    return b"\x0e\x07" + string(node[0]) + b"\0" + pack(node)


def terms(helper, extra=False, name="law"):
    # One archive has an additional unrelated name before the selected DAG.
    names = (["unused"] if extra else []) + [name, "P", helper]
    rows = [{"in": i, "str": dict(pre=0, str=n)} for i, n in enumerate(names, 1)]
    i = names.index(name) + 1
    return rows + [dict(ie=0, const=dict(name=i + 1, us=[])), dict(ie=1, const=dict(name=i + 2, us=[])),
                   dict(thm=dict(name=i, levelParams=[], type=0, value=1, all=[i]))]


def fixture(*, mixed=False, checked_z=None, checked_a=(), withhold_a=False,
            join_imports=("Z", "A"), external=None):
    pin = "leanprover/lean4:v4.36.0"
    sources = {"lean-toolchain": pin.encode(), "lakefile.lean": b""}
    catalog, headers, entries, records = [], [], [], []
    objects = {"root": b"root"}
    # Import order deliberately disagrees with both catalog and alphabetical order.
    # X realizes the same name in an unrelated executable.
    for m, imports in (("A", []), ("X", []), ("Z", []), ("Join", list(join_imports))):
        path, source = m + ".lean", m.encode()
        sources[path] = source
        sha = digest(source)
        name, refs = ("use", ["law"]) if m == "Join" else ("law", ["P", m])
        body = refs if m == "Join" else [m]
        kind = 1 if m == "X" or (mixed and m == "Z") else 2
        decl = ("lean.graph.Declaration", kind, [name, False, 3, 7, [], refs[:1], refs])
        declarations = [decl]
        roles = [("Roles", 0, [name, body, [], False])]
        member = name
        if m == "A" and withhold_a:
            member = "other"
            declarations.append(("lean.graph.Declaration", kind, [member, False, 3, 7, [], refs[:1], refs]))
            roles.append(("Roles", 0, [member, body, [], False]))
        model = ("lean.graph.Module", 0, [m, imports, declarations])
        node = ("lean.graph.SourceModule", 0, [path, sha, "4.36.0", model])
        graph = GRAPH + _data_hash(node)
        payload = pack(("DependencyRoles", 0, [graph, roles]))
        outputs = {graph: value(node), "lean.roles:" + digest(payload): b"\x0e\x0f" + pack(payload)}
        proofs = []
        if m == "A" or (m == "Z" and checked_z is not None):
            archive = terms(m, extra=True, name=member)
            data = b"".join(encode(r) + b"\n" for r in archive)
            axioms = list(checked_a if m == "A" else checked_z)
            checked = ("lean.proof.CheckedDeclaration", 0, [member, "P", axioms, []])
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
        deps = [n for n in imports if n in ("A", "X", "Z")]
        catalog.append(("Entry", 0, [m, path, sha, deps, [], blob]))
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
    observation = dict(schema="lean.sharedTheorems.v2", compiler="4.36.0", toolchain=pin,
                       catalogSha256=digest(catalog), diagnosticOnly=True, modules=headers,
                       externalImports=[dict(module=m, imports=xs) for m, xs in sorted((external or {}).items())],
                       consumers=[dict(module="Join", privateProjectOrder=["Z", "A", "Join"],
                                       theorems=[] if mixed else [law])])
    deps = [dict(name=n, type=n == "P", body=n == "Z", family=False, ownerCandidates=[]) for n in ("P", "Z")]
    edge = dict(name="law", type=True, body=True, family=False, ownerCandidates=["A", "Z"])
    rows = [dict(module=m, name=n, kind="theorem", unsafe=False, path=m + ".lean", dependencies=ds,
                 unknown=["dependencyOwner"]) for m, n, ds in [("Z", "law", deps), ("Join", "use", [edge])]]
    if mixed:
        rows[0]["kind"] = "definition"
    diagnostic = dict(root="root", subtree="", target=dict(module="Z", name="law"),
                      scope="conservativeIndexedDependencies", possibleDeclarations=rows,
                      ambiguousOwners=[dict(scope="Join", name="law", ownerCandidates=["A", "Z"])],
                       unindexedLean=["lakefile.lean"], unindexedImports=sorted(set(join_imports) - {"Z", "A"}))
    if "Z" not in join_imports:
        diagnostic["possibleDeclarations"] = rows[:1]
        diagnostic["ambiguousOwners"] = []
    return dict(root="root", target=("Z", "law"), consumers=["Join"], inventory=inventory, sources=sources,
                ids=ids, get=objects.__getitem__, catalog=catalog, catalog_sha256=digest(catalog),
                observation=encode(observation), observation_sha256=digest(encode(observation)),
                diagnostic=diagnostic)


class Join(unittest.TestCase):
    def test_catalog_views_preserve_the_canonical_reader(self):
        raw = fixture()["catalog"]
        actual = _catalog(raw)
        self.assertEqual(actual, fields_of(_decode(raw), "Catalog"))
        for entry in actual[2]:
            payload = fields_of(entry, "Entry")[-1]
            self.assertIs(type(payload), memoryview)
            self.assertIs(payload.obj, raw)
            self.assertTrue(payload.readonly)
        with self.assertRaisesRegex(ValueError, "immutable"):
            _catalog(bytearray(raw))
        for bad in (raw[:-1], raw + b"\0", b"\x81\0" + raw[1:],
                    raw.replace(b"A.lean", b"\xff.lean", 1)):
            with self.subTest(prefix=bad[:5], size=len(bad)):
                with self.assertRaises(ValueError) as old:
                    _decode(bad)
                with self.assertRaises(ValueError) as new:
                    _catalog(bad)
                self.assertEqual(str(old.exception), str(new.exception))

    def test_checked_archive_is_lazy_and_reauthenticated(self):
        for consumer, expected_reads in (("A", 1), ("Join", 2)):
            args = fixture()
            proof, = [key for key in args["ids"] if key.startswith(PROOF)]
            if consumer == "A":
                # No collision in this scope. Module A still needs its initial
                # receipt check, but no second read for a theorem comparison.
                observation = parse(args["observation"])
                observation["consumers"] = [dict(module="A", privateProjectOrder=["A"], theorems=[])]
                raw = encode(observation)
                args.update(consumers=["A"], observation=raw, observation_sha256=digest(raw))
            original = args["get"]
            expected = join_shared_theorems(**args)
            for corrupt in (None, expected_reads):
                reads = []

                def read(key):
                    data = original(key)
                    if key == proof:
                        reads.append(key)
                        if len(reads) == corrupt:
                            return data[:-1] + bytes([data[-1] ^ 1])
                    return data

                with self.subTest(consumer=consumer, corrupt=corrupt):
                    args["get"] = read
                    if corrupt:
                        with self.assertRaisesRegex(ValueError, "invalid compiler object key"):
                            join_shared_theorems(**args)
                    else:
                        self.assertEqual(join_shared_theorems(**args), expected)
                    self.assertEqual(reads, [proof] * expected_reads)

    def test_cannot_omit_a_visible_mixed_collision(self):
        with self.assertRaisesRegex(ValueError, "non-theorem collision"):
            join_shared_theorems(**fixture(mixed=True))

    def test_private_scope_through_external_modules_preserves_indexed_unknowns(self):
        # External -> Relay reaches Z before A, even when the first direct
        # project import is A. A later direct import must not reorder Z.
        for direct, relay, indexed in ((["External", "A"], ["Z"], ["A"]),
                                       (["External", "A", "Z", "A"], ["Z"], ["A", "Z"]),
                                       (["External"], ["Z", "A"], [])):
            with self.subTest(direct=direct):
                args = fixture(join_imports=direct, external={"External": ["Relay", "Relay"], "Relay": relay})
                result = join_shared_theorems(**args)
                self.assertEqual(result["diagnostic"], args["diagnostic"])
                self.assertEqual(result["diagnostic"]["unindexedImports"], ["External"])
                consumer, = result["consumers"]
                self.assertEqual(consumer["privateProjectOrder"], ["Z", "A", "Join"])
                law, = consumer["theorems"]
                self.assertEqual((law["selectedOwner"], law["proofOwner"]), ("Z", "A"))
                self.assertEqual(law["edges"][0]["ownerCandidates"], indexed)
                self.assertEqual(law["assumptionAgreement"], "unknown")

    def test_external_import_table_and_private_order_must_agree_after_repinning(self):
        args = fixture(join_imports=["External"], external={"External": ["Relay"], "Relay": ["Z", "A"]})

        def hide_owner(o):
            o["externalImports"][1]["imports"].remove("Z")
            o["consumers"][0]["theorems"].clear()

        for change in (lambda o: o.update(schema="lean.sharedTheorems.v1"),
                       lambda o: o.pop("externalImports"),
                       lambda o: o["externalImports"].pop(),
                       lambda o: o["externalImports"].reverse(),
                       lambda o: o["externalImports"].append(dict(module="Unused", imports=[])),
                       lambda o: o["externalImports"].insert(0, dict(module="A", imports=[])),
                       lambda o: o["externalImports"].append(o["externalImports"][-1]),
                       lambda o: o["externalImports"][1]["imports"].append("External"),
                       lambda o: o["externalImports"][1]["imports"].append("Join"),
                       lambda o: o["externalImports"][1]["imports"].reverse(),
                       lambda o: o["externalImports"][1]["imports"].append("Missing"),
                       lambda o: o["consumers"][0]["privateProjectOrder"].reverse(),
                       lambda o: o["consumers"][0]["theorems"].clear(),
                       hide_owner):
            doc = parse(args["observation"])
            change(doc)
            raw = encode(doc)
            with self.subTest(change=change), self.assertRaises(ValueError):
                join_shared_theorems(**dict(args, observation=raw, observation_sha256=digest(raw)))

    def test_preserves_different_proofs_and_overlapping_roles(self):
        result = join_shared_theorems(**fixture())
        law, = result["consumers"][0]["theorems"]
        first, last = law["realizations"]
        self.assertEqual((first["owner"], last["owner"]), ("Z", "A"))
        self.assertIsNone(first["checkedMember"])
        self.assertEqual(first["proofStatus"], "absent")
        self.assertIsNone(first["moduleReceipt"])
        self.assertIsNone(first["recordedAssumptions"])
        self.assertEqual(law["assumptionAgreement"], "unknown")
        self.assertIn("checkedMember", first["unknown"])
        self.assertTrue(last["checkedMember"].startswith("lean.proof.checked:"))
        self.assertEqual([r["dependencies"][1]["name"] for r in (first, last)], ["Z", "A"])
        self.assertEqual(law["edges"], [dict(caller="use", type=True, body=True, family=False,
                                             ownerCandidates=["A", "Z"])])
        self.assertIs(result["diagnosticOnly"], True)
        self.assertNotIn("impactSha256", result)

    def test_checks_each_owners_assumptions_and_preserves_missing_members(self):
        for left, right, withheld, agreement in (
                ([], [], False, "same"),
                (["Classical.choice"], ["Classical.choice"], False, "same"),
                (["Classical.choice"], ["propext"], False, "different"),
                ([], ["Classical.choice"], False, "different"),
                ([], ["Classical.choice"], True, "unknown")):
            with self.subTest(left=left, right=right, withheld=withheld):
                result = join_shared_theorems(**fixture(checked_z=left, checked_a=right, withhold_a=withheld))
                law, = result["consumers"][0]["theorems"]
                first, last = law["realizations"]
                self.assertEqual(law["assumptionAgreement"], agreement)
                self.assertEqual(first["recordedAssumptions"], left)
                self.assertEqual(first["proofStatus"], "checked")
                self.assertEqual(first["moduleReceipt"], first["checkedMember"])
                self.assertTrue(last["moduleReceipt"].startswith(PROOF))
                self.assertEqual(last["proofStatus"], "withheld" if withheld else "checked")
                self.assertEqual(last["recordedAssumptions"], None if withheld else right)
                self.assertEqual(last["checkedMember"], None if withheld else last["moduleReceipt"])
                self.assertEqual("checkedMember" in last["unknown"], withheld)
                self.assertIs(result["diagnosticOnly"], True)
        with self.assertRaisesRegex(ValueError, "invalid recorded assumptions"):
            join_shared_theorems(**fixture(checked_z=["untrusted"]))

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
        def rewrite(law, change, index=-1):
            row = law["realizations"][index]
            obj = parse(row["record"])
            change(obj["terms"])
            row["record"] = encode(obj).decode()
            row["recordSha256"] = digest(encode(obj))
            if index == -1:
                law["selectedRecordSha256"] = row["recordSha256"]

        def swap_term(rows):
            rows.insert(-1, dict(ie=2, app=dict(fn=1, arg=1)))
            rows[-1]["thm"]["value"] = 2

        # The nonselected owner's DAG is just as binding. Preserve its
        # dependencies and reported graph hashes while changing the term.
        args = fixture(checked_z=["Classical.choice"])
        obs = parse(args["observation"])
        rewrite(obs["consumers"][0]["theorems"][0], swap_term, 0)
        args.update(observation=encode(obs), observation_sha256=digest(encode(obs)))
        with self.assertRaisesRegex(ValueError, "different stored theorem terms"):
            join_shared_theorems(**args)

        for change in (lambda o, t: o["modules"][-1]["imports"].reverse(),
                       lambda o, t: o["modules"][0].update(isModule=True),
                       lambda o, t: o["consumers"][0].update(theorems=[]),
                       lambda o, t: t.update(selectedOwner="A"),
                       lambda o, t: t.update(proofOwner="Z"),
                       lambda o, t: t["realizations"][0].update(recordedAssumptions=[]),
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
