"""Focused controls for the complete Nat owner boundary, without a compiler launch."""
from pathlib import Path
import runpy
from tempfile import TemporaryDirectory
from unittest import TestCase, main
from unittest.mock import patch

from inventory_lean import command_spans
from inventory_audit import encode
from inventory_evidence import key_of, declaration_id
from inventory_receipts import CALL, GRAPH, PROOF, SOURCE, _data_hash, _data_parts
from inventory_store import digest, string
import lean_module_owner as owner


def fixture(*, definition="def", extra_use=None, covered=True, span=True, assumptions=(),
            redundant=False, effect=False, carrier="Nat", linked=True, imported=False, swapped=False):
    path, module = "Example.lean", "Example"
    lines = ["namespace N", definition + " one (x : Nat) := x", "def two (x y : Nat) := one x", "end N"]
    source = ("\n".join(lines) + "\n").encode()
    sha = digest(source)
    kinds = ["namespace", "declaration", "declaration", "end"]
    starts = [source.index(line.encode()) for line in lines]
    commands = command_spans(source, [("Lean.Parser.Command." + k, i, i + len(line))
                                      for k, i, line in zip(kinds, starts, lines)])
    objects, declarations, rows, tasks = {}, [], [], []

    def add(prefix, node):
        key = prefix + _data_hash(node)
        objects[key] = b"\x0e\x07" + string(node[0]) + b"\0" + b"".join(_data_parts(node))
        return key

    prefix = "lean.eval." + sha + "."
    for i, name in enumerate(("N.one", "N.two"), 1):
        tasks.append(dict(path=path, module=module, sha256=sha, name=name,
                          domain="Nat" if i == 1 else ["Nat", "Nat"], result="Nat"))
        uses = ["Nat"] + (["N.one"] if i == 2 else []) + ([extra_use] if extra_use else [])
        line = 3 - i if swapped else i
        location = [line + 1, 0, line + 1, len(lines[line])] if span else []
        declarations.append(("lean.graph.Declaration", 1, [name, False, 1, 2, location, ["Nat"], uses]))
        key = prefix + name
        arrow = b"\x06\0" + (b"\x01" + string("write") if effect else b"\0")
        body = (b"\x02\0\0\0\0\0" if i == 1 else
                b"\x02\0\0\x06\0\0\0\x02\0\0\0\x03\x05" + string(prefix + "N.one") + b"\0\0\x02")
        objects[key] = b"\x02\0" + arrow * i + b"\0" + body
        table = add(CALL, ("lean.checked.ScalarBody", 0, [name, key, [carrier] * (i + 1), digest(objects[key])]))
        keys = [table, key] + ([prefix + "N.one"] if i == 2 and linked else [])
        links = [("lean.proof.ProgramMember", 0, [k, digest(objects[k])]) for k in keys]
        rows.append(("lean.proof.CheckedDeclaration", 1, [name, " -> ".join(["Nat"] * (i + 1)),
                                                         list(assumptions), links]))
    model = ("lean.graph.Module", 0, [module, ["Init", "Init"], declarations])
    graph = add(GRAPH, ("lean.graph.SourceModule", 0, [path, sha, "test", model]))
    terms = ("lean.proof.KernelTerms", 0, [2, b"term\nterm\n"])
    proof = add(PROOF, ("lean.proof.ReplayedModule", 0, [module, "test", sha, False, owner._INIT,
                                                        rows, terms, _data_hash(model), covered]))
    value = ("lean.proof.Source", 0, [path, sha, proof, graph, digest(objects[graph])])
    objects[SOURCE + sha + ":" + path] = b"\x0e\x07" + string(value[0]) + b"\0" + b"".join(_data_parts(value))
    if redundant:
        objects[prefix + "orphan"] = objects[prefix + "N.one"]
    ids = {k: digest(v) for k, v in objects.items()}
    writer = "elaborator:lean-compiler-syntax"
    step = dict(plugin=writer, outputs=[dict(id=k, content=v) for k, v in ids.items()])
    entry = dict(path=path, mode="100644", sha256=sha, exactWrite=True, level="meaning", writer=writer, steps=[step])
    report = dict(commit="commit", root="root", leanVersion="test", entries=[entry])
    batch = dict(commit="commit", root="root", tasks=tasks)
    sources = {path: source, "lean-toolchain": b"leanprover/lean4:vtest\n"}

    def parse(_, lean, result, pin):
        result[path].update(commands=commands, imports=["Init", "Init"] + (["Extra"] if imported else []))

    def check(tree=("tree", None)):
        with patch.object(owner, "_commands", parse), patch.object(owner, "command_owner", return_value=tree):
            return owner.require_complete(batch, report, sources, ids, objects.__getitem__, None)

    return tasks, check


class CompleteOwner(TestCase):
    def test_all_behavior_rows_and_compiler_graph_must_match(self):
        tr = runpy.run_path(str(Path(__file__).with_name("prove-lean-translations.py")))
        task = fixture()[0][0]
        path, name = task["path"], task["name"]
        task["id"] = "a"
        target = tr["base"].eval_prefix(task) + name
        compiler = dict(name=name, bodyHash=12)
        member = declaration_id(path, name)
        key = key_of(path, "allInputs", "behavior " + name)
        fields = dict(owner=path, objectId="graph", content="g")
        dec = dict(fields, kind="source", key=member, statement="declaration " + name,
                   details=dict(compiler=compiler))
        behavior = dict(fields, kind="allInputs", key=key, statement="behavior " + name, deps=[member])
        with TemporaryDirectory() as tmp:
            folder = Path(tmp)

            def verify(rows, graph="graph", decl=compiler):
                data = b"".join(encode(row) + b"\n" for row in rows)
                (folder / "obligations.jsonl").write_bytes(data)
                doc = dict(graphSha256=digest(data), paths={path: dict(agreements=[name])},
                           obligationsByKind=dict(allInputs=sum(r["kind"] == "allInputs" for r in rows)))
                return tr["inventory_targets"](dict(tasks=[task]), folder / "report.json", "pin", doc,
                                               {"graph": "g", target: "e"}, complete_owner=(path, graph, [decl]))

            rows = [dec, behavior]
            self.assertEqual(verify(rows)["naturalBindings"][0]["key"], key)
            with self.assertRaises(ValueError):
                verify(rows, graph="other")
            with self.assertRaises(ValueError):
                verify(rows, decl=dict(compiler, bodyHash=13))
            with self.assertRaises(ValueError):
                verify(rows + [dict(behavior, key="extra", statement="behavior N.hidden")])

    def test_coverage(self):
        tasks, check = fixture()
        tasks.reverse()
        self.assertEqual(check(), "Example.lean")
        with self.assertRaisesRegex(ValueError, "syntax gap"):
            check((None, "syntax gap"))
        original = tasks.copy()
        for rows in ([], original[:1], original + original[:1],
                     [original[0], dict(original[1], path="Other.lean")],
                     [dict(original[0], domain="Nat"), original[1]]):
            tasks[:] = rows
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                check()

    def test_incomplete_or_unsupported_owner(self):
        for change in (dict(definition="unsafe def"), dict(definition="abbrev"), dict(span=False),
                       dict(extra_use="IO.println"), dict(extra_use="N.two"), dict(covered=False),
                       dict(assumptions=["propext"]), dict(redundant=True), dict(effect=True),
                       dict(carrier="Int"), dict(linked=False), dict(imported=True), dict(swapped=True)):
            _, check = fixture(**change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                check()


if __name__ == "__main__":
    main()
