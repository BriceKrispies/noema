"""Position reconciliation and parser state controls for the combined stack."""
import os
from collections import Counter
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from formal_scoring import _roles
from inventory_audit import encode
from inventory_compare import _graph
from inventory_evidence import inventory, key_of, rank_blockers, root_key
from inventory_lean import (_catalog_rows, _commands, catalog_roles_pin, command_bindings, command_owner,
                            command_spans, family_origins, graph_rows)
from inventory_receipts import GRAPH, PROOF, SOURCE, _data_hash, _data_parts, checked_rows
from inventory_store import digest, nat, string


def value(node):
    header, body = _data_parts(node)
    return b"\x0e\x07" + string(node[0]) + nat(0) + header + body


def role_table(graph, rows):
    payload = b"".join(_data_parts(("DependencyRoles", 0, [graph, rows])))
    return "lean.roles:" + digest(payload), b"\x0e\x0f" + b"".join(_data_parts(payload))


class Commands(unittest.TestCase):
    def test_private_proof_helper_receipts(self):
        schema = "lean.proof.TheoremsWithMatchAuxiliaries"
        theorem = ("law", 0, [1, 0, 1, 17])
        helper = ("_private.Test.0.law.match_1", 1, [])

        def check(*members, commands=True, link=False, omit=False, receipt=schema):
            declarations, rows = [], []
            for name, tag, span in members:
                declarations.append(("lean.graph.Declaration", 2 - tag,
                                     [name, False, 1, 2, span, [], []]))
                rows.append(("lean.proof.CheckedDeclaration", tag,
                             [name, "True", [], ["program"] if link and tag == 1 else []]))
            model = ("lean.graph.Module", 0, ["Test", [], declarations])
            if omit:
                rows.pop()
            terms = ("lean.proof.KernelTerms", 0, [len(rows), b"{}\n" * len(rows)])
            fields = ["Test", "test", "source", False, [], rows, terms, _data_hash(model), commands]
            return checked_rows(receipt, fields, graph_rows(model))

        self.assertEqual(set(check(theorem, helper)), {theorem[0], helper[0]})
        for name in ("_private.Test.0.«law.with.dots».α₁", "«_private».Test.0.«match #2»"):
            self.assertIn(name, check((name, 1, []), theorem))
        for name in ("law.match_1", "Test._private.0.law", "_privateFake.Test.0.law",
                     "«_private.Test».law", "_private..law", "_private.Test.", "_private.«broken",
                     "_private.Test.0.1law", "_private.Test.0.bad name"):
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "private and have no source range"):
                check(theorem, helper, (name, 1, []))
        with self.assertRaisesRegex(ValueError, "private and have no source range"):
            check(theorem, (helper[0], 1, theorem[2]))
        with self.assertRaisesRegex(ValueError, "invalid proof membership"):
            check(theorem, (helper[0], True, []))
        for members in ((), (theorem,), (helper,)):
            with self.subTest(members=members), self.assertRaisesRegex(ValueError, "both theorem and proof helper"):
                check(*members)
        for change in (dict(commands=False), dict(omit=True), dict(link=True)):
            with self.subTest(change=change), self.assertRaises(ValueError):
                check(theorem, helper, **change)
        # Ordinary checked definitions can have a public source declaration.
        self.assertIn("publicDef", check(("publicDef", 1, theorem[2]), receipt="lean.proof.ReplayedModule"))

    def test_position(self):
        source = "αβ\r\ndef ℕx := 0\r\nend".encode()
        commands = command_spans(source, [("def", 5, 18), ("end", 19, 22)])
        spans = [[2, 0, 2, 11], [2, 4, 2, 6], [2, 4, 2, 6], [], [1, 0, 2, 1],
                 [2, 4, 3, 2], [2, 4, 2, 4], [2, 4, 2, 12], [3, 0, 3, 3]]
        members = [dict(name=str(i), range=s) for i, s in enumerate(spans)]
        self.assertEqual(command_bindings(source, commands, members),
                         {"0": 0, "1": 0, "2": 0, "8": 1})
        self.assertEqual([(c["startByte"], c["endByte"]) for c in commands], [(6, 19), (21, 24)])
        for invalid in (commands[::-1], commands * 2,
                        [dict(commands[0], endByte=18)], [dict(commands[1], normalizedStart=True)],
                        [dict(commands[0], normalizedEnd=20, endByte=22), commands[1]]):
            with self.assertRaises(ValueError):
                command_bindings(source, invalid, members)
        with self.assertRaisesRegex(ValueError, "Unicode scalar"):
            command_spans(source, [("partial", 5, 10)])
        with self.assertRaisesRegex(ValueError, "ambiguous compiler declaration"):
            command_bindings(source, commands, members + members[:1])

    def test_stored_command_ownership(self):
        # A header and a command separated by trivia. Only their token
        # extents own the corresponding parser roots.
        src = b"prelude\r\ninductive A | up\r\n"
        kinds = ["Lean.Parser.Module.module", "Lean.Parser.Module.header", "null",
                 "Lean.Parser.Module.prelude", "atom", "Lean.Parser.Command.declaration",
                 "leading trivia", "ident", "Lean.Parser.Command.eoi"]

        def branch(k, *children):
            return nat(4 * k + 1) + nat(len(children)) + b"".join(children)

        def leaf(k, data, form=0):
            return nat(4 * k + form) + nat(len(data)) + data

        def token(gap, text, k=4):
            return branch(6, leaf(0, gap, 2), leaf(k, text))

        original = branch(5, token(b"\r\n", b"inductive"), token(b" ", b"A", 7),
                          token(b" ", b"|"), token(b" ", b"up", 7))
        tree = (b"NSYN\x01" + string("lean") + string("leanprover/lean4:vtest") +
                nat(1) + nat(len(kinds)) + nat(0) + nat(len(src)) +
                branch(0, branch(1, branch(2), branch(2, branch(3, leaf(4, b"prelude"))), branch(2)),
                       branch(2, original, branch(8, token(b"\r\n", b"")))))
        commands = command_spans(src, [("prelude", 0, 7, [(False, 0, 7)]),
                                       (kinds[5], 8, 24, [(False, 8, 17), (True, 18, 19),
                                                          (False, 20, 21), (True, 22, 24)])])
        key = "lean.grammar.source:" + digest(src)
        step = dict(plugin="elaborator:lean-compiler-syntax", outputs=[dict(id=key, content="cid")])

        def owner(raw=tree, rows=commands, steps=(step,), blockers=()):
            file = dict(commands=rows, blockers=blockers)
            data = value(("lean.grammar.Syntax", 0, [kinds, raw]))
            return command_owner(src, file, steps, {key: "cid"}, lambda _: data, "test")

        self.assertEqual(owner(), (key, None))
        opaque = branch(5, token(b"\r\n", b"inductive A | up"))
        hidden = branch(5, token(b"\r\n", b""), token(b"inductive A | up", b""))
        for obj, problem in (owner(tree + b"\0"), owner(tree.replace(b"up", b"dn")),
                             owner(tree.replace(original, opaque)), owner(tree.replace(original, hidden)),
                             owner(tree.replace(leaf(7, b"up"), leaf(4, b"up"))),
                             owner(rows=commands[:1]), owner(rows=[commands[0], dict(commands[1], kind="x")]),
                             owner(rows=command_spans(src, [("prelude", 0, 7), (kinds[5], 8, 17)])),
                             owner(steps=[]), owner(steps=[step, step]),
                             owner(steps=[dict(step, plugin="other")]), owner(blockers=["lean/syntax/gap"])):
            self.assertIsNone(obj)
            self.assertTrue(problem)

        path = "Test.lean"
        step.update(id="step", content="reader", reads=[])
        entry = dict(path=path, steps=[step], source="src", sourceContent="git",
                     sha256=digest(src), level="syntax", writer=step["plugin"], exactWrite=True)
        report = dict(entries=[entry], files=1, leanVersion="test")
        source_row = dict(owner=path, kind="source", statement=f"Git source [0,{len(src)}) {digest(src)}",
                          reason="source proof")
        helper = ("lean.graph.Declaration", 1, ["helper", False, 0, 0, [], [], []])
        family = [("lean.graph.Declaration", 5, ["A", False, 1, -1, [2, 0, 2, 16], [], ["A.up"]]),
                  ("lean.graph.Declaration", 6, ["A.up", False, 2, -1, [], ["A"], ["A", "A.up"]]),
                  ("lean.graph.Declaration", 7, ["A.rec", False, 3, -1, [], ["A"], ["A"]])]
        roles = [("Roles", 0, ["A", [], ["A.up"], False]),
                 ("Roles", 0, ["A.up", [], ["A.up"], False]),
                 ("Roles", 0, ["A.rec", [], ["A"], False])]
        reverse = deepcopy(family)
        reverse[0][2][4] = []
        reverse[1][2][4] = [2, 14, 2, 16]
        # Only A lacks a direct range. A complete family receipt and a
        # common command for its members still cannot supply that range.
        sole = deepcopy(reverse)
        sole[2][2][4] = [2, 0, 2, 16]
        sha = digest(src)
        for raw, declarations, target, flag, covered in (
                (tree, [], key, True, 1), (tree, [helper], key, True, 0),
                (tree + b"\0", [], None, True, 0), (tree, [], key, False, 0),
                (tree, [], key, None, 0), (tree, family, key, None, 0), (tree, reverse, key, None, 0),
                (tree, sole, key, True, 0)):
            model = ("lean.graph.Module", 0, ["Test", [], declarations])
            module = ("lean.graph.SourceModule", 0, [path, sha, "test", model])
            graph_id = GRAPH + _data_hash(module)
            objects = {key: value(("lean.grammar.Syntax", 0, [kinds, raw])), graph_id: value(module)}
            if declarations in (family, reverse, sole):
                roles_key, table = role_table(graph_id, roles)
                objects[roles_key] = table
            proof_id = None
            if flag is not None:
                schema, rows = "lean.proof.ReplayedModule", []
                if declarations is sole:
                    schema = "lean.proof.CheckedFamilyModule"
                    rows = [("lean.proof.FamilyDeclaration", tag, [name, typ, [], []])
                            for tag, name, typ in [(6, "A", "Type"), (7, "A.up", "A"), (8, "A.rec", "A → A")]]
                proof = (schema, 0, [
                    "Test", "test", digest(src.replace(b"\r\n", b"\n")), False, [], rows,
                    ("lean.proof.KernelTerms", 0, [len(rows), b"{}\n" * len(rows)]), _data_hash(model), flag])
                proof_id = PROOF + _data_hash(proof)
                objects[proof_id] = value(proof)
                objects[SOURCE + sha + ":" + path] = value((
                    "lean.proof.Source", 0, [path, sha, proof_id, graph_id, digest(objects[graph_id])]))
            ids = {k: digest(v) for k, v in objects.items()}
            step["outputs"] = [dict(id=k, content=v) for k, v in ids.items()]
            ids.update(src="git", step="reader")
            get = objects.__getitem__
            file = dict(graph_rows(model), path=path, sha256=sha, receiptId=proof_id,
                        commands=commands, blockers=[])
            if declarations in (family, reverse, sole):
                file["catalogRolesSha256"] = catalog_roles_pin([("DependencyRoles", 0, [roles])])
            with TemporaryDirectory() as folder:
                # Capture retains references to compiler rows, command details and reader outputs.
                # Keep the replay inputs separate from every submitted mutation.
                items, summary = inventory(deepcopy(report), {path: src}, {path: deepcopy(file)},
                                           [], [source_row], ids, get)
                self.assertEqual(summary["evidence"]["reportedCommandCoverage"], int(bool(flag)))
                self.assertEqual(summary["evidence"]["reconciledCommandCoverage"], covered)
                _, _, bindings = _roles(report, {path: src}, items, ids, get)
                self.assertEqual([v for role, v in bindings.values() if role == "command"], [target] * 2)
                graph = Path(folder) / "obligations.jsonl"

                def verify(rows=items):
                    data = b"".join(encode(dict(key=k, **rows[k])) + b"\n" for k in sorted(rows))
                    graph.write_bytes(data)
                    doc = dict(summary, graphSha256=digest(data), policy=dict(observers={}),
                               importsSha256=digest(encode({path: file["imports"]})),
                               blockers=rank_blockers(rows, [path]),
                               paths={path: dict(open=len(rows), sourceProofs=[], agreements=[])})
                    _graph(graph, doc, ids, report, {path: src}, get, {path: file})

                def remove(kind, statement):
                    k = key_of(path, kind, statement)
                    del items[k]
                    items[root_key(path)]["deps"].remove(k)
                    summary["obligations"] -= 1
                    summary["obligationsByKind"][kind] -= 1
                    if not summary["obligationsByKind"][kind]:
                        del summary["obligationsByKind"][kind]

                verify()
                if declarations is reverse or declarations is sole:
                    self.assertEqual(summary["evidence"]["familyCommandOrigins"], 1)
                    parent = items[key_of(path, "source", "declaration A")]
                    ctor = items[key_of(path, "source", "declaration A.up")]["details"]
                    rec = items[key_of(path, "source", "declaration A.rec")]["details"]
                    self.assertNotIn("containingCommand", parent["details"])
                    self.assertIn(key_of(path, "source", "command origin A"), parent["deps"])
                    self.assertEqual(parent["details"]["commandOrigin"],
                                     dict(kind="family", constructors=["A.up"], roles=roles_key,
                                          command=ctor["containingCommand"],
                                          catalogRolesSha256=file["catalogRolesSha256"]))
                    if declarations is sole:
                        evidence = summary["evidence"]
                        self.assertEqual(evidence["withoutSourceRange"], 1)
                        self.assertEqual(evidence["unresolvedCommandOrigins"], 1)
                        self.assertEqual(evidence["declarationsInCommands"], 2)
                        self.assertEqual(parent["details"]["receipt"]["role"], 6)
                        self.assertEqual(rec["containingCommand"], ctor["containingCommand"])
                        self.assertEqual(items[key_of(path, "source", "complete command ownership")]["details"],
                                         dict(reportedByCompiler=True, syntaxBlocker=None, unresolvedMembers=1))
                        # Re-pin the graph and totals after crediting the inferred origin.
                        remove("source", "complete command ownership")
                        evidence["reconciledCommandCoverage"] = 1
                        with self.assertRaisesRegex(ValueError, "missing Lean command blocker"):
                            verify()
                        continue
                    self.assertEqual(summary["evidence"]["unknownCommandOrigins"], 1)
                    self.assertEqual(summary["evidence"]["unresolvedCommandOrigins"], 2)
                    self.assertEqual(summary["evidence"]["declarationsInCommands"], 1)
                    # Inferred provenance cannot anchor another spanless declaration.
                    self.assertEqual(rec["commandOrigin"], {"kind": "unknown"})
                    parent["details"]["commandOrigin"]["constructors"] = ["A.rec"]
                    with self.assertRaisesRegex(ValueError, "wrong Lean command origin"):
                        verify()
                elif declarations is family:
                    self.assertEqual(summary["evidence"]["familyCommandOrigins"], 2)
                    self.assertEqual(summary["evidence"]["unresolvedCommandOrigins"], 2)
                    self.assertEqual(summary["evidence"]["declarationsInCommands"], 1)
                    parent = items[key_of(path, "source", "declaration A")]["details"]
                    self.assertEqual(parent["commandOrigin"], {"kind": "range"})
                    for name in ("A.up", "A.rec"):
                        member = items[key_of(path, "source", "declaration " + name)]
                        self.assertNotIn("containingCommand", member["details"])
                        self.assertIsNone(member["details"]["receipt"])
                        self.assertIn(key_of(path, "source", "command origin " + name), member["deps"])
                        origin = member["details"]["commandOrigin"]
                        self.assertEqual(origin, dict(kind="family", parent="A", roles=roles_key,
                                                      command=parent["containingCommand"],
                                                      catalogRolesSha256=file["catalogRolesSha256"]))
                        changed = deepcopy(items)
                        row = key_of(path, "source", "declaration " + name)
                        changed[row]["deps"].remove(key_of(path, "source", "declaration A"))
                        with self.subTest(child=name), self.assertRaisesRegex(
                                ValueError, "Lean declaration dependencies"):
                            verify(changed)
                        changed = deepcopy(items)
                        changed[row]["details"]["commandOrigin"]["parent"] = "B"
                        with self.subTest(child=name), self.assertRaisesRegex(ValueError, "wrong Lean command origin"):
                            verify(changed)
                    for name in ("A.up", "A.rec"):
                        items[key_of(path, "source", "declaration " + name)]["details"]["commandOrigin"] = {
                            "kind": "unknown"}
                    summary["evidence"]["unknownCommandOrigins"] = summary["evidence"].pop("familyCommandOrigins")
                    with self.assertRaisesRegex(ValueError, "wrong Lean command origin"):
                        verify()
                elif not flag or target is None:
                    remove("source", "complete command ownership")
                    summary["evidence"].update(reportedCommandCoverage=1, reconciledCommandCoverage=1)
                    with self.assertRaisesRegex(ValueError, "missing Lean command blocker"):
                        verify()
                elif declarations:
                    changed = deepcopy(items)
                    details = changed[key_of(path, "source", "declaration helper")]["details"]
                    details["compiler"]["range"] = [2, 0, 2, 6]
                    self.assertEqual(file["declarations"][0]["range"], [])
                    with self.assertRaisesRegex(ValueError, "differ from compiler graph"):
                        verify(changed)
                    remove("source", "declaration helper")
                    remove("source", "command origin helper")
                    remove("allInputs", "behavior helper")
                    remove("source", "complete command ownership")
                    summary["evidence"]["reconciledCommandCoverage"] = 1
                    for counter in ("declarations", "withoutSourceRange", "unresolvedCommandOrigins",
                                    "unknownCommandOrigins"):
                        del summary["evidence"][counter]
                    with self.assertRaisesRegex(ValueError, "stored Lean member"):
                        verify()

    def test_replay_requires_complete_lean_dependencies(self):
        # A sibling defines the same name but is invisible to Main. Each
        # mutation re-pins the graph, roots, counts and blocker ranking.
        expected, sources, objects, entries = {}, {}, {}, []
        for module in ("Main", "Dep", "Sibling"):
            path = module + ".lean"
            caller = module == "Main"
            imports = ["Dep"] if caller else []
            src = b"import Dep\ndef f := g" if caller else b"def g := 0"
            sources[path] = src
            ranges = ([("import", 0, 10)] if caller else []) + [
                ("Lean.Parser.Command.declaration", 11 if caller else 0, len(src))]
            row = ("lean.graph.Declaration", 1, [
                "f" if caller else "g", False, 0, 0, [], ["Nat"], ["Nat", "g"] if caller else ["Nat"]])
            model = ("lean.graph.Module", 0, [module, imports, [row]])
            graph = ("lean.graph.SourceModule", 0, [path, digest(src), "test", model])
            key = GRAPH + _data_hash(graph)
            objects[key] = value(graph)
            step = dict(id="reader:" + path, plugin="elaborator:lean-compiler-syntax", reads=[],
                        outputs=[dict(id=key, content=digest(objects[key]))])
            objects[step["id"]] = b"step"
            objects[path] = src
            entries.append(dict(path=path, source=path, steps=[step], level="semantics", exactWrite=True))
            expected[path] = dict(graph_rows(model), path=path, sha256=digest(src), receiptId=None,
                                  commands=command_spans(src, ranges), blockers=[])
        ids = {k: digest(v) for k, v in objects.items()}
        report = dict(entries=entries, leanVersion="test")
        items, summary = inventory(report, sources, expected, [], [], ids, objects.__getitem__)
        with TemporaryDirectory() as folder:
            graph = Path(folder) / "obligations.jsonl"

            def verify(rows, independent=expected):
                raw = b"".join(encode(dict(key=k, **rows[k])) + b"\n" for k in sorted(rows))
                graph.write_bytes(raw)
                paths = {p: dict(open=sum(row["owner"] == p for row in rows.values()),
                                 sourceProofs=[], agreements=[]) for p in sources}
                doc = dict(summary, paths=paths, obligations=len(rows), graphSha256=digest(raw),
                           policy=dict(observers={}), blockers=rank_blockers(rows, paths),
                           obligationsByKind=dict(Counter(r["kind"] for r in rows.values())),
                           importsSha256=digest(encode({p: f["imports"] for p, f in expected.items()})))
                _graph(graph, doc, ids, report, sources, objects.__getitem__, independent)

            verify(items)
            with self.assertRaisesRegex(ValueError, "missing independent Lean inventory"):
                verify(items, None)
            main = "Main.lean"
            caller = key_of(main, "source", "declaration f")
            behavior = key_of(main, "allInputs", "behavior f")
            command = next(k for k, r in items.items() if r["owner"] == main and
                           r["statement"].startswith("source command "))
            external = key_of(main, "buildDependency", "resolve references f")
            for key, drop, replacement, message in (
                    (command, root_key("Dep.lean"), None, "command imports"),
                    (caller, key_of("Dep.lean", "source", "declaration g"),
                     key_of("Sibling.lean", "source", "declaration g"), "declaration dependencies"),
                    (behavior, key_of("Dep.lean", "allInputs", "behavior g"), None, "behavior dependencies"),
                    (behavior, caller, None, "behavior dependencies")):
                changed = deepcopy(items)
                changed[key]["deps"].remove(drop)
                if replacement:
                    changed[key]["deps"] = sorted(changed[key]["deps"] + [replacement])
                with self.subTest(key=key, drop=drop), self.assertRaisesRegex(ValueError, message):
                    verify(changed)
            for key, reason in ((behavior, "behavior dependencies"), (external, "Lean resolution")):
                changed = deepcopy(items)
                del changed[key]
                for row in changed.values():
                    if key in row["deps"]:
                        row["deps"].remove(key)
                with self.subTest(key=key), self.assertRaisesRegex(ValueError, reason):
                    verify(changed)

    def test_family_requires_exact_compiler_edges_and_a_direct_anchor(self):
        root = dict(name="A", kind=5, range=[1, 0, 1, 11], typeUses=[], uses=[],
                    bodyHash=-1, unsafe=False)
        child = dict(root, name="UnrelatedSpelling", kind=7, range=[], typeUses=["A"], uses=["A"])
        roles = [("Roles", 0, ["A", [], [], False]),
                 ("Roles", 0, ["UnrelatedSpelling", [], ["A"], False])]

        def origins(rows=roles, declarations=(root, child), link="graph", anchors=None,
                    plugin="elaborator:lean-compiler-syntax", pin=None):
            k, blob = role_table(link, rows)
            cid = digest(blob)
            step = dict(plugin=plugin, outputs=[dict(id=k, content=cid)])
            return family_origins(pin or _data_hash(rows), "graph", declarations,
                                  [dict(kind="Lean.Parser.Command.declaration")], ["command"],
                                  {"A": 0} if anchors is None else anchors, [step], {k: cid}, {k: blob}.get)

        self.assertEqual(origins()["UnrelatedSpelling"]["parent"], "A")
        self.assertFalse(origins(pin="stale"))
        self.assertFalse(origins(link="other"))
        self.assertFalse(origins(plugin="other"))
        self.assertFalse(origins(anchors={}))
        self.assertFalse(origins(rows=roles[:1]))
        self.assertFalse(origins(rows=roles + roles))
        for change in (dict(typeUses=[]), dict(range=[1, 10, 1, 999]), dict(unsafe=True), dict(kind=1)):
            self.assertFalse(origins(declarations=[root, dict(child, **change)]))
        mutual = [roles[0], ("Roles", 0, ["UnrelatedSpelling", [], ["A", "B"], False]),
                  ("Roles", 0, ["B", [], [], False])]
        self.assertFalse(origins(rows=mutual, declarations=[root, dict(child, uses=["A", "B"]),
                                                          dict(root, name="B")]))
        lookalike = [roles[0], ("Roles", 0, ["A.rec", ["A"], [], False])]
        self.assertFalse(origins(rows=lookalike, declarations=[root, dict(child, name="A.rec")]))

    def test_family_requires_consensus_across_all_direct_ranges(self):
        mutual = "Lean.Parser.Command.mutual"
        decl = "Lean.Parser.Command.declaration"

        def origins(declarations, rows, anchors, kinds):
            key, raw = role_table("graph", rows)
            cid = digest(raw)
            step = dict(plugin="elaborator:lean-compiler-syntax", outputs=[dict(id=key, content=cid)])
            return family_origins(_data_hash(rows), "graph", declarations, [dict(kind=k) for k in kinds],
                                  ["first", "second"], anchors, [step], {key: cid}, {key: raw}.get)

        a = dict(name="A", kind=5, range=[2, 2, 2, 13], unsafe=False, bodyHash=-1,
                 typeUses=[], uses=[])
        b = dict(a, name="B", range=[3, 2, 3, 13])
        r = dict(a, name="unrelated", kind=7, range=[], typeUses=["A", "B"], uses=["A", "B"])
        rows = [("Roles", 0, [n, [], [], False]) for n in ("A", "B")]
        rows.append(("Roles", 0, ["unrelated", [], ["B", "A"], False]))
        together = {"A": 0, "B": 0}
        result = origins([a, b, r], rows, together, [mutual])
        self.assertEqual(result["unrelated"]["parents"], ["B", "A"])
        self.assertEqual(result["unrelated"]["command"], "first")
        for anchors, kinds in (({"A": 0}, [mutual]), ({"A": 0, "B": 1}, [mutual, mutual]),
                               (together, [decl]), (together, ["import"])):
            self.assertFalse(origins([a, b, r], rows, anchors, kinds))
        self.assertFalse(origins([a, b, dict(r, typeUses=["A"])], rows, together, [mutual]))
        self.assertFalse(origins([a, dict(b, unsafe=True), r], rows, together, [mutual]))

        root = dict(a, name="T", range=[], uses=["left", "right"])
        ctors = [dict(a, name=n, kind=6, typeUses=["T"], uses=["T", n]) for n in root["uses"]]
        rows = [("Roles", 0, ["T", [], root["uses"], False])]
        rows.extend(("Roles", 0, [n, [], [n], False]) for n in root["uses"])
        for anchors in ({"left": 0}, {"left": 0, "right": 1}):
            self.assertFalse(origins([root, *ctors], rows, anchors, [decl, decl]))
        both = {"left": 0, "right": 0}
        self.assertEqual(origins([root, *ctors], rows, both, [decl])["T"]["constructors"], root["uses"])
        for change in (dict(range=[]), dict(unsafe=True), dict(bodyHash=0), dict(typeUses=[])):
            self.assertFalse(origins([root, ctors[0], dict(ctors[1], **change)], rows, both, [decl]))

    def test_parser_state_is_file_local(self):
        repo = Path(__file__).resolve().parents[1]
        lean = Path(os.environ["LEAN_SYSROOT"]) / "bin" / ("lean.exe" if os.name == "nt" else "lean")
        use = b"example : True := by\r\n  localStep\r\n"
        # This expansion would fail elaboration. Parsing must never invoke it.
        decl = '/-- Ω -/\r\nmacro "localStep" : tactic => doesNotExist\r\n'.encode()
        path = "Noema/Graph/Canon.lean"
        syntax = (b"import Lean\nset_option autoImplicit false\n"
                  b'syntax "announce" ident : command\nannounce foo\n'
                  b'elab "parseThis% " x:ident : term => doesNotExist\n'
                  b"@[inline] private def foo := parseThis% Nat\n"
                  b"attribute [simp] foo\n#check foo\n")
        mutual = "mutual\r\n  inductive Α\r\n  inductive Β\r\nend\r\n".encode()
        sources = {"First.lean": decl + use + b"def localStep := 0\n", "Next.lean": use,
                   "Mutual.lean": mutual,
                   "Tokens.lean": b"prelude\r\n#check Nat\r\n",
                   "Grammar.lean": syntax, "Scoped.lean": b'local syntax "item" : term\ndef x := item\n',
                   "Duplicate.lean": decl + decl + use, path: (repo / path).read_bytes()}
        # Provider order comes from the catalog, independent of Git path order.
        # Put consumers first in the source map and use nonstandard source roots.
        step = b"example : True := by moduleStep\n"
        sources.update({
            "Export.lean": b"import LeanExport.Basic\nexample : True := by trivial\n",
            "Use.lean": b"import Project.Reexport\nimport Project.Direct\n" + use,
            "Via.lean": b"import Project.Reexport\n" + use,
            "Gather.lean": b"import Project.Gather\nexample : True := by gather [h, h']\n",
            "Unrelated.lean": b"import Project.Other\n" + use,
            "Missing.lean": b"import Project.Missing\n" + use,
            "Stale.lean": b"import Project.Stale\n" + use,
            "ScopedAll.lean": b"module\nimport all Project.Hidden\n" + step,
            "Conflict.lean": b"import Project.First\nimport Project.Conflict\n" + use,
            "Partial.lean": b"import Project.Partial\n" + use,
            # Both intermediates see the direct import. Legacy consumers
            # traverse the full closure, module consumers only public edges.
            "Hidden.lean": b"module\nimport Project.Hidden\n" + step,
            "Exposed.lean": b"module\nimport Project.Exposed\n" + step,
            "Legacy.lean": b"import Project.Hidden\n" + step,
            "LegacyDiamond.lean": b"import Project.Hidden\nimport Project.Exposed\n" + step,
            "Mixed.lean": b"module\nimport Project.Hidden\nimport Project.Exposed\n" + step,
            "Promoted.lean": b"module\nimport Project.Promote\n" + step,
            "Invalid.lean": b"module\nimport Project.Other\n",
            "InvalidPublic.lean": b"module\npublic import Project.First\n" + use,
            "ScopedConsumer.lean": b"import Project.Scoped\n",
            "src/Direct.lean": b"import Project.First\n" + use,
            "src/Reexport.lean": b"import Project.Direct\n",
            "src/Other.lean": b"def name := 7\n",
            "src/Conflict.lean": decl,
            "src/Stale.lean": decl,
            "src/Partial.lean": decl + b'local syntax "obscure" : term\n',
            "src/Step.lean": (b'module\npublic import Lean\n'
                              b'macro "moduleStep" : tactic => `(tactic| exact True.intro)\n'),
            "src/Hidden.lean": b"module\nimport Project.Step\n" + step,
            "src/Exposed.lean": b"module\npublic import Project.Step\n" + step,
            # Already installed for local use, then reached again via a
            # public import. Installation must not suppress reexport.
            "src/Promote.lean": b"module\nimport Project.Step\npublic import Project.Exposed\n" + step,
            "src/Scoped.lean": b'module\nscoped syntax "moduleStep" : tactic\n',
            "src/Gather.lean": b'syntax "gather " "[" Lean.Parser.Tactic.simpLemma,* "]" : tactic\n',
            "Unsupported.lean": b'syntax "unknown " Lean.Parser.Tactic.untrusted,* : tactic\n',
            "src/Object.lean": b"def ordinary := 1\n",
        })
        owners = {"Noema.Graph.Object": "src/Object.lean", "Project.First": "First.lean"}
        owners.update(("Project." + n, "src/" + n + ".lean") for n in
                      ("Direct", "Reexport", "Other", "Conflict", "Partial", "Step", "Hidden",
                       "Exposed", "Promote", "Scoped", "Gather"))
        pin = (repo / "lean-toolchain").read_text().strip()
        entries = [("Entry", 0, [m, p, digest(sources[p].replace(b"\r\n", b"\n")), [], [], b""])
                   for m, p in owners.items()]
        entries.append(("Entry", 0, ["Project.Stale", "src/Stale.lean", digest(b"old"), [], [], b""]))
        raw = b"".join(_data_parts(("Catalog", 0, [pin, digest(b""), entries])))
        with TemporaryDirectory() as folder:
            catalog = Path(folder) / "lean.catalog"
            catalog.write_bytes(raw)
            _, indexed, providers = _catalog_rows(sources | {"lakefile.lean": b""}, catalog, digest(raw), pin)
        self.assertIn("Project.Stale", indexed)
        self.assertEqual(list(providers.items()), list(owners.items()))
        result = {p: dict(commands=[], blockers=[]) for p in sources}
        _commands(sources, lean, result, pin, providers)
        for p in ("src/Direct.lean", "src/Reexport.lean", "Use.lean", "Via.lean", "Gather.lean",
                  "src/Step.lean", "src/Hidden.lean", "src/Exposed.lean", "Exposed.lean",
                  "Legacy.lean", "LegacyDiamond.lean", "Mixed.lean", "src/Promote.lean", "Promoted.lean"):
            self.assertFalse(result[p]["blockers"], (p, result[p]))
        for p, why in (("Unrelated.lean", "unparsed command"), ("Hidden.lean", "unparsed command"),
                       ("Missing.lean", "missing or incomplete grammar provider"),
                       ("Stale.lean", "missing or incomplete grammar provider"),
                       ("ScopedAll.lean", "unsupported private grammar import"),
                       ("Invalid.lean", "module cannot import non-module Project.Other"),
                       ("InvalidPublic.lean", "module cannot import non-module Project.First"),
                       ("src/Scoped.lean", "unsupported grammar"),
                       ("ScopedConsumer.lean", "missing or incomplete grammar provider"),
                       ("Conflict.lean", "conflicting imported grammar"),
                       ("Partial.lean", "missing or incomplete grammar provider"),
                       ("Unsupported.lean", "unsupported grammar")):
            self.assertTrue(any(why in problem for problem in result[p]["blockers"]), (p, result[p]))
        for p in ("First.lean", "Grammar.lean", "Mutual.lean", "Export.lean", path):
            self.assertFalse(result[p]["blockers"], result[p])
        group, = result["Mutual.lean"]["commands"]
        self.assertEqual(group["kind"], "Lean.Parser.Command.mutual")
        self.assertEqual(mutual[group["startByte"]:group["endByte"]], mutual.rstrip())
        self.assertEqual(command_bindings(mutual, [group], [
            dict(name=n, range=[line, 2, line, 13]) for line, n in enumerate(("Α", "Β"), 2)]),
            {"Α": 0, "Β": 0})
        first, last, _ = result["First.lean"]["commands"]
        self.assertEqual(last["startByte"], len(decl))
        self.assertEqual(last["normalizedStart"], len(decl.replace(b"\r\n", b"\n")))
        self.assertEqual(first["startByte"], 0)
        self.assertTrue(result["Next.lean"]["blockers"])
        self.assertEqual(result["Tokens.lean"]["commands"][1]["tokensSha256"],
                         digest(encode([[False, 9, 15], [True, 16, 19]])))
        roots = result["Grammar.lean"]["commands"]
        self.assertEqual([syntax[c["startByte"]:c["endByte"]] for c in roots], syntax.splitlines())
        for path in ("Scoped.lean", "Duplicate.lean"):
            self.assertIn("unsupported grammar", result[path]["blockers"][0])


if __name__ == "__main__":
    unittest.main()
