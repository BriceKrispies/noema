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


def reference(name, owners=(), selected=None, status="missing"):
    return dict(name=name, ownerCandidates=list(owners), selectedOwner=selected, status=status)


def fixture(*, mixed=False, checked_z=None, checked_a=(), withhold_a=False, nested=False,
            join_imports=("Z", "A"), external=None, external_refs=False, follower=None,
            omit_type_use=False):
    pin = "leanprover/lean4:v4.36.0"
    sources = {"lean-toolchain": pin.encode(), "lakefile.lean": b""}
    catalog, headers, entries, records = [], [], [], []
    objects = {"root": b"root"}
    # Import order deliberately disagrees with both catalog and alphabetical order.
    # X realizes the same name in an unrelated executable.
    if external_refs:
        # Other is authenticated, but visible only to X. Vendor.Z precedes
        # Vendor.A in private order despite the opposite header sort order.
        join_imports = ("External", "Z", "A")
        external = {"Other": [], "External": ["Vendor.Z", "Vendor.A", "Vendor.Z"],
                    "Vendor.A": [], "Vendor.Z": []}
    modules = [("A", []), ("X", ["Other"] if external_refs else []), ("Z", []), ("Join", list(join_imports))]
    if nested:
        modules.append(("Reverse", ["A", "Z"]))
    if follower:
        modules.append(("Follower", list(follower)))
        modules.append(("Tail", ["Follower"]))
    helpers = []

    def realization(owner, name, dependency):
        raw = encode(dict(typeHash="3", bodyHash="7", terms=terms(dependency, name=name)))
        return dict(owner=owner, recordSha256=digest(raw), record=raw.decode())

    for m, imports in modules:
        path, source = m + ".lean", m.encode()
        sources[path] = source
        sha = digest(source)
        # In each branch the exact same proof term refers to that branch's
        # own helper. Reverse changes which head survives the private import.
        local = nested and m in ("A", "Z")
        helper = "aux" if local else m
        name = {"Join": "use", "Reverse": "useBack"}.get(m, "law")
        refs = ["law"] if imports else ["P", helper]
        body = refs if imports else [helper]
        kind = 1 if m == "X" or (mixed and m == "Z") else 2
        types, family = refs[:1], []
        if m == "Follower":
            name, refs, body, types = "relayUse", ["use"], ["use"], []
        if m == "Tail":
            name, refs, body, types = "tail", ["relayUse"], ["relayUse"], []
        if m == "Join" and omit_type_use:
            refs, body = [], []
        if external_refs and m == "X":
            # A project owner outside Join's private scope cannot hide
            # the external symbol used by Join.
            name, refs, body, types = "disjoint", [], [], []
        if external_refs and m == "Join":
            refs = ["law", "missing", "disjoint", "ambiguous", "unresolved"]
            types = ["law", "ambiguous", "disjoint"]
            body, family = ["law", "disjoint", "unresolved"], ["missing"]
        decl = ("lean.graph.Declaration", kind, [name, False, 3, 7, [], types, refs])
        declarations = [decl]
        roles = [("Roles", 0, [name, body, family, False])]
        if external_refs and m == "Join":
            # Reference coverage is module-wide even for a declaration
            # outside the target's reverse closure. Emit each spelling once.
            used = ["detached", "disjoint"]
            declarations.append(("lean.graph.Declaration", 1, ["unused", False, 3, 7, [], [], used]))
            roles.append(("Roles", 0, ["unused", used, [], False]))
        if local:
            leaf = "propext" if m == "A" else "intro"
            declarations.append(("lean.graph.Declaration", 2, ["aux", False, 3, 7, [], ["P"], ["P", leaf]]))
            roles.append(("Roles", 0, ["aux", [leaf], [], False]))
            helpers.insert(0, realization(m, "aux", leaf))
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
            archive = terms(helper, extra=True, name=member)
            data = b"".join(encode(r) + b"\n" for r in archive)
            axioms = list(checked_a if m == "A" else checked_z)
            checked = ("lean.proof.CheckedDeclaration", 0, [member, "P", axioms, []])
            proofs = [("lean.proof.ReplayedModule", 0, [m, "4.36.0", sha, False, [], [checked],
                       ("lean.proof.KernelTerms", 0, [len(archive), data]), _data_hash(model), True])]
            proof = receipt_id(proofs)
            outputs[proof] = value(proofs[0])
            outputs[SOURCE + sha + ":" + path] = value(("lean.proof.Source", 0,
                [path, sha, proof, graph, digest(outputs[graph])]))
        legacy = m == "Join" and omit_type_use
        if legacy:
            del outputs["lean.roles:" + digest(payload)]
        objects.update(outputs)
        entries.append(dict(path=path, sha256=sha, steps=[dict(plugin="elaborator:lean-compiler-syntax",
                            outputs=[dict(id=k, content=digest(v)) for k, v in outputs.items()])]))
        blob = pack(("Module", 0, [model, proofs, []]) if legacy else
                    ("Module", 1, [model, proofs, [], [("DependencyRoles", 0, [roles])]]))
        deps = [n for n in imports if n in ("A", "X", "Z", "Join", "Follower")]
        catalog.append(("Entry", 0, [m, path, sha, deps, [], blob]))
        headers.append(dict(module=m, path=path, sourceSha256=sha, payloadSha256=digest(blob), isModule=False,
                            imports=[dict(module=n, importAll=False, isExported=True, isMeta=False)
                                     for n in imports]))
        if m in ("A", "Z"):
            records.insert(0, realization(m, name, helper))
    for p in ("lean-toolchain", "lakefile.lean"):
        entries.append(dict(path=p, sha256=digest(sources[p]), steps=[]))
    catalog = pack(("Catalog", 0, [pin, digest(b""), catalog]))
    ids = {k: digest(v) for k, v in objects.items()}
    inventory = dict(root="root", rootContent=ids["root"], snapshot=snapshot_hash(sorted(ids.items())),
                     toolHashes=[digest(catalog)], leanVersion="4.36.0", entries=entries)
    law = dict(name="law", selectedOwner="Z", proofOwner="A",
               selectedRecordSha256=records[-1]["recordSha256"], realizations=records)
    observation = dict(schema="lean.sharedTheorems.v3", compiler="4.36.0", toolchain=pin,
                       catalogSha256=digest(catalog), diagnosticOnly=True, modules=headers,
                       externalImports=[dict(module=m, imports=xs) for m, xs in sorted((external or {}).items())],
                       consumers=[dict(module="Join", privateProjectOrder=["Z", "A", "Join"], externalReferences=[],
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
    if follower:
        diagnostic["unindexedImports"].append("Unseen")
    if external_refs:
        diagnostic["unindexedImports"] = ["External", "Other"]
        rows[1]["dependencies"].extend([
            dict(name="missing", type=False, body=False, family=True, ownerCandidates=[]),
            dict(name="disjoint", type=True, body=True, family=False, ownerCandidates=[]),
            dict(name="ambiguous", type=True, body=False, family=False, ownerCandidates=[]),
            dict(name="unresolved", type=False, body=True, family=False, ownerCandidates=[]),
        ])
        observation["consumers"][0]["externalReferences"] = [
            reference("ambiguous", ["Vendor.Z", "Vendor.A"], "Vendor.Z", "ambiguous"),
            reference("detached", [], "External", "unresolved"),
            reference("disjoint", ["Vendor.A"], "Vendor.A", "unique"),
            reference("missing"),
            reference("unresolved", ["Vendor.Z"], "External", "unresolved"),
        ]
        observation["consumers"].append(dict(module="X", privateProjectOrder=["X"],
                                             externalReferences=[], theorems=[]))
    if nested:
        aux = dict(name="aux", selectedOwner="Z", proofOwner="A",
                   selectedRecordSha256=helpers[-1]["recordSha256"], realizations=helpers)
        observation["consumers"][0]["theorems"] = [aux, law]
        reverse = [dict(t, selectedOwner="A", proofOwner="Z", realizations=t["realizations"][::-1],
                        selectedRecordSha256=t["realizations"][0]["recordSha256"]) for t in (aux, law)]
        observation["consumers"].append(dict(module="Reverse", privateProjectOrder=["A", "Z", "Reverse"],
                                             externalReferences=[], theorems=reverse))
        deps[1].update(name="aux", ownerCandidates=["Z"])
        rows.append(dict(rows[-1], module="Reverse", path="Reverse.lean", name="useBack"))
        diagnostic["ambiguousOwners"] = [dict(scope=m, name=n, ownerCandidates=["A", "Z"])
                                         for m in ("Join", "Reverse") for n in ("aux", "law")]
    consumers = [c["module"] for c in observation["consumers"]]
    return dict(root="root", target=("Z", "law"), consumers=consumers, inventory=inventory, sources=sources,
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
                observation["consumers"] = [dict(module="A", privateProjectOrder=["A"], theorems=[],
                                                  externalReferences=[reference("A"), reference("P")])]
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

    def test_external_references_do_not_resolve_indexed_unknowns_or_confer_authority(self):
        args = fixture(external_refs=True)
        for selected in ("External", None):
            doc = parse(args["observation"])
            refs = doc["consumers"][0]["externalReferences"]
            refs[-1]["selectedOwner"] = selected
            raw = encode(doc)
            result = join_shared_theorems(**dict(args, observation=raw, observation_sha256=digest(raw)))
            self.assertEqual(result["schema"], "lean.sharedTheoremJoin.v4")
            self.assertIs(result["diagnosticOnly"], True)
            self.assertNotIn("impactSha256", result)
            self.assertEqual(result["diagnostic"], args["diagnostic"])
            join, other = result["consumers"]
            self.assertEqual(join["externalReferences"], refs)
            self.assertEqual(other["externalReferences"], [])
            # No proof, checked membership or assumptions are implied by an
            # external owner, even when there is exactly one candidate.
            for row in join["externalReferences"]:
                self.assertEqual(set(row), {"name", "ownerCandidates", "selectedOwner", "status"})
            use = result["diagnostic"]["possibleDeclarations"][1]
            self.assertIn("dependencyOwner", use["unknown"])
            self.assertEqual([e["ownerCandidates"] for e in use["dependencies"][1:]], [[], [], [], []])

    def test_external_references_reject_inconsistent_resealed_observations(self):
        args = fixture(external_refs=True)
        for case, change in (
                ("omitted", lambda r: r.pop(1)),  # detached declaration
                ("omitted family", lambda r: r.pop(3)),
                ("duplicate", lambda r: r.insert(1, r[0])),
                ("extra", lambda r: r.append(reference("unusedName"))),
                ("order", lambda r: r.reverse()),
                ("project reference", lambda r: r[2].update(name="law")),
                ("duplicate owner", lambda r: r[0].update(ownerCandidates=["Vendor.Z", "Vendor.Z"])),
                ("owner order", lambda r: r[0].update(ownerCandidates=["Vendor.A", "Vendor.Z"],
                                                     selectedOwner="Vendor.A")),
                ("project owner", lambda r: r[2].update(ownerCandidates=["Z"], selectedOwner="Z")),
                ("out of scope", lambda r: r[2].update(ownerCandidates=["Other"], selectedOwner="Other")),
                ("foreign", lambda r: r[2].update(ownerCandidates=["Unknown"], selectedOwner="Unknown")),
                ("project selection", lambda r: r[4].update(selectedOwner="A")),
                ("foreign selection", lambda r: r[4].update(selectedOwner="Other")),
                ("last owner", lambda r: r[0].update(selectedOwner="Vendor.A")),
                ("wrong unique", lambda r: r[2].update(selectedOwner="External")),
                ("empty unique", lambda r: r[2].update(ownerCandidates=[])),
                ("multiple unique", lambda r: r[0].update(status="unique")),
                ("single ambiguous", lambda r: r[2].update(status="ambiguous")),
                ("missing selection", lambda r: r[3].update(selectedOwner="External")),
                ("missing candidate", lambda r: r[3].update(ownerCandidates=["External"])),
                ("unknown status", lambda r: r[3].update(status="checked")),
                ("receipt", lambda r: r[2].update(checkedMember=PROOF + "a" * 64)),
                ("assumptions", lambda r: r[2].update(recordedAssumptions=[])),
                ("authority", lambda r: r[2].update(diagnosticOnly=False))):
            doc = parse(args["observation"])
            change(doc["consumers"][0]["externalReferences"])
            raw = encode(doc)
            with self.subTest(case=case), self.assertRaises(ValueError):
                join_shared_theorems(**dict(args, observation=raw, observation_sha256=digest(raw)))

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
                # The private graph always resolves law to project modules,
                # even when the indexed graph has no route to either.
                self.assertEqual(consumer["externalReferences"], [])
                law, = consumer["theorems"]
                self.assertEqual((law["selectedOwner"], law["proofOwner"]), ("Z", "A"))
                self.assertEqual(law["edges"][0]["ownerCandidates"], indexed)
                self.assertEqual(law["edges"][0]["privateProjectCandidates"], ["A", "Z"])
                private = result["privateImpact"]
                self.assertEqual(private["ambiguousOwners"], [
                    dict(scope="Join", name="law", ownerCandidates=["A", "Z"])])
                source, call = private["possibleDeclarations"]
                self.assertEqual((source["module"], call["module"]), ("Z", "Join"))
                self.assertEqual(call["dependencies"][0]["ownerCandidates"], ["A", "Z"])
                self.assertIn("dependencyOwner", call["unknown"])
                self.assertEqual(private["observedConsumers"], ["Join"])
                self.assertEqual(private["unobservedConsumers"], ["A", "X", "Z"])
                self.assertEqual(private["missingImportHeaders"], [])
                self.assertFalse(private["externalBodiesChecked"])
                self.assertEqual(law["assumptionAgreement"], "unknown")

    def test_only_visible_project_owner_is_behind_external_bridge(self):
        args = fixture(join_imports=["External"], external={"External": ["Relay"], "Relay": ["Z"]},
                       follower=["Join", "Unseen"])
        doc = parse(args["observation"])
        doc["consumers"][0].update(privateProjectOrder=["Z", "Join"], theorems=[])
        raw = encode(doc)
        result = join_shared_theorems(**dict(args, observation=raw, observation_sha256=digest(raw)))
        self.assertEqual(result["diagnostic"], args["diagnostic"])
        self.assertEqual(len(result["diagnostic"]["possibleDeclarations"]), 1)
        private = result["privateImpact"]
        self.assertEqual(private["scope"], "privateProjectDependencies")
        self.assertEqual(private["ambiguousOwners"], [])
        source, follower, tail, caller = private["possibleDeclarations"]
        self.assertEqual(private["missingImportHeaders"], ["Unseen"])
        self.assertEqual(private["incompleteScopes"], ["Follower", "Tail"])
        self.assertEqual(follower["unknown"], ["privateImportScope"])
        self.assertEqual(tail["unknown"], ["privateImportScope"])
        self.assertEqual(private["unresolvedCallers"], [])
        self.assertEqual(caller["unknown"], [])
        self.assertIn("Follower", private["unobservedConsumers"])
        self.assertEqual((follower["module"], follower["name"]), ("Follower", "relayUse"))
        self.assertEqual(follower["dependencies"][0]["ownerCandidates"], ["Join"])
        self.assertEqual((source["module"], caller["module"]), ("Z", "Join"))
        self.assertEqual(caller["dependencies"], [
            dict(name="law", type=True, body=True, family=False, ownerCandidates=["Z"])])
        self.assertNotIn("impactSha256", private)

    def test_missing_header_preserves_unresolved_callers_transitively(self):
        args = fixture(join_imports=["External"], external={"External": ["Z", "A"]},
                       follower=["Unseen"])
        private = join_shared_theorems(**args)["privateImpact"]
        self.assertEqual([r["module"] for r in private["possibleDeclarations"]], ["Z", "Join"])
        self.assertEqual(private["unresolvedEdges"], [
            dict(possibleOwner="Join", dependency="use", callerModule="Follower", caller="relayUse")])
        self.assertEqual(private["unresolvedCallers"], [
            dict(module="Follower", name="relayUse"), dict(module="Tail", name="tail")])

    def test_reject_legacy_graph_with_missing_type_reference(self):
        with self.assertRaisesRegex(ValueError, "type dependency absent"):
            join_shared_theorems(**fixture(omit_type_use=True))

    def test_external_import_table_and_private_order_must_agree_after_repinning(self):
        args = fixture(join_imports=["External"], external={"External": ["Relay"], "Relay": ["Z", "A"]})

        def hide_owner(o):
            o["externalImports"][1]["imports"].remove("Z")
            o["consumers"][0]["theorems"].clear()

        for change in (lambda o: o.update(schema="lean.sharedTheorems.v1"),
                       lambda o: o.update(schema="lean.sharedTheorems.v2"),
                       lambda o: o["consumers"][0].pop("externalReferences"),
                       lambda o: o["consumers"][0].update(externalReferences=[reference("law")]),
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
                                             ownerCandidates=["A", "Z"], privateProjectCandidates=["A", "Z"])])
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

    def test_identical_terms_keep_owner_local_assumptions_in_both_import_orders(self):
        for checked_z, withheld in (([], False), (None, False), ([], True), (None, True)):
            with self.subTest(checked_z=checked_z, withheld=withheld):
                args = fixture(nested=True, checked_a=["propext"], checked_z=checked_z, withhold_a=withheld)
                result = join_shared_theorems(**args)
                self.assertIs(result["diagnosticOnly"], True)
                forward, reverse = result["consumers"]
                for consumer, order in ((forward, ["Z", "A"]), (reverse, ["A", "Z"])):
                    aux, law = consumer["theorems"]
                    self.assertEqual([aux["name"], law["name"]], ["aux", "law"])
                    left, right = aux["realizations"]
                    self.assertNotEqual(left["recordSha256"], right["recordSha256"])
                    left, right = law["realizations"]
                    self.assertEqual(left["recordSha256"], right["recordSha256"])
                    self.assertNotEqual(left["graph"], right["graph"])
                    if checked_z is not None and not withheld:
                        self.assertNotEqual(left["checkedMember"], right["checkedMember"])
                    self.assertEqual([law["selectedOwner"], law["proofOwner"]], order)
                    self.assertEqual([r["owner"] for r in law["realizations"]], order)
                    self.assertEqual(law["assumptionAgreement"],
                                     "unknown" if withheld or checked_z is None else "different")
                    for r in law["realizations"]:
                        owner = r["owner"]
                        self.assertEqual(r["dependencies"][1]["ownerCandidates"], [owner])
                        if (owner == "A" and withheld) or (owner == "Z" and checked_z is None):
                            self.assertEqual(r["proofStatus"], "withheld" if owner == "A" else "absent")
                            self.assertIsNone(r["recordedAssumptions"])
                            self.assertIsNone(r["checkedMember"])
                            self.assertIn("checkedMember", r["unknown"])
                        else:
                            self.assertEqual(r["recordedAssumptions"], ["propext"] if owner == "A" else [])
                            self.assertEqual(r["proofStatus"], "checked")
                            self.assertEqual(r["checkedMember"], r["moduleReceipt"])
                            self.assertTrue(r["checkedMember"].startswith(PROOF))

    def test_rehashed_cross_consumer_substitutions(self):
        for change in ("same-digest-owner", "different-helper", "unchecked-proof"):
            args = fixture(nested=True, checked_a=["propext"])
            obs = parse(args["observation"])
            first, second = (c["theorems"] for c in obs["consumers"])
            if change == "same-digest-owner":
                # The digest alone cannot identify which owner's proof was selected.
                self.assertEqual(first[1]["selectedRecordSha256"], second[1]["selectedRecordSha256"])
                second[1]["proofOwner"] = first[1]["proofOwner"]
                reason = "different theorem selection"
            else:
                target = second[0 if change == "different-helper" else 1]
                selected = target["realizations"][-1]
                self.assertEqual(selected["owner"], "Z")
                if change == "different-helper":
                    selected["record"] = first[0]["realizations"][-1]["record"]
                else:
                    # Keep the unchecked owner's graph hashes and dependency
                    # edges intact. Its exact observation must still be stable.
                    record = parse(selected["record"])
                    record["terms"].insert(-1, dict(ie=2, app=dict(fn=1, arg=1)))
                    record["terms"][-1]["thm"]["value"] = 2
                    selected["record"] = encode(record).decode()
                selected["recordSha256"] = target["selectedRecordSha256"] = digest(selected["record"].encode())
                reason = "owner changed across consumers"
            raw = encode(obs)
            args.update(observation=raw, observation_sha256=digest(raw))
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, reason):
                join_shared_theorems(**args)

    def test_missing_pinned_receipt_cannot_be_replaced_by_identical_other_owner(self):
        args = fixture(nested=True, checked_a=["propext"], checked_z=[])
        entry, = (e for e in args["inventory"]["entries"] if e["path"] == "Z.lean")
        outputs = entry["steps"][0]["outputs"]
        removed = [o for o in outputs if o["id"].startswith((SOURCE, PROOF))]
        self.assertEqual(len(removed), 2)
        for o in removed:
            outputs.remove(o)
            del args["ids"][o["id"]]
        args["inventory"]["snapshot"] = snapshot_hash(sorted(args["ids"].items()))
        with self.assertRaisesRegex(ValueError, "different stored graph or receipt"):
            join_shared_theorems(**args)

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
