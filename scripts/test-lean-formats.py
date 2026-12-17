"""Negative controls for the record format observer. Run on the built stack."""
from copy import deepcopy
from pathlib import Path
import runpy
import subprocess
import unittest

fmt = runpy.run_path(str(Path(__file__).with_name("prove-lean-formats.py")))


class RecordFormat(unittest.TestCase):
    def setUp(self):
        self.task = t = dict(id="row", name="Probe.instReprRow.repr", dictionary="Probe.instReprRow",
                             module="Probe", path="Probe.lean", sha256="d" * 64,
                             domain=dict(record="Probe.Row", fields=["String", "String"]),
                             fields=["first", "last"], inputs=[[["α", "β"], 0]])
        self.batch = dict(tasks=[t])
        self.prefix = "lean.eval." + t["sha256"] + ".Probe.Row."
        self.objects = {self.prefix + f: {"defn": {"body": {"fn": {
            "body": {"case": [{"var": 0}, [{"var": 1-i}]]}}}}} for i, f in enumerate(t["fields"])}
        self.results = {"r0f0": ["α"], "r0f1": ["β"]}

    def report(self, key, uses):
        t = self.task
        row = dict(name=t[key], type="unused", axioms=[], proofAuxiliary=False, dataAuxiliary=False,
                   derivedOperation=True, executableAgreement=False, dataProjection="", logicalPredicate=False)
        graph = dict(module=t["module"], name=t[key], kind="definition", unsafe=False,
                     typeHash="1", bodyHash="2", uses=uses)
        receipt = dict(module=t["module"], compiler="4.36.0", sourceLF=t["sha256"], matches=[],
                       definitions=[row], logicalDeclarations=[], dataDeclarations=[])
        return dict(sources=[{k: t[k] for k in ("module", "path", "sha256")}],
                    matches=[graph], checkedDefinitions=[], proofs=[], compiler="4.36.0", kernelBodies=[receipt])

    def test_require_regeneration_and_both_edges(self):
        t = self.task
        for key, uses in [("dictionary", [t["name"]]), ("name", ["Probe.Row.first", "Probe.Row.last"])]:
            report = self.report(key, uses)
            fmt["declaration"](t, key, report, t["sha256"])
            for changed in (self.report(key, uses[:-1]), self.report(key, uses + [uses[0]])):
                with self.assertRaises(ValueError):
                    fmt["declaration"](t, key, changed, t["sha256"])
            report["kernelBodies"][0]["definitions"][0]["derivedOperation"] = False
            with self.assertRaises(ValueError):
                fmt["declaration"](t, key, report, t["sha256"])

    def test_repeated_carrier_and_changed_arm(self):
        layouts = fmt["layouts"](self.batch, self.objects, self.results)
        self.assertEqual(layouts, {"row": [[["first", 9, "α"], ["last", 8, "β"]]]})
        swapped = deepcopy(self.objects)
        swapped[self.prefix + "first"]["defn"]["body"]["fn"]["body"]["case"][1][0]["var"] = 0
        with self.assertRaises(ValueError):
            fmt["layouts"](self.batch, swapped, self.results)

    def test_mixed_module_needs_executable_field_with_matching_signature(self):
        field = fmt["projections"](self.batch)["tasks"][0]
        report = self.report("name", ["Probe.Row", "String"])
        report["matches"][0]["name"] = field["name"]
        receipt = report["kernelBodies"][0]
        receipt["commandsCovered"] = False
        receipt["definitions"][0].update(name=field["name"], derivedOperation=False, executableAgreement=True)
        report["checkedDefinitions"] = [dict(module="Probe", name=field["name"], id=self.prefix + "first",
            agreement="structuralKernelDefEq", domains=[{"adt": [self.prefix[:-1], []]}], returns="str")]
        check = fmt["projection_claim"]
        self.assertEqual(check(field, report, field["sha256"])["role"], "definition")
        for k, v in (("returns", "int"), ("domains", []), ("agreement", "closedKernelDefEq")):
            changed = deepcopy(report)
            changed["checkedDefinitions"][0][k] = v
            with self.assertRaises(ValueError):
                check(field, changed, field["sha256"])
        receipt["definitions"][0]["executableAgreement"] = False
        with self.assertRaises(ValueError):
            check(field, report, field["sha256"])

    def test_exact_format_distinguishes_indent_order_and_line(self):
        types = ["String", "String", "Nat", "Int", "Bool", "UInt8"]
        labels = ["first", "last", "count", "delta", "flag", "byte"]
        fields = "\n".join(f"  {f} : {ty}" for f, ty in zip(labels, types))
        recipe = [(f, len(f) + 4, "x." + f) for f in labels]
        document = fmt["document"](types, recipe)
        controls = [document.replace("nest 9 ", "nest 8 ", 1),
                    document.replace("x.first", "x.last", 1),
                    document.replace("Std.Format.line", 'Std.Format.text " "', 1)]
        source = f"""structure FreshFormat where
{fields}
  deriving Repr
example (x : FreshFormat) (p : Nat) :
    @Repr.reprPrec FreshFormat instReprFreshFormat x p = {document} := rfl
example (x : FreshFormat) (p : Nat) : True := by
"""
        for wrong in controls:
            self.assertNotEqual(wrong, document)
            source += f"""  fail_if_success
    have : instReprFreshFormat.repr x p = ({wrong}) := rfl
"""
        source += "  trivial\n"
        subprocess.run(["lean", "-DwarningAsError=true", "--stdin"], input=source.encode(),
                       cwd=fmt["base"].REPO, check=True)


if __name__ == "__main__":
    unittest.main()
