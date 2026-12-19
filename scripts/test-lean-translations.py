"""Exercise proof search and live extraction.

Build noemacli, Noema, LeanElab.MutualExtract and LeanElab.QuoteProgram first.
"""
from copy import deepcopy
from importlib.util import module_from_spec, spec_from_file_location
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

spec = spec_from_file_location("translations", Path(__file__).with_name("prove-lean-translations.py"))
tr = module_from_spec(spec)
spec.loader.exec_module(tr)


def add_family_metadata(declarations, rows):
    """Supply the ordinary data family required by the family receipt schema."""
    for name, kind, role in (("Probe.Flag", 5, 6), ("Probe.Flag.on", 6, 7), ("Probe.Flag.rec", 7, 8)):
        declarations.append(("lean.graph.Declaration", kind, [name, False, 1, -1, [], [], []]))
        rows.append(("lean.proof.FamilyDeclaration", role, [name, "Type", [], []]))


def export_metadata(size):
    # Only the framing is checked by this fixture. Lean verifies the export itself.
    return "lean.proof.KernelTerms", 0, [size, b"term\n" * size]


def kernel(batch, records, extraction=False, extra=b"", imports=b"", *, compiler_operands=False):
    source, names = tr.generate(batch, records, extraction, compiler_operands=compiler_operands)
    source = imports + source
    source = source.replace(b"open Noema Noema.Ingest", b"""
def Probe.polynomial (x : Nat) := x * x + 1
def Probe.restricted (x : Int) := x.toNat * x.toNat + 1
def Probe.bump (x : Nat) := x + 2
namespace Probe
structure Item where
  label : String
  number : Nat
  deriving Inhabited, BEq, DecidableEq
structure Flags where
  a : Bool
  b : Bool
  deriving Inhabited
structure Log where
  rows : List (List String)
  limit : Option Nat
  deriving Inhabited
structure ByteItem where
  label : String
  byte : UInt8
  deriving BEq
abbrev always : BEq Item := BEq.mk (fun _ _ => true)
end Probe
structure Probe.Frame where
  offset : Nat
  tag : UInt8
  size : Nat
structure Probe.Index where
  label : String
  active : Bool
  delta : Int
  frame : Probe.Frame
structure Probe.Archive where
  head : Probe.Index
  last : Probe.Index
  closed : Bool
abbrev Probe.Label := String
structure Probe.Packet (A B : Type) where
  label : Probe.Label
  payload : B
  previous : A
  spare : B
def Probe.nested (x : Nat) := let y := Probe.bump x; Probe.bump y + x
def Probe.repeated (_x : Nat) := Probe.bump 1 + Probe.bump 2
def Probe.compound (x : Nat) := Probe.bump (x + 1)
def Probe.total : List Nat -> Nat
  | [] => 0
  | n :: rest => n + total rest
open Noema Noema.Ingest""") + extra
    env = dict(os.environ, LEAN_PATH=str(tr.base.REPO / ".lake/build/lib/lean"))
    p = subprocess.run(["lean", "-t0", "-DwarningAsError=true", "--stdin"],
                       env=env, input=source, capture_output=True)
    if p.returncode:
        detail = (p.stdout + p.stderr).decode("utf8", "replace")
        # Earlier layouts can emit a long axiom audit before a later layout fails.
        raise ValueError(detail[max(0, detail.find("error:") - 50):][:1000])
    tr.audit(p.stdout.decode().splitlines(), names)
    return source


class DerivedExtraction(unittest.TestCase):
    def setUp(self):
        sha = "d" * 64
        self.prefix = "lean.eval." + sha + "."
        record = dict(record="Probe.Item", fields=["String", "Nat"])
        tid = self.prefix + record["record"]
        ctor = dict(name="Probe.Item.mk", fields=["str", "int"])
        dom = {"adt": [tid, []]}
        inner = {"arrow": [dom, [], "bool"]}
        test = {"prim": ["str.eq", [{"var": 3}, {"var": 1}]]}
        tail = {"prim": ["int.eq", [{"var": 2}, {"var": 0}]]}
        self.comparison = {"if": [test, tail, {"lit": {"bool": False}}]}
        case = {"case": [{"var": 2}, [{"case": [{"var": 2}, [self.comparison]]}]]}
        fn = dict(dom=dom, eff=[], cod="bool", body=case)
        outer = dict(dom=dom, eff=[], cod=inner, body={"fn": fn})
        method = "Probe.instBEqItem.beq"
        constant = "Probe.instInhabitedItem.default"
        self.literal = {"int": 0}
        con = dict(type=tid, targs=[], ctor=0, args=[{"lit": {"str": ""}}, {"lit": self.literal}])
        self.records = {
            tid: {"type": dict(arity=0, ctors=[ctor])},
            self.prefix + constant: {"defn": dict(params=0, ty=dom, body={"con": con})},
            self.prefix + method: {"defn": dict(params=0, ty={"arrow": [dom, [], inner]}, body={"fn": outer})},
        }
        self.batch = dict(tasks=[
            dict(id="zero", module="Init", name=constant, sha256=sha, domain=[], result=record),
            dict(id="eq", module="Init", name=method, sha256=sha, domain=[record, record],
                 dictionary="Probe.instBEqItem", result="Bool")])

    def test_link_closed_record_and_equality(self):
        proof = kernel(self.batch, self.records, True)
        self.assertEqual(proof.count(b"theorem linked"), 2)
        self.assertIn(b"theorem dictionaryProjection", proof)

    def test_decision_program_and_operand_order(self):
        task = self.batch["tasks"][1]
        del task["dictionary"]
        task.update(name="Probe.instDecidableEqItem", observation="Decidable.decide")
        entry = self.prefix + task["name"] + ".decEq._decision"
        self.records[entry] = self.records.pop(self.prefix + "Probe.instBEqItem.beq")
        proof = kernel(dict(tasks=[task]), self.records, True)
        self.assertIn(b"theorem decisionMethod", proof)
        self.assertIn(b"LeanElab.Decision.declarations", proof)
        self.comparison["if"][1]["prim"][1][1] = {"var": 2}
        with self.assertRaises(ValueError):
            kernel(dict(tasks=[task]), self.records, True)

    def test_changed_constant(self):
        self.literal["int"] = 1
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(self.batch, self.records, True)

    def test_wrong_operand(self):
        self.comparison["if"][1]["prim"][1][1] = {"var": 2}
        with self.assertRaises(ValueError):
            kernel(self.batch, self.records, True)

    def test_closed_fields_share_one_checked_literal_definition(self):
        ty = "Probe.Flags"
        name = "Probe.instInhabitedFlags.default"
        key = self.prefix + ty
        dep = self.prefix + "instInhabitedBool.default"
        task = dict(self.batch["tasks"][0], name=name, result=dict(record=ty, fields=["Bool", "Bool"]))
        ctor = dict(name=ty + ".mk", fields=["bool", "bool"])
        con = dict(type=key, targs=[], ctor=0, args=[{"ref": [dep, []]}] * 2)
        literal = {"bool": False}
        objects = {
            key: {"type": dict(arity=0, ctors=[ctor])},
            dep: {"defn": dict(params=0, ty="bool", body={"lit": literal})},
            self.prefix + name: {"defn": dict(params=0, ty={"adt": [key, []]}, body={"con": con})},
        }
        kernel(dict(tasks=[task]), objects, True)
        literal["bool"] = True
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(dict(tasks=[task]), objects, True)
        del objects[dep]
        with self.assertRaises((KeyError, ValueError)):
            tr.generate(dict(tasks=[task]), objects, True)

    def test_byte_comparison_is_width_specific(self):
        task = deepcopy(self.batch["tasks"][1])
        task.update(name="Probe.instBEqByteItem.beq", dictionary="Probe.instBEqByteItem")
        record = dict(record="Probe.ByteItem", fields=["String", "UInt8"])
        task["domain"] = [record, record]
        new = self.prefix + "Probe.ByteItem"
        byte_type = dict(arity=0, ctors=[dict(name="Probe.ByteItem.mk", fields=["str", "u8"])])
        decl = deepcopy(self.records[self.prefix + "Probe.instBEqItem.beq"]["defn"])
        dom = {"adt": [new, []]}
        inner = {"arrow": [dom, [], "bool"]}
        decl["ty"] = {"arrow": [dom, [], inner]}
        fn = decl["body"]["fn"]
        fn.update(dom=dom, cod=inner)
        second = fn["body"]["fn"]
        second["dom"] = dom
        comparison = second["body"]["case"][1][0]["case"][1][0]["if"][1]["prim"]
        comparison[0] = {"iCmp": ["eq", "u8"]}
        objects = {new: {"type": byte_type}, self.prefix + task["name"]: {"defn": decl}}
        kernel(dict(tasks=[task]), objects, True)
        comparison[0]["iCmp"][1] = "u16"
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(dict(tasks=[task]), objects, True)

    def test_wrong_dictionary(self):
        self.batch["tasks"][1]["dictionary"] = "Probe.always"
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(self.batch, self.records, True)

    def test_closed_containers_check_empty_and_nonempty_constructors(self):
        name = "Probe.instInhabitedLog.default"
        record = dict(record="Probe.Log", fields=[{"list": {"list": "String"}}, {"option": "Nat"}])
        batch = dict(tasks=[dict(self.batch["tasks"][0], name=name, result=record)])
        key, ls, opt = (self.prefix + ty for ty in ("Probe.Log", "List", "Option"))
        a = {"tvar": 0}
        cons = dict(name="List.cons", fields=[a, {"adt": [ls, [a]]}])
        some = dict(name="Option.some", fields=[a])
        rows = {"adt": [ls, [{"adt": [ls, ["str"]]}]]}
        limit = {"adt": [opt, ["int"]]}
        ctor = dict(name="Probe.Log.mk", fields=[rows, limit])
        args = [{"con": dict(type=ty, targs=params, ctor=0, args=[])}
                for ty, params in (rows["adt"], limit["adt"])]
        body = {"con": dict(type=key, targs=[], ctor=0, args=args)}
        objects = {
            ls: {"type": dict(arity=1, ctors=[dict(name="List.nil", fields=[]), cons])},
            opt: {"type": dict(arity=1, ctors=[dict(name="Option.none", fields=[]), some])},
            key: {"type": dict(arity=0, ctors=[ctor])},
            self.prefix + name: {"defn": dict(params=0, ty={"adt": [key, []]}, body=body)},
        }
        proof = kernel(batch, objects, True)
        self.assertEqual(proof.count(b"theorem faithful"), 3)
        self.assertIn(b"theorem linked", proof)
        # An empty value cannot witness the recursive tail type of List.cons.
        cons["fields"][1] = a
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(batch, objects, True)
        cons["fields"][1] = {"adt": [ls, [a]]}
        # Nat and Int both lower to int, so the source signature must distinguish them.
        record["fields"][1] = {"option": "Int"}
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(batch, objects, True)
        record["fields"][1] = {"option": "Nat"}
        args[1]["con"]["ctor"] = 1
        with self.assertRaisesRegex(ValueError, "empty List or Option"):
            tr.generate(batch, objects, True)


class RecordExtraction(unittest.TestCase):
    def setUp(self):
        sha = "d" * 64
        self.tid = "lean.eval." + sha + ".Probe.Frame"
        domain = dict(record="Probe.Frame", fields=["Nat", "UInt8", "Nat"])
        self.batch = dict(tasks=[])
        self.ctor = dict(name="Probe.Frame.mk", fields=["int", "u8", "int"])
        self.records = {self.tid: {"type": dict(arity=0, ctors=[self.ctor])}}
        dom = {"adt": [self.tid, []]}
        for i, (field, ty) in enumerate(zip(["offset", "tag", "size"], self.ctor["fields"])):
            self.batch["tasks"].append(dict(id=field, module="Init", name="Probe.Frame." + field,
                                            sha256=sha, domain=domain, result=domain["fields"][i]))
            fn = dict(dom=dom, eff=[], cod=ty, body={"case": [{"var": 0}, [{"var": 2-i}]]})
            self.records[self.tid + "." + field] = {
                "defn": dict(params=0, ty={"arrow": [dom, [], ty]}, body={"fn": fn})}

    def test_share_layout_and_compose(self):
        proof = kernel(self.batch, self.records, True)
        self.assertEqual(proof.count(b"theorem faithful"), 1)
        self.assertEqual(proof.count(b"theorem nested"), 3)
        self.assertEqual(proof.count(b"theorem linked"), 3)

    def test_reject_wrong_position_and_stale_layout(self):
        self.batch["tasks"] = self.batch["tasks"][:1]
        bad = deepcopy(self.records)
        bad[self.tid + ".offset"]["defn"]["body"]["fn"]["body"]["case"][1][0]["var"] = 0
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(self.batch, bad, True)
        for key, value in [("name", "Probe.Frame.other"), ("fields", ["int", "int", "u8"])]:
            bad = deepcopy(self.records)
            bad[self.tid]["type"]["ctors"][0][key] = value
            with self.assertRaisesRegex(ValueError, "error:"):
                kernel(self.batch, bad, True)
        del self.records[self.tid]
        with self.assertRaises(KeyError):
            tr.generate(self.batch, self.records, True)

    def nested_archive(self):
        sha = self.batch["tasks"][0]["sha256"]
        frame = self.batch["tasks"][0]["domain"]
        index = dict(record="Probe.Index", fields=["String", "Bool", "Int", frame])
        archive = dict(record="Probe.Archive", fields=[index, index, "Bool"])
        prefix = "lean.eval." + sha + "."
        self.batch["tasks"] = []
        for domain, types, projections in [
                (archive, [{"adt": [prefix + "Probe.Index", []]}] * 2 + ["bool"], [(2, "closed"), (0, "head")]),
                (index, ["str", "bool", "int", {"adt": [self.tid, []]}], [(0, "label"), (2, "delta")])]:
            name = domain["record"]
            dom = {"adt": [prefix + name, []]}
            ctor = dict(name=name + ".mk", fields=types)
            self.records[prefix + name] = {"type": dict(arity=0, ctors=[ctor])}
            for i, field in projections:
                proj = name + "." + field
                self.batch["tasks"].append(dict(id=field, module="Init", name=proj, sha256=sha,
                                                domain=domain, result=domain["fields"][i]))
                arm = {"var": len(types) - 1 - i}
                fn = dict(dom=dom, eff=[], cod=types[i], body={"case": [{"var": 0}, [arm]]})
                self.records[prefix + proj] = {
                    "defn": dict(params=0, ty={"arrow": [dom, [], types[i]]}, body={"fn": fn})}

    def test_nested_values_and_calls(self):
        self.nested_archive()
        # The parent and child projections must really compose in one stored program.
        proof = kernel(self.batch, self.records, True, b"""
example (P : Program) (h : Layout_2.Links P)
    (head : P.def? Certificate_head.key = some Certificate_head.decl)
    (label : P.def? Certificate_label.key = some Certificate_label.decl) (x : Probe.Archive) :
    Ev P [Layout_2.pack x]
      (.app (.ref Certificate_label.key []) (.app (.ref Certificate_head.key []) (.var 0)))
      (.lit (.str x.head.label)) :=
  Certificate_label.nested P h.hLayout_1 label _ _ x.head
    (Certificate_head.nested P h head _ _ x (ev_var rfl))
""")
        self.assertEqual(proof.count(b"theorem faithful"), 3)
        self.assertEqual(proof.count(b"theorem storedValues"), 4)

    def test_unobserved_child_is_checked(self):
        self.nested_archive()
        # Only project the outer Boolean. No call observes the index or frame.
        self.batch["tasks"] = self.batch["tasks"][:1]
        bad = deepcopy(self.records)
        bad[self.tid]["type"]["ctors"][0]["fields"][1] = "int"
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(self.batch, bad, True)
        del bad[self.tid]
        with self.assertRaises(KeyError):
            tr.generate(self.batch, bad, True)
        # The machine uses int for both Nat and Int. Only the source type rules this out.
        self.batch["tasks"][0]["domain"]["fields"][0]["fields"][2] = "Nat"
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(self.batch, self.records, True)

    def test_inconsistent_shared_layout(self):
        self.nested_archive()
        other = deepcopy(self.batch["tasks"][2])
        other["domain"]["fields"][2] = "Nat"
        with self.assertRaisesRegex(ValueError, "conflicting record layouts"):
            tr.generate(dict(tasks=[self.batch["tasks"][0], other]), self.records, True)

    def test_parameter_order_and_source_instances(self):
        sha = "e" * 64
        record = "Probe.Packet"
        name = record + ".payload"
        tid = "lean.eval." + sha + "." + record
        first, second = {"tvar": 0}, {"tvar": 1}
        dom = {"adt": [tid, [first, second]]}
        ctor = dict(name=record + ".mk", fields=["str", second, first, second])
        fn = dict(dom=dom, eff=[], cod=second, body={"case": [{"var": 0}, [{"var": 2}]]})
        records = {
            tid: {"type": dict(arity=2, ctors=[ctor])},
            tid + ".payload": {"defn": dict(params=2, ty={"arrow": [dom, [], second]}, body={"fn": fn})}}
        batch = dict(tasks=[])
        for i, (a, b) in enumerate([("Int", "Nat"), ("Nat", "Int"), ("Bool", "UInt8")]):
            domain = dict(record=record, args=[a, b], fields=["String", b, a, b])
            batch["tasks"].append(dict(id=f"instance{i}", module="Init", name=name,
                                       sha256=sha, domain=domain, result=b))
        proof = kernel(batch, records, True)
        self.assertEqual(proof.count(b"theorem genericLayout"), 3)
        self.assertEqual(proof.count(b"theorem linked"), 3)
        self.assertIn(b"@_root_.Probe.Packet.payload Nat Int", proof)
        self.assertIn(b".eval (.ref key targs)", proof)
        # Erased integer types alone cannot rule out any of these mutations.
        batch["tasks"] = batch["tasks"][:1]
        bad = deepcopy(records)
        bad[tid]["type"]["ctors"][0]["fields"][2] = second
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(batch, bad, True)
        # Both payload and spare have type B even before instantiation.
        # The carrier check passes, leaving Lean to reject the wrong position.
        bad = deepcopy(records)
        bad[tid + ".payload"]["defn"]["body"]["fn"]["body"]["case"][1][0]["var"] = 0
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(batch, bad, True)
        batch["tasks"][0]["domain"]["args"].reverse()
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(batch, records, True)


class Extraction(unittest.TestCase):
    def setUp(self):
        sha = "b" * 64
        prefix = "lean.eval." + sha + "."
        self.batch = dict(tasks=[dict(id="c", module="Init", name="Probe.nested",
                                      sha256=sha, domain="Nat", result="Nat")])
        self.entry, self.helper = prefix + "Probe.nested", prefix + "Probe.bump"
        self.ref = {"ref": [self.helper, []]}
        self.outer = {"var": 1}
        self.increment = {"lit": {"int": 2}}
        call = {"app": [self.ref, {"var": 0}]}

        def unary(body):
            return {"defn": dict(params=0, ty={"arrow": ["int", [], "int"]},
                                 body={"fn": dict(dom="int", eff=[], cod="int", body=body)})}
        self.records = {
            self.helper: unary({"prim": ["int.add", [{"var": 0}, self.increment]]}),
            self.entry: unary({"let": [call, {"prim": ["int.add", [call, self.outer]]}]})}

    def test_all_inputs_and_linked_snapshot(self):
        # Use the same compiler and object projection as the generated proof.
        # Both calls refer to the same helper. Ordered routes detect missing
        # or reversed observations, but do not encode the argument bindings.
        s = kernel(self.batch, self.records, True, r"""
namespace Certificate_c
open CallOccurrences
private def replayUses (rows : List Row) :=
  reconcile (key1.dropEnd ".Probe.nested".length).toString extracted compilerUses
    (Snapshot.ofList objects) rows
#guard replayUses useRows
#guard useRows.any fun r =>
  r.caller == key1 && (r.source.map Prod.snd == ["Probe.bump", "Probe.bump"]) &&
  (r.stored.map Prod.snd == [key0, key0])
#guard !(replayUses (useRows.map fun r => {r with stored := r.stored.take 1}))
#guard !(replayUses (useRows.map fun r => {r with source := r.source.reverse}))
#guard !(replayUses (useRows.map fun r => {r with stored := r.stored.reverse}))
#guard !(replayUses (useRows.map fun r =>
  {r with stored := r.stored.map fun (path, k) => (0 :: path, k)}))
#guard !(replayUses (useRows.map fun r =>
  {r with source := r.source.map fun (path, k) => (1 :: path, k)}))
#guard (inventory (key1.dropEnd ".Probe.nested".length).toString extracted
  (compilerUses.map fun (name, sites) => (name, sites.take 1)) (Snapshot.ofList objects)).isNone
-- Regenerating the rows must not make a swapped equal-target observation valid.
#guard (inventory (key1.dropEnd ".Probe.nested".length).toString extracted
  (compilerUses.map fun (name, sites) => (name, sites.reverse)) (Snapshot.ofList objects)).isNone
-- Replace the second bump y by bump x. Both targets and all routes agree
-- when the altered IR and its lowering are supplied together. Holding the
-- extracted IR fixed rejects the altered objects by exact lowering. Holding
-- the original source fixed independently rejects the altered IR at zero.
private def changedArgs : List IngestDecl := extracted.map fun d =>
  if d.name == "Probe.nested" then
    .func "Probe.nested" [] [("x", .nat)] .nat
      (.letE "y" (.call "Probe.bump" [] [.var "x"])
        (.prim "Nat.add" [.call "Probe.bump" [] [.var "x"], .var "x"]))
  else d
private def pre := (key1.dropEnd ".Probe.nested".length).toString
#guard (translate pre changedArgs).toOption.any fun os =>
  reconcile pre changedArgs compilerUses (Snapshot.ofList os) useRows &&
  !(reconcile pre extracted compilerUses (Snapshot.ofList os) useRows) &&
  !(CallArguments.replay pre changedArgs compilerUses (Snapshot.ofList os) useRows operandReports)
-- Keep both original authorities fixed and corrupt only the second call
-- report. Routes alone would accept the substitution of x for y.
private def replayOperands (rs : List (List CallArguments.Application)) :=
  CallArguments.replay pre extracted compilerUses (Snapshot.ofList objects) useRows rs
private def changeSecond (f : CallArguments.Argument → CallArguments.Argument) :=
  operandReports.map fun apps => match apps with
    | [a, b] => [a, {b with args := b.args.map f}]
    | _ => apps
#guard replayOperands operandReports
#guard !(replayOperands (changeSecond fun a => {a with term := .var 1}))
#guard !(replayOperands (changeSecond fun a => {a with source := [3, 1, 0]}))
#guard !(replayOperands (changeSecond fun a => {a with stored := [2, 3, 1]}))
#guard !(replayOperands (operandReports.map List.reverse))
#guard !(replayOperands (operandReports.map (·.take 1)))
example : NatEvaluation.eval changedArgs 2 "Probe.nested" [0] = some 2 := rfl
example : NatEvaluation.eval changedArgs 2 "Probe.nested" [0] ≠ some (Probe.nested 0) := by decide
end Certificate_c

def Probe.duplicate (x : Nat) := Probe.bump x + Probe.bump x
def Probe.ordered (x : Nat) := Probe.bump x + Probe.polynomial x
-- Exercise the observer before beta reduction. Build the original application
-- explicitly so a change in elaborator normalization cannot erase the test.
open Lean in
run_meta do
  let env ← getEnv
  let observe := LeanElab.CallOccurrences.observeBody env
  let some (.defnInfo d) := env.find? ``Probe.duplicate | throwError "missing caller"
  let names := [``Probe.duplicate, ``Probe.bump]
  unless (observe names d.value).isOk do throwError "ordinary duplicate refused"
  if (observe [``Probe.duplicate] d.value).isOk then throwError "hidden helper accepted"
  let nat := mkConst ``Nat
  let call := fun n => mkApp (mkConst ``Probe.bump) (mkRawNatLit n)
  for i in [0, 1] do
    let body := mkApp2 (mkConst ``Nat.add) (mkBVar 0) (mkBVar i)
    let f := mkLambda `a .default nat (mkLambda `b .default nat body)
    if (observe names (mkApp2 f (call 1) (call 2))).isOk then
      throwError "accepted beta duplication or reversal"
namespace Uses
open CallOccurrences
private def observe (ds : List IngestDecl) (compiler : Compiler) := do
  let os ← (translate "uses" ds).toOption
  inventory "uses" ds compiler (Snapshot.ofList os)
private def twice := observe (extract_nat% Probe.duplicate) (compiler_uses% Probe.duplicate)
#guard twice.any fun rows => rows.any fun r =>
  r.caller == "uses.Probe.duplicate" && r.stored.map Prod.snd == ["uses.Probe.bump", "uses.Probe.bump"]
open FormalCoverage FormalCoverage.Census
private def own (k : ObjId) : Occurrence :=
  ⟨k, "definition", 0, ⟨"owner", .allInputs, "behavior", k, []⟩⟩
private def caller := own "uses.Probe.duplicate"
private def leaf := own "uses.Probe.bump"
private def expand (required : List Occurrence) (claim : ObjId → Option Obligation) := do
  let ds : List IngestDecl := extract_nat% Probe.duplicate
  let os ← (translate "uses" ds).toOption
  let live := Snapshot.ofList os
  let pins : Pins := ⟨(Hash.snapshotId live).hex, "t", "i", "e", "b", "o", "m", "c", "a"⟩
  let base : Scope := ⟨"cfg", pins, required⟩
  base.withDirectUses "uses" ds (compiler_uses% Probe.duplicate) live some claim
private def pending (k : ObjId) : Option Obligation := some ⟨"owner", .unsupported, "unproved", k, []⟩
private def observed := expand [caller, leaf] pending
#guard observed.any fun s =>
  let uses := s.required.filter fun o => o.role.startsWith "direct-use:"
  s.required.length == 4 && uses.length == 2 && (uses.map Occurrence.ordinal).contains 0 &&
  (uses.map Occurrence.ordinal).contains 1 &&
  !(s.matchesTable s.pins s.inventory.tail)
#guard (expand [] pending).isNone
#guard (expand [leaf] pending).isNone
#guard (expand [caller] pending).isNone
#guard (expand [{caller with unit := leaf.unit}, leaf] pending).isNone
#guard (expand [{caller with claim := leaf.claim}, leaf] pending).isNone
#guard (expand [{caller with claim := {caller.claim with kind := .source}}, leaf] pending).isNone
#guard (expand [{caller with role := "direct-use:other"}, leaf] pending).isNone
#guard (expand [caller, leaf] (fun _ => none)).isNone
#guard (expand [caller, leaf] (fun _ => some ⟨"owner", .allInputs, "wrong", "other", []⟩)).isNone
#guard (expand [caller, leaf] (fun k => some ⟨"owner", .semantics, "data", k, []⟩)).isNone
private def ds : List IngestDecl := extract_nat% Probe.ordered
private def original : Compiler := compiler_uses% Probe.ordered
#guard (observe ds original).isSome
#guard (observe ds (original.map fun (n, sites) =>
  (n, (sites.map Prod.fst).zip (sites.map Prod.snd).reverse))).isNone
#guard (observe ds (original.map fun (n, sites) =>
  (n, sites.map fun (_, k) => ([], k)))).isNone
end Uses
""".encode(), imports=b"import Noema.Ingest.UnitCensus\n")
        self.assertIn(b"extract_nat% _root_.Probe.nested", s)
        self.assertIn(b"theorem source0", s)
        self.assertIn(b"theorem lowered", s)
        self.assertIn(b"theorem orderedUses", s)
        self.assertIn(b"theorem orderedArguments", s)
        self.assertNotIn(b"compiler_operands%", s)
        self.assertIn(b"CallArguments.replay_sound", s)
        self.assertIn(b"theorem linked", s)

    def test_curried_operand_projection(self):
        from linked_obligations import _applications
        # A binary call with a nested reference in each operand. The route
        # for operand zero descends through the other application first.
        nullary = {"ref": ["constant", []]}
        nested = {"app": [self.ref, {"var": 1}]}
        expr = {"app": [{"app": [self.ref, nested]}, nullary]}
        self.assertEqual(list(_applications(expr)), [
            ((), self.helper, [((0, 1), nested), ((1,), nullary)]),
            ((0, 1), self.helper, [((0, 1, 1), {"var": 1})]),
            ((1,), "constant", [])])
        with self.assertRaisesRegex(ValueError, "direct monomorphic"):
            list(_applications({"app": [{"var": 0}, nested]}))

    def test_compiler_operand_replay(self):
        def inputs(name, body):
            t = dict(self.batch["tasks"][0], name=name)
            entry = deepcopy(self.records[self.entry])
            entry["defn"]["body"]["fn"]["body"] = body
            return dict(tasks=[t]), {self.helper: self.records[self.helper], tr.base.eval_prefix(t) + name: entry}

        one, two = {"lit": {"int": 1}}, {"lit": {"int": 2}}
        body = {"prim": ["int.add", [{"app": [self.ref, literal]} for literal in (one, two)]]}
        batch, records = inputs("Probe.repeated", body)
        proof = kernel(batch, records, True, b"""
namespace Certificate_c
private def swapped := extracted.map fun d =>
  if d.name == "Probe.repeated" then
    IngestDecl.func "Probe.repeated" [] [("x", .nat)] .nat
      (.prim "Nat.add" [.call "Probe.bump" [] [.natLit 2], .call "Probe.bump" [] [.natLit 1]])
  else d
#guard !LeanElab.CallOperands.check swapped compilerUses compilerOperands
end Certificate_c
""", compiler_operands=True)
        self.assertIn(b"theorem compilerArguments", proof)
        self.assertIn(b"compiler_operands% _root_.Probe.repeated", proof)
        self.assertTrue(tr.replay_scope(batch, False)["diagnosticOnly"])
        with self.assertRaisesRegex(ValueError, "natural arithmetic extraction"):
            tr.generate(batch, records, compiler_operands=True)
        with self.assertRaisesRegex(ValueError, "natural arithmetic extraction"):
            tr.generate(dict(tasks=[*batch["tasks"], dict(batch["tasks"][0], domain="Int")]),
                        records, True, compiler_operands=True)
        batch, records = inputs("Probe.compound", {"app": [self.ref, {"prim": ["int.add", [{"var": 0}, one]]}]})
        with self.assertRaisesRegex(ValueError, "compiler_operands%: unsupported"):
            kernel(batch, records, True, compiler_operands=True)

    def test_stale_helper(self):
        self.increment["lit"]["int"] = 3
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(self.batch, self.records, True)

    def test_wrong_capture(self):
        self.outer["var"] = 0
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(self.batch, self.records, True)

    def test_bad_reference(self):
        for target, error in [(self.entry, "cyclic"), ("other.Probe.bump", "foreign"),
                              (self.helper + "Missing", "missing")]:
            self.ref["ref"][0] = target
            with self.assertRaisesRegex(ValueError, error):
                tr.generate(self.batch, self.records, True)

    def test_cannot_shadow_transitive_import(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            out = root / "Imported.olean"
            out.touch()
            src = root / "Imported.lean"
            src.write_bytes(b"pinned")
            trace = out.with_suffix(".trace")
            with self.assertRaisesRegex(ValueError, "missing Lake"):
                tr.check_import(root, src.name, out, tr.digest(b"pinned"))
            def origin(path):
                trace.write_bytes(tr.base.encode(dict(synthetic=False, inputs=[[str(path), "hash"]])))
            origin(root / "other" / src.name)
            with self.assertRaisesRegex(ValueError, "Lake source"):
                tr.check_import(root, src.name, out, tr.digest(b"pinned"))
            origin(src)
            tr.check_import(root, src.name, out, tr.digest(b"pinned"))
            with self.assertRaisesRegex(ValueError, "shadow"):
                tr.check_import(root, src.name, out, tr.digest(b"different"))

    def test_root_must_belong_to_claimed_module(self):
        env = dict(os.environ, LEAN_PATH=str(tr.base.REPO / ".lake/build/lib/lean"))
        for name, expected in [("CallTargets.combine", True), ("CallHelpers.shift", False)]:
            batch = dict(tasks=[dict(module="NoemaTests.CallTargets", name=name)])
            p = subprocess.run(["lean", "-t0", "-DwarningAsError=true", "--stdin"], env=env,
                               input=tr.base.check_owners(batch), capture_output=True)
            self.assertEqual(p.returncode == 0, expected, p.stdout + p.stderr)
            if not expected:
                self.assertIn(b"wrong source module", p.stdout)


class LinkedReplay(unittest.TestCase):
    def test_live_mutations(self):
        # A control that always rejects is not evidence. Require successful
        # checks of both the baseline and an unrelated live extension.
        source = r"""import Noema.Ingest.LiveLink
import Noema.Ingest.LogicalRelation
import Noema.Ingest.Application
import LeanElab.Application
import LeanElab.ExtractClosure
open Noema Noema.Ingest Noema.Ingest.LiveLink Noema.Ingest.LogicalRelation
def h (n : Nat) : SemObject := .defn ⟨0, .int, .lit (.int n)⟩
def entry : SemObject := .defn ⟨0, .int, .ref "middle" []⟩
def mid : SemObject := .defn ⟨0, .int, .ref "leaf" []⟩
def db (n : Nat) : Snapshot := Snapshot.ofList
  [("root", entry), ("middle", mid), ("leaf", h n), ("f", .defn (forward .int .int)),
   ("t", .type ⟨0, [⟨"a", []⟩, ⟨"b", []⟩]⟩)]
def cb (x y : Nat) : Value := .clo [natValue x, natValue y] (.ref "leaf" [])
def xs := [cb 1 2, natValue 5]
def same := checkOccurrence (db 4) (db 4) "f" [] xs "f"
example : checkContext (db 4) (db 4) "root" [] [] = true := by decide +kernel
example : checkContext (db 4) (Snapshot.ofList (("extra", h 1) :: (db 4).entries))
    "root" [] [] = true := by decide +kernel
example : checkContext (db 4) (db 5) "root" [] [] = false := by decide +kernel
example : LiveLink.check (db 4) (db 5) "f" [] xs = false := by decide +kernel
example : same [] xs = true := by decide +kernel
example : same [] [natValue 5, cb 1 2] = false := by decide +kernel
example : same [] [cb 2 1, natValue 5] = false := by decide +kernel
example : same [] [cb 1 2, natValue 6] = false := by decide +kernel
example : same [] [cb 1 2] = false := by decide +kernel
example : same [.int] xs = false := by decide +kernel
example : checkOccurrence (db 4) (db 4) "f" [] [.con "t" 0 []]
    "f" [] [.con "t" 1 []] = false := by decide +kernel
example : ¬ (Code.atom (α := Empty) (a := .int) (fun _ => .int 0)
    (fun _ => rfl) (fun x => nomatch x)).Valid (db 4).toProgram := by
  rintro ⟨x⟩
  exact nomatch x
-- A machine integer is not always an encoded natural. Nor can a literal
-- stand in for an applicable closure, even on an empty input list.
example (P : Program) : ¬ ∃ n, Code.nat.Rel P n (.lit (.int (-1))) := by
  rw [nat_image]
  decide
example (P : Program) (n : Nat) : ¬ Code.adder.Rel P n (.lit (.int 0)) := by
  intro rel
  have ty := Code.typed rel
  cases ty
-- This callback agrees with addition by zero except at an input outside
-- both the sample and the machine-word range.
def wide : Nat := 2^130 + 37
def almost : Value := .clo [] (.ite (.prim .intEq [.var 0, .lit (.int (.ofNat wide))])
    (.lit (.int 0)) (.var 0))
example (P : Program) : (Noema.run P 16 (.ret (natValue 1) [.appFun almost])).1 =
    .value (natValue 1) := rfl
example (P : Program) : ¬ Code.adder.Rel P 0 almost := by
  intro rel
  obtain ⟨w, run, hw⟩ := Application.apply_returned rel
    (show Code.nat.Rel P wide (natValue wide) from rfl)
  change w = natValue (0 + wide) at hw
  subst w
  rcases run 16 with returned | ⟨_, exhausted, _⟩
  · change Outcome.value (natValue 0) = .value (natValue (0 + wide)) at returned
    have impossible := Int.ofNat.inj (Lit.int.inj (Value.lit.inj (Outcome.value.inj returned)))
    exact (by decide : 0 ≠ 0 + wide) impossible
  · change Outcome.value (natValue 0) = .exhausted _ at exhausted
    contradiction
-- The returned function itself must remain distinguishable by the caller.
example {P : Program} {t : TypeId} (ht : P.type? t = some (RecursiveCalls.listDefinition t))
    (v : Value) (n : Nat) (h : (Application.mapper t).Rel P (List.map (Nat.add n)) v) :
    ¬ (Application.mapper t).Rel P (List.map (Nat.add (n+1))) v :=
  fun bad => (Application.distinguish ht (Nat.ne_of_lt (Nat.lt_succ_self n)) h bad).2.2 rfl

-- A positive control uses the frontend's original declaration, helper and
-- list layout. The live caller observes both a partial and a nested call.
namespace Mapped
open Noema.Ingest.RecursiveCalls
def bump (xs : List Nat) := xs.map (fun n => n + 7)
def ds : List IngestDecl := extract_closure% bump
def rows := (LiveLink.lowerRows "q" (Sig.ofDecls ds) ds).getD []
def slice := Snapshot.ofList rows
example (n : Nat) (ys : List Nat) :
    Application.MapAgreement "q" ds slice slice "q.List" "q.List.map" n ys := by
  have lower : checkLowering "q" ds slice slice "q.Mapped.bump" = true := by
    exact check_of_rows (rows := rows) rfl rfl (by decide) (by decide) rfl
  have pins : LiveBytes.Pins slice slice.entries := by
    intro k obj member
    have found : slice.get? k = some obj :=
      get?_of_objects (objects := slice.entries) (by decide) member
    rw [found]
    rfl
  exact Application.linked_map lower pins rfl (by decide) rfl rfl rfl rfl n ys
end Mapped

-- Exercise the actual projection, replay, ordered decoder and endpoint.
-- Swapping two arguments of identical type changes the result. Replacing
-- the leaf invalidates the same table even though the entry is unchanged.
namespace Wire
open LeanElab Noema.Layer1
def ty := Ty.arrow .bool [] (.arrow .bool [] .bool)
def choice (i : Nat) : SemObject :=
  .defn ⟨0, ty, .fn .bool [] (.arrow .bool [] .bool) (.fn .bool [] .bool (.var i))⟩
def lit (b : Bool) := Api.encLit (.bool b)
def callRow (x y : Bool) : DataVal :=
  .con Finite.callTy 0 [SourceSeq.pack #[strD (lit x).render, strD (lit y).render], strD (lit x).render]
def table : DataVal := .con Finite.tableTy 0 [strD "first", strD "root",
  SourceSeq.pack #[strD "Bool", strD "Bool"],
  SourceSeq.pack #[callRow false false, callRow false true, callRow true false, callRow true true]]
def program (i : Nat) := Finite.programOfStep (Snapshot.ofList
  [("root", .defn ⟨0, ty, .ref "leaf" []⟩), ("leaf", choice i),
    (Finite.tableKey table, Finite.tableObject table)])
def ordered (x y : Bool) : Bool := Id.run do
  let args := [lit x, lit y]
  let .ok (some c) := Finite.prepare (program 2) table args | return false
  let .ok reply := Finite.invoke (program 2) table args | return false
  let [.lit (.bool a), .lit (.bool b)] := c.inputs | return false
  return c.key == "root" && a == x && b == y &&
    reply.render == (Json.J.obj [("args", .arr args), ("result", lit x)]).render
#guard ((program 2).get? (Finite.tableKey table)).isNone
#guard (Finite.replay (program 2) table).toOption.isSome
#guard (Finite.replay (program 0) table).toOption.isNone
#guard ordered false true && ordered true false
#guard (Finite.invoke (program 2) table [lit true]).toOption.isNone
end Wire
"""
        env = dict(os.environ, LEAN_PATH=str(tr.base.REPO / ".lake/build/lib/lean"))
        p = subprocess.run(["lean", "-DwarningAsError=true", "--stdin"], input=source.encode(),
                           env=env, capture_output=True)
        self.assertEqual(p.returncode, 0, (p.stdout + p.stderr).decode("utf8", "replace"))

    def test_independent_signed_target(self):
        import linked_obligations
        sha = "c" * 64
        key = "lean.eval." + sha + ".Probe.rem"
        t = dict(id="signed", name="Probe.rem", module="Init", domain="Int", result="Nat", sha256=sha)
        z = {"lit": {"int": 0}}
        x, y = {"var": 0}, {"var": 1}
        mod = {"if": [{"prim": ["int.eq", [x, z]]}, y, {"prim": ["int.mod", [y, x]]}]}
        value = {"let": [x, {"let": [{"lit": {"int": 3}}, mod]}]}
        body = {"let": [value, {"if": [{"prim": ["int.lt", [x, z]]}, z, x]}]}
        fn = {"fn": dict(dom="int", eff=[], cod="int", body=body)}
        wire = {key: {"defn": dict(params=0, ty={"arrow": ["int", [], "int"]}, body=fn)}}
        canonical = {key: bytes([2, 0, 6, 0, 0, 0, 2, 0, 0, 0, 4, 4, 0, 0, 4, 1, 0, 0, 3,
                                9, 8, 8, 2, 0, 0, 1, 0, 0, 0, 0, 1, 8, 4, 2, 0, 1, 0, 0, 9, 8, 6, 2,
                                0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0])}
        batch = dict(tasks=[t])
        with self.assertRaisesRegex(ValueError, "unsupported linked source"):
            tr.render_linked(dict(tasks=[dict(t, module="Init\n#eval 1")]), wire, canonical)
        expected = linked_obligations.emit(batch, wire, canonical)
        self.assertEqual(expected, linked_obligations.emit(dict(tasks=[dict(t, inputs=[-1])]), wire, canonical))
        effect = deepcopy(wire)
        effect[key]["defn"]["body"]["fn"]["body"] = {"fn": dict(eff=["external"])}
        with self.assertRaisesRegex(ValueError, "unsupported effect.*Probe.rem"):
            linked_obligations.emit(batch, effect, canonical)
        proof, names = tr.generate(batch, wire, True, canonical)
        self.assertIn("Expected_signed.coverage", names)
        self.assertIn("Expected_signed.orderedUses", names)
        self.assertIn("Expected_signed.orderedArguments", names)
        self.assertIn("Expected_signed.allFuel", names)
        self.assertIn("Expected_signed.invocation", names)
        self.assertIn(b"LeanElab.Finite.programOfStep step", proof)
        self.assertIn("LeanElab.Application.Reply step table ⟨key0, [input x], ty, layout⟩".encode(), proof)
        # The real catalog witness is mandatory in the CLI, distinct from
        # the all-input statement. Reject stale receipts and changed echoes.
        args = [{"int": -8}]
        binding = dict(step="step", proof="lean.proof.checked:" + "d" * 64,
                       table="lean.calls:" + "a" * 64, entry=key, inputs=deepcopy(args))
        row = dict(agreement="kernelDefEq", domains=["Int"], returns="Nat",
                   applicationBinding=binding, invocation=dict(args=deepcopy(args), result={"int": 1}))
        receipt = dict(module=t["module"], sourceLF=sha,
                       definitions=[dict(name=t["name"], executableAgreement=True)])
        report = dict(kernelBodies=[receipt])
        self.assertEqual(tr.catalog_call(t, report, row, args)["result"], 1)
        for change in (dict(domains=["Nat"]), dict(returns="Int"), dict(agreement="exhaustive")):
            with self.assertRaisesRegex(ValueError, "scalar application carrier"):
                tr.catalog_call(t, report, dict(row, **change), args)
        content = tr.digest(canonical[key])
        table = ("lean.checked.ScalarBody", 0, [t["name"], key, ["Nat", "Int"], content])
        tr.check_application_table(t, key, content, table)
        for carriers in (["Nat", "Nat"], ["Int", "Nat"], ["Int", "Int"]):
            with self.assertRaisesRegex(ValueError, "unary scalar table"):
                tr.check_application_table(t, key, content, (table[0], 0, [t["name"], key, carriers, content]))
        with self.assertRaisesRegex(ValueError, "prepared application"):
            tr.catalog_call(t, report, dict(row, applicationBinding=dict(binding, inputs=[])), args)
        row["invocation"]["args"] = [{"int": 8}]
        with self.assertRaisesRegex(ValueError, "different invocation"):
            tr.catalog_call(t, report, row, args)
        receipt["sourceLF"] = "d" * 64
        with self.assertRaisesRegex(ValueError, "executable receipt"):
            tr.catalog_call(t, report, row, args)
        # A replacement generator cannot smuggle a command or choose the
        # statements checked by authenticated replay.
        from unittest.mock import patch
        with patch.object(tr, "generate", return_value=(b"theorem fake : True := trivial", ["fake"])), \
                patch.object(tr, "check_source") as verify:
            tr.verify(batch, wire, True, canonical)
            verify.assert_called_once_with(batch, proof, names, True, linked=True, compiler_operands=False,
                                           unary_nat_head=False)
        proof = proof.replace(b"open Noema Noema.Ingest Noema.Parallel",
                              b"def Probe.rem (n : Int) := (n % 3).toNat\nopen Noema Noema.Ingest Noema.Parallel")
        proof += """
open Expected_signed
#guard operandReports.map List.length == [0]
example : True := by
  have sampled := Expected_signed.execution slice
    (by rw [show slice.get? key0 = some (.defn decl0) from rfl]; exact congrArg some bytes0) 0
  fail_if_success have : (x : Int) -> x = x := True.intro
  fail_if_success have : (x : Int) -> (∃ n, (Noema.run slice.toProgram n (intended x)).1 =
    .value (output (Probe.rem x))) := sampled.1
  fail_if_success have : (x : Int) -> (∃ n, (Noema.run slice.toProgram n (intended x)).1 =
    .value (output (Probe.rem x + 1))) := Expected_signed.stored
  exact True.intro
""".encode()
        env = dict(os.environ, LEAN_PATH=str(tr.base.REPO / ".lake/build/lib/lean"))
        result = subprocess.run(["lean", "-t0", "-DwarningAsError=true", "--stdin"],
                                env=env, input=proof, capture_output=True)
        self.assertEqual(result.returncode, 0, (result.stdout + result.stderr).decode("utf8", "replace"))
        tr.audit(result.stdout.decode().splitlines(), names)

    def test_missing_replay_and_restricted_claims(self):
        prefix = "lean.eval." + "b" * 64 + "."
        key = prefix + "Probe.entry"
        entry = dict(id="probe", domain="Int", result="Nat", name="Probe.entry",
                     sha256="b" * 64, module="Init")
        records = {key: {"defn": {}}}
        batch = dict(tasks=[entry])
        with self.assertRaisesRegex(ValueError, "canonical"):
            tr.verify(batch, records, True)
        with self.assertRaisesRegex(ValueError, "incomplete"):
            tr.audit([], [])
        with self.assertRaisesRegex(ValueError, "separate linked"):
            tr.verify(dict(tasks=[entry, dict(entry, domain=["Nat", "Nat"])]), records, True, {key: b"abc"})


class Agreement(unittest.TestCase):
    def setUp(self):
        sha = "a" * 64
        self.prefix = "lean.eval." + sha + "."
        self.batch = dict(tasks=[
            dict(id="x", module="Init", name="Probe.polynomial", sha256=sha, domain="Nat", result="Nat"),
            dict(id="y", module="Init", name="Probe.total", sha256=sha, domain="List Nat", result="Nat")])
        self.key = self.prefix + "Probe.total"
        self.callback = {"app": [{"ref": [self.key, []]}, {"var": 0}]}
        self.zero = {"lit": {"int": 0}}
        fold = {"case": [{"var": 0}, [self.zero, {"prim": ["int.add", [{"var": 1}, self.callback]]}]]}
        mul = {"prim": ["int.mul", [{"var": 0}, {"var": 0}]]}
        poly = {"prim": ["int.add", [mul, {"lit": {"int": 1}}]]}

        def function(dom, body):
            return {"defn": dict(params=0, ty={"arrow": [dom, [], "int"]},
                                 body={"fn": dict(dom=dom, eff=[], cod="int", body=body)})}

        self.records = {self.prefix + "Probe.polynomial": function("int", poly),
                        self.key: function({"adt": [self.prefix + "List", ["int"]]}, fold)}

    def test_natural_replay_scope(self):
        t = self.batch["tasks"][0]
        for domain in ("Nat", ["Nat"], ["Nat", "Nat"]):
            batch = dict(tasks=[dict(t, domain=domain)])
            self.assertFalse(tr.linked_batch(batch, False))
            self.assertTrue(tr.replay_scope(batch, False)["diagnosticOnly"])
        with self.assertRaisesRegex(ValueError, "scalar inputs"):
            tr.linked_batch(dict(tasks=[dict(t, domain=["Nat"])]), True)
        self.assertNotIn("diagnosticOnly", tr.replay_scope(dict(tasks=[t]), True))
        self.assertTrue(tr.replay_scope(self.batch, False)["diagnosticOnly"])

    def test_structural_application_carriers(self):
        # Even [] can be decoded at both List Nat and List Int. The table
        # must establish which source type owns the erased list definition.
        t = self.batch["tasks"][1]
        tag = self.prefix + "List"
        args = [tr.base.wire(t["domain"], [], self.prefix)]
        binding = dict(step="step", proof="lean.proof.checked:" + "d" * 64,
                       table="lean.calls:" + "a" * 64, entry=self.key, inputs=args)
        receipt = dict(module=t["module"], sourceLF=t["sha256"],
                       definitions=[dict(name=t["name"], executableAgreement=True)])
        report = dict(kernelBodies=[receipt])
        row = dict(agreement="structuralKernelDefEq", domains=[{"adt": [tag, ["int"]]}],
                   returns="int", applicationBinding=binding, invocation=dict(args=args, result={"int": 0}))
        self.assertEqual(tr.catalog_call(t, report, row, args)["result"], 0)
        with self.assertRaisesRegex(ValueError, "list application carrier"):
            tr.catalog_call(t, report, dict(row, domains=[{"adt": [tag, ["u8"]]}]), args)

        def scalar(name):
            return ("lean.checked.StructuralCarrier", 0, [name, [], []])

        seq = ("lean.checked.StructuralCarrier", 0, [tag, [0], [[], [0, 1]]])

        def table(roots, nodes):
            scope = ("lean.checked.StructuralScope", 0, [[self.key, tag], roots, nodes])
            return ("lean.checked.StructuralDefinitionV2", 0, [t["name"], self.key, scope, "a" * 64])

        nodes = [scalar("Nat"), seq]
        tr.check_application_table(t, self.key, "b" * 64, table([0, 1], nodes))
        tr.check_application_table(dict(t, result="List Nat"), self.key, "b" * 64, table([1, 1], nodes))
        tr.check_application_table(dict(t, domain="List UInt8"), self.key, "b" * 64,
                                   table([2, 1], [scalar("UInt8"), seq, scalar("Nat")]))
        wrong_tail = deepcopy(seq)
        wrong_tail[2][2][1][1] = 0
        for roots, carriers in (([0, 1], [scalar("Int"), seq]), ([1, 0], nodes),
                                ([2, 1], [scalar("Int"), seq, scalar("Nat")]),
                                ([0, 1], [scalar("Nat"), wrong_tail]), ([0, True], nodes),
                                ([0, 1], [*nodes, scalar("Int")])):
            with self.assertRaises(ValueError):
                tr.check_application_table(t, self.key, "b" * 64, table(roots, carriers))
        with self.assertRaisesRegex(ValueError, "StructuralDefinitionV2"):
            tr.check_application_table(t, self.key, "b" * 64,
                                       ("lean.checked.StructuralDefinition", 0, table([0, 1], nodes)[2]))

    def test_application_source_owner(self):
        source = "-- α\rβ\ndef Probe.polynomial (x : Nat) := x * x + 1\n".encode()
        for blob in (source, source.replace(b"\n", b"\r\n")):
            with self.subTest(blob=blob):
                self.check_application_owner(blob, tr.digest(source))

    def check_application_owner(self, blob, lf):
        from unittest.mock import patch
        from inventory_receipts import CALL, GRAPH, PROOF, SOURCE, _data_hash, _data_parts
        from inventory_store import string

        task = dict(self.batch["tasks"][0], path="Init.lean", sha256=tr.digest(blob), inputs=[0], spec="x² + 1")
        batch = dict(commit="0" * 40, root="ingest.root:p:" + "1" * 40 + ":" + "2" * 64, tasks=[task])
        with patch.object(tr.base, "git", side_effect=[b"1" * 40, blob]):
            batch = tr.base.validate(batch)
        t, = batch["tasks"]
        path, sha, name = t["path"], t["sha256"], t["name"]
        key = "lean.eval." + lf + "." + name
        records = {key: self.records[self.prefix + name]}
        raw = bytes([2, 0, 6, 0, 0, 0, 2, 0, 0, 0, 8, 0, 2, 8, 2, 2, 0, 0, 0, 0, 1, 0, 0, 1])
        receipt = SOURCE + sha + ":" + path

        def value(node):
            return b"\x0e\x07" + string(node[0]) + b"\0" + b"".join(_data_parts(node))

        def authenticate(*, step_path=path, receipt_path=path, graph_path=path, graph_name=name,
                         module=t["module"], proof_hash=None, role=1, attached=True,
                         receipt_sha=sha, graph_sha=sha, proof_lf=lf, entry=key,
                         family=False, domain="Nat"):
            # Rehash every enclosing record after each change. A refusal
            # based only on stale bytes would miss a coherent foreign graph.
            objects = {entry: raw}

            def put(prefix, node):
                oid = prefix + _data_hash(node)
                objects[oid] = value(node)
                return oid

            table = put(CALL, ("lean.checked.ScalarBody", 0, [name, entry, ["Nat", domain], tr.digest(raw)]))
            links = [("lean.proof.ProgramMember", 0, [k, tr.digest(objects[k])]) for k in (table, entry)]
            declarations = [("lean.graph.Declaration", 1, [graph_name, False, 1, 2, [], [], []])]
            row_type = "lean.proof.FamilyDeclaration" if family else "lean.proof.CheckedDeclaration"
            schema = "lean.proof.CheckedFamilyModule" if family else "lean.proof.ReplayedModule"
            rows = [(row_type, role, [name, domain + " → Nat", [], links])]
            if family:
                add_family_metadata(declarations, rows)
            model = ("lean.graph.Module", 0, [module, [], declarations])
            graph = put(GRAPH, ("lean.graph.SourceModule", 0, [graph_path, graph_sha, "test", model]))
            proof = put(PROOF, (schema, 0, [
                t["module"], "test", proof_lf, False, [], rows, export_metadata(len(rows)),
                proof_hash or _data_hash(model), True]))
            objects[receipt] = value(("lean.proof.Source", 0, [
                receipt_path, receipt_sha, proof, graph, tr.digest(objects[graph])]))
            outputs = [("ingest.Out", 0, [k, tr.digest(v)]) for k, v in objects.items()]
            plugin = "elaborator:lean-compiler-syntax"
            identity = [plugin, "tool", step_path, "100644", "blob"]
            step = "ingest.step:" + tr.digest("\0".join(identity).encode()) + ":" + tr.digest(b"")
            objects[step] = value(("ingest.Step", 0, [*identity, [], outputs, "semantic", ""]))
            ids = {k: tr.digest(v) for k, v in objects.items()}
            binding = dict(step=step, proof=proof, entry=entry, table=table, inputs=[{"int": 0}])
            task = deepcopy(t)
            task["domain"] = domain
            return tr.authenticate_call(task, binding, {step} if attached else set(), ids, objects.__getitem__,
                                        {entry: records[key]})

        bound = authenticate()
        self.assertEqual(len(bound), 6)
        self.assertEqual(bound[key], tr.digest(raw))
        self.assertIn(receipt, bound)
        # Exercise both routes through authenticate_call with all enclosing
        # hashes repaired. A family predicate cannot own an executable table.
        for domain in ("Nat", "Int"):
            with self.subTest(domain=domain):
                self.assertIn(key, authenticate(family=True, role=11, domain=domain))
                with self.assertRaisesRegex(ValueError, "incorrect executable role"):
                    authenticate(family=True, role=1, domain=domain)
        source, _ = tr.render_linked(batch, records, {key: raw})
        self.assertIn(key.encode(), source)
        self.assertIn(f'Proof.verifyStep step "{path}" "{sha}"'.encode(), source)
        self.assertIn(f'Application.Bound step "{sha}"'.encode(), source)
        args = [{"int": 0}]
        binding = dict(step="step", proof=PROOF + "d" * 64, table=CALL + "a" * 64, entry=key, inputs=args)
        row = dict(id=key, name=name, module=t["module"], agreement="kernelDefEq", domains=["Nat"],
                   returns="Nat", applicationBinding=binding, invocation=dict(args=args, result={"int": 1}))
        body = dict(module=t["module"], sourceLF=lf, definitions=[dict(name=name, executableAgreement=True)])
        report = dict(kernelBodies=[body], checkedDefinitions=[row])
        self.assertEqual(tr.catalog_call(t, report, tr.base.checked_row(t, report), args)["result"], 1)
        if sha != lf:
            raw_entry = "lean.eval." + sha + "." + name
            self.assertNotIn(raw_entry.encode(), source)
            with self.assertRaisesRegex(ValueError, "unexpected executable binding"):
                tr.base.checked_row(t, dict(checkedDefinitions=[dict(row, id=raw_entry)]))
            with self.assertRaisesRegex(ValueError, "executable receipt"):
                tr.catalog_call(t, dict(kernelBodies=[dict(body, sourceLF=sha)]), row, args)
            for change, reason in ((dict(receipt_sha=lf), "source receipt"),
                                   (dict(graph_sha=lf), "graph owner"),
                                   (dict(proof_lf=sha), "module or graph"),
                                   (dict(entry=raw_entry), "application entry")):
                with self.subTest(change=change), self.assertRaisesRegex(ValueError, reason):
                    authenticate(**change)
        for change, reason in ((dict(attached=False), "outside the pinned root"),
                               (dict(step_path="Foreign.lean"), "step owner"),
                               (dict(receipt_path="Foreign.lean"), "source receipt"),
                               (dict(graph_path="Foreign.lean"), "graph owner"),
                               (dict(module="Foreign"), "graph owner"),
                               (dict(graph_name="Probe.other"), "safe application declaration"),
                               (dict(proof_hash="0" * 64), "module or graph"),
                               (dict(role=0), "wrong checked declaration kind")):
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, reason):
                authenticate(**change)

    def helper_program(self):
        from inventory_store import string
        source = b"""def Probe.bump (x : Nat) := x + 2
def Probe.forward (x : Nat) := Probe.bump x + 1
def Probe.repeated (_x : Nat) := Probe.forward 1 + Probe.forward 2
"""
        t = dict(self.batch["tasks"][0], name="Probe.repeated", path="Init.lean",
                 sha256=tr.digest(source), inputs=[0])
        pre = tr.base.eval_prefix(t)
        root, middle, leaf = [pre + "Probe." + n for n in ("repeated", "forward", "bump")]
        records, canonical = {}, {}

        def call(target, arg):
            return {"app": [{"ref": [target, []]}, arg]}

        def encoded_call(target, arg):
            return bytes([3, 5]) + string(target) + bytes([0]) + arg

        def unary(key, body, raw):
            records[key] = {"defn": dict(params=0, ty={"arrow": ["int", [], "int"]},
                                         body={"fn": dict(dom="int", eff=[], cod="int", body=body)})}
            canonical[key] = bytes([2, 0, 6, 0, 0, 0, 2, 0, 0, 0]) + raw

        unary(leaf, {"prim": ["int.add", [{"var": 0}, {"lit": {"int": 2}}]]},
              bytes([8, 0, 2, 0, 0, 1, 0, 0, 2]))
        unary(middle, {"prim": ["int.add", [call(leaf, {"var": 0}), {"lit": {"int": 1}}]]},
              bytes([8, 0, 2]) + encoded_call(leaf, bytes([0, 0])) + bytes([1, 0, 0, 1]))
        unary(root, {"prim": ["int.add", [call(middle, {"lit": {"int": n}}) for n in (1, 2)]]},
              bytes([8, 0, 2]) + b"".join(encoded_call(middle, bytes([1, 0, 0, n])) for n in (1, 2)))
        return t, source, (root, middle, leaf), records, canonical

    def test_pinned_helper_ownership(self):
        from inventory_receipts import CALL, GRAPH, PROOF, SOURCE, _data_hash, _data_parts
        from inventory_store import string
        t, _, (root, middle, leaf), records, canonical = self.helper_program()
        path, sha = t["path"], t["sha256"]
        pre = tr.base.eval_prefix(t)

        def value(node):
            return b"\x0e\x07" + string(node[0]) + b"\0" + b"".join(_data_parts(node))

        def authenticate(change=None, *, family=False, derived=False):
            # Change one fact and rebuild every surrounding digest, including
            # the proof, source receipt and step. The root's links stay intact
            # when changing evidence for a transitive helper.
            objects = dict(canonical)

            def put(prefix, node):
                key = prefix + _data_hash(node)
                objects[key] = value(node)
                return key

            tables, declarations, rows = {}, [], []
            for key, dependencies, owned in ((root, [middle], [root, middle, leaf]),
                                             (middle, [leaf], [middle, leaf]), (leaf, [], [leaf])):
                name = key[len(pre):]
                uses = [child[len(pre):] for child in dependencies]
                if change == "changed_edge" and key == middle:
                    uses = []
                if not (change == "foreign" and key == leaf):
                    declarations.append(("lean.graph.Declaration", 1, [name, False, 1, 2, [], [], uses]))
                if change == "omitted" and key == leaf:
                    continue
                carriers = ["Nat", "Int" if change == "changed_type" and key == leaf else "Nat"]
                table = put(CALL, ("lean.checked.ScalarBody", 0, [name, key, carriers, tr.digest(objects[key])]))
                tables[key] = table
                if change == "missing" and key == root:
                    owned.remove(leaf)
                if change == "extra" and key == leaf:
                    owned.append(root)
                links = [("lean.proof.ProgramMember", 0, [k, tr.digest(objects[k])]) for k in [table, *owned]]
                if change == "stale" and key == middle:
                    links[-1][2][1] = "0" * 64
                ty = "lean.proof.FamilyDeclaration" if family else "lean.proof.CheckedDeclaration"
                tag = 11 if family else 1
                if key == leaf:
                    if change == "predicate":
                        tag = 1
                    if change == "projection":
                        tag = 10
                    if change == "ordinary_row":
                        ty, tag = "lean.proof.CheckedDeclaration", 1
                    if change == "no_links":
                        links = []
                    if change == "duplicate_member":
                        links.append(links[-1])
                statement = "" if change == "no_statement" and key == leaf else "Nat → Nat"
                axioms = ["Unapproved"] if change == "assumption" and key == leaf else []
                rows.append((ty, tag, [name, statement, axioms, links]))
            if family and change != "no_family":
                add_family_metadata(declarations, rows)
                if change == "no_recursor":
                    declarations.pop()
                    rows.pop()
            if derived:
                rows = [("lean.proof.DerivedDeclaration", tag, fields) for _, tag, fields in rows]
                if change != "no_derivation":
                    declarations.append(("lean.graph.Declaration", 1, ["Probe.auto", False, 1, 2, [], [], []]))
                    rows.append(("lean.proof.DerivedDeclaration", 14, ["Probe.auto", "Nat", [], []]))
            if change == "duplicate_row":
                rows.append(rows[-1])
            if change == "reused_table":
                declarations.append(("lean.graph.Declaration", 1, ["Probe.other", False, 1, 2, [], [], []]))
                rows.append(("lean.proof.CheckedDeclaration", 1, ["Probe.other", "Nat → Nat", [], rows[-1][2][3]]))
            if change == "orphan_table":
                put(CALL, ("lean.checked.ScalarBody", 0,
                           ["Probe.other", leaf, ["Nat", "Nat"], tr.digest(objects[leaf])]))
            model = ("lean.graph.Module", 0, [t["module"], [], declarations])
            graph = put(GRAPH, ("lean.graph.SourceModule", 0, [path, sha, "test", model]))
            schema = "lean.proof.CheckedFamilyModule" if family else "lean.proof.ReplayedModule"
            if derived:
                schema = "lean.proof.CheckedDerivedFamily"
            imports = [("lean.elab.Import", 0, ["Foreign", False, False, False])] if change == "imports" else []
            terms = export_metadata(len(rows) - 1 if change == "short_export" else len(rows))
            if change == "missing_export":
                terms = export_metadata(0)
            if change == "truncated_export":
                terms[2][1] = b"term\n"
            proof = put(PROOF, (schema, 0, [
                t["module"], "test", sha, False, imports, rows, terms, _data_hash(model), change != "commands"]))
            receipt = SOURCE + sha + ":" + path
            objects[receipt] = value(("lean.proof.Source", 0, [path, sha, proof, graph, tr.digest(objects[graph])]))
            outputs = [("ingest.Out", 0, [k, tr.digest(v)]) for k, v in objects.items()
                       if not (change == "detached" and k == tables[leaf])]
            if change == "duplicate_output":
                outputs.append(("ingest.Out", 0, [leaf, tr.digest(objects[leaf])]))
            identity = ["elaborator:lean-compiler-syntax", "tool", path, "100644", "blob"]
            step = "ingest.step:" + tr.digest("\0".join(identity).encode()) + ":" + tr.digest(b"")
            objects[step] = value(("ingest.Step", 0, [*identity, [], outputs, "semantic", ""]))
            ids = {k: tr.digest(v) for k, v in objects.items()}
            binding = dict(step=step, proof=proof, entry=root, table=tables[root], inputs=[{"int": 0}])
            return tr.authenticate_call(t, binding, {step}, ids, objects.__getitem__, records), ids

        actual, expected = authenticate()
        self.assertEqual(actual, expected)
        for derived in (False, True):
            with self.subTest(derived=derived):
                actual, expected = authenticate(family=True, derived=derived)
                self.assertEqual(actual, expected)
                with self.assertRaisesRegex(ValueError, "incorrect executable role"):
                    authenticate("predicate", family=True, derived=derived)
        with self.assertRaisesRegex(ValueError, "wrong derivation schema"):
            authenticate("no_derivation", family=True, derived=True)
        for change, reason in (("projection", "wrong executable declaration role"),
                               ("ordinary_row", "invalid proof membership"),
                               ("no_links", "incorrect executable role"),
                               ("commands", "incomplete checked module"),
                               ("no_recursor", "incomplete logical family"),
                               ("no_family", "incomplete logical family")):
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, reason):
                authenticate(change, family=True)
        for change, reason in (("missing", "inexact natural program closure"),
                               ("extra", "inexact natural program closure"),
                               ("stale", "stale or detached checked program member"),
                               ("foreign", "invalid proof membership"),
                               ("omitted", "missing executable proof row"),
                               ("changed_type", "expected an exact unary scalar table"),
                               ("changed_edge", "different local natural dependencies"),
                               ("detached", "missing or reused agreement table"),
                               ("no_statement", "invalid proof membership"),
                               ("assumption", "invalid recorded assumptions"),
                               ("duplicate_member", "duplicate, stale or detached checked program member"),
                               ("duplicate_row", "invalid proof membership"),
                               ("duplicate_output", "duplicate application evidence"),
                               ("reused_table", "missing or reused agreement table"),
                               ("orphan_table", "agreement without a kernel declaration"),
                               ("imports", "different checked imports"),
                               ("short_export", "invalid proof term coverage"),
                               ("missing_export", "invalid proof term coverage"),
                               ("truncated_export", "invalid proof term coverage")):
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, reason):
                authenticate(change)

    def test_pinned_helper_application(self):
        t, source, (root, middle, leaf), records, canonical = self.helper_program()
        batch = dict(tasks=[t])
        proof, names = tr.render_linked(batch, records, canonical, compiler_operands=True)
        with self.assertRaisesRegex(ValueError, "call-free"):
            tr.render_linked(batch, records, canonical, unary_nat_head=True)
        for label in ("helperSource1", "helperSource2", "helperIR1", "helperIR2", "helperSignature1",
                      "helperSignature2", "bytes1", "bytes2", "allFuel",
                      "compilerArguments", "invocation", "prepared", "boundForAll"):
            self.assertIn("Expected_x." + label, names)
        with self.assertRaisesRegex(ValueError, "missing or foreign natural helper"):
            tr.render_linked(batch, {k: records[k] for k in (root, middle)}, {k: canonical[k] for k in (root, middle)})
        with self.assertRaisesRegex(ValueError, "missing linked obligations or canonical evidence"):
            tr.render_linked(batch, records, {k: canonical[k] for k in (root, middle)})
        altered = deepcopy(records)
        altered[leaf]["defn"]["body"]["fn"]["body"] = {"app": [{"ref": [middle, []]}, {"var": 0}]}
        with self.assertRaisesRegex(ValueError, "cyclic"):
            tr.render_linked(batch, altered, canonical)
        with self.assertRaisesRegex(ValueError, "unreachable"):
            tr.render_linked(batch, dict(records, extra=records[leaf]), dict(canonical, extra=canonical[leaf]))
        self.assertTrue(tr.replay_scope(batch, False)["diagnosticOnly"])
        marker = b"open Noema Noema.Ingest Noema.Parallel"
        proof = proof.replace(marker, source + marker, 1)
        proof += """
namespace Expected_x
open Noema.Ingest.RecursiveCalls
#guard (LeanElab.Finite.replay slice table).toOption.isSome
#guard operandReports.any fun apps => apps.length == 2
private def rootCall : Bool := Id.run do
  let args := [Api.encValue (input 0)]
  let .ok (some c) := LeanElab.Finite.prepare slice table args | return false
  let .ok reply := LeanElab.Finite.invoke slice table args | return false
  return c.key == key0 && reply.render ==
    (Json.J.obj [("args", .arr args), ("result", Api.encValue (output 9))]).render
#guard rootCall
example (x : Nat) : True := by
  have h0 := congrArg some bytes0
  have h1 := congrArg some bytes1
  have h2 := congrArg some bytes2
  have exactCall := invocation slice h0 h1 h2 x
  have totalCall := allFuel slice h0 h1 h2 x
  fail_if_success have := invocation slice h0 h2 h1 x
  fail_if_success have := allFuel slice h0 h1 h0 x
  let wrongLeaf : Prop := ∀ n : Nat, Call extracted "Probe.bump" [.nat n] (.nat (Probe.forward n))
  let wrongCarrier : Prop := ∃ arg body, extracted.find? (·.name == "Probe.forward") =
    some (.func "Probe.forward" [] [(arg, .int)] .nat body)
  fail_if_success have : wrongLeaf := helperSource1
  fail_if_success have : wrongCarrier := helperIR2
  exact True.intro
end Expected_x
""".encode()
        env = dict(os.environ, LEAN_PATH=str(tr.base.REPO / ".lake/build/lib/lean"))
        result = subprocess.run(["lean", "-t0", "-DwarningAsError=true", "--stdin"],
                                env=env, input=proof, capture_output=True)
        self.assertEqual(result.returncode, 0, (result.stdout + result.stderr).decode("utf8", "replace"))
        tr.audit(result.stdout.decode().splitlines(), names)

    def test_guarded_nat_arguments(self):
        from linked_obligations import _unary_meaning
        x, parent, zero = {"var": 0}, {"var": 1}, self.zero
        condition = {"prim": ["int.eq", [x, zero]]}
        rem = {"prim": ["int.mod", [parent, x]]}
        branch = {"if": [condition, parent, rem]}
        # The original input occurs under one generated let on the right.
        good = {"let": [x, {"let": [parent, branch]}]}
        self.assertIn(".natMod", tr.linked_nat_step(good, {})[1])
        self.assertIn(".mod", _unary_meaning(good))
        # A max in the divisor duplicates its arms in the guard. Only the
        # guard is corrupted here, so checking just the arms misses True == 1.
        def with_max(index):
            le = {"prim": ["int.le", [{"var": index}, zero]]}
            return {"let": [x, {"let": [{"if": [le, zero, parent]}, branch]}]}

        self.assertIn("Eval.max", tr.linked_nat_step(with_max(1), {})[1])
        with self.assertRaises(ValueError):
            tr.linked_nat_step(with_max(True), {})

        def nested(index):
            inner = {"let": [parent, {"let": [{"var": index}, branch]}]}
            return {"let": [x, {"let": [inner, branch]}]}

        self.assertEqual(tr.linked_nat_step(nested(2), {})[1].count(".natMod"), 2)
        self.assertEqual(_unary_meaning(nested(2)).count(".mod"), 2)
        wrong_div = {"if": [condition, zero, {"prim": ["int.div", [x, parent]]}]}
        for changed in [
                nested(0), nested(1),  # either temporary captures the input
                {"let": [x, {"let": [zero, wrong_div]}]},  # unreachable else arm
                {"let": [x, {"let": [{"lit": {"int": -1}}, branch]}]},
                {"let": [{"lit": {"int": 1, "bool": True}}, {"let": [parent, branch]}]},
                {"let": [x, {"let": [x, branch]}]},  # captured left operand
                {"if": [condition, parent, rem]},     # temporaries missing
                {"let": [x, {"let": [parent, {"if": [condition, zero, rem]}]}]},
                {"let": [x, {"let": [parent, {"if": [condition, {"var": True}, rem]}]}]},
                {"let": [x, {"let": [parent, {"if": [condition, parent,
                                                       {"prim": ["int.mod", [x, parent]]}]}]}]},
                {"let": [x, {"let": [parent, {"if": [{"prim": ["int.eq", [parent, zero]]},
                                                       parent, rem]}]}]}]:
            with self.subTest(changed=changed):
                with self.assertRaises(ValueError):
                    tr.linked_nat_step(changed, {})
                with self.assertRaises(ValueError):
                    _unary_meaning(changed)

    def test_binary_natural_input_rows(self):
        from unittest.mock import patch
        blob = b"def Probe.difference (x y : Nat) := x - y\n"
        task = dict(self.batch["tasks"][0], name="Probe.difference", path="Init.lean",
                    sha256=tr.digest(blob), domain=["Nat", "Nat"], spec="Truncated difference")

        def validate(rows):
            batch = dict(commit="0" * 40, root="ingest.root:p:" + "1" * 40 + ":" + "2" * 64,
                         tasks=[dict(task, inputs=rows)])
            with patch.object(tr.base, "git", side_effect=[b"1" * 40, blob]):
                return tr.base.validate(batch)

        valid = [[4, 3], [0, 0], [3, 4]]
        self.assertEqual(validate(valid)["tasks"][0]["inputs"], valid)
        # The first sample alone reaches the RPC. Every other row must
        # satisfy exactly the same arity and nonnegative source carriers.
        for bad in (0, [], [4], [4, 3, 2], [[4, 3]], [True, 3], [4, False], [-1, 3], [4, -1]):
            for rows in ([bad], [[4, 3], bad]):
                with self.subTest(rows=rows), self.assertRaisesRegex(
                        ValueError, "incorrect argument count|invalid integer or natural number"):
                    validate(rows)

    def test_binary_natural_application(self):
        from unittest.mock import patch
        t = dict(self.batch["tasks"][0], name="Probe.difference", path="Init.lean",
                 domain=["Nat", "Nat"], inputs=[[4, 3]])
        batch = dict(tasks=[t])
        key = self.prefix + t["name"]
        arrow = {"arrow": ["int", [], "int"]}
        a, b = {"var": 1}, {"var": 0}
        sub = {"if": [{"prim": ["int.le", [a, b]]}, self.zero, {"prim": ["int.sub", [a, b]]}]}
        body = {"let": [{"var": 2}, {"let": [{"var": 1}, sub]}]}
        inner = {"fn": dict(dom="int", eff=[], cod="int", body=body)}
        outer = {"fn": dict(dom="int", eff=[], cod=arrow, body=inner)}
        records = {key: {"defn": dict(params=0, ty={"arrow": ["int", [], arrow]}, body=outer)}}
        raw = bytes([2, 0, 6, 0, 0, 6, 0, 0, 0, 2, 0, 0, 6, 0, 0, 0, 2, 0, 0, 0,
                     4, 0, 2, 4, 0, 1, 9, 8, 7, 2, 0, 1, 0, 0, 1, 0, 0, 0, 8, 1, 2, 0, 1, 0, 0])
        canonical = {key: raw}
        proof, names = tr.generate(batch, records, True, canonical)
        self.assertFalse(tr.linked_batch(batch, False))
        self.assertTrue(tr.linked_batch(batch, True))
        expected = ["binaryMeaning", "binaryHead", "irSignature", "source", "prepared",
                    "invocation", "boundForAll", "allFuel", "orderedArguments"]
        self.assertTrue(all("Expected_x." + label in names for label in expected))
        self.assertIn("LeanElab.Finite.prepare_binaryNat", names)
        self.assertEqual((proof, names), tr.generate(dict(tasks=[dict(t, inputs=[[0, 0]])]),
                                                    records, True, canonical))
        table = ("lean.checked.ScalarBody", 0, [t["name"], key, ["Nat"] * 3, tr.digest(raw)])
        tr.check_application_table(t, key, tr.digest(raw), table)
        for carriers in (["Nat"] * 2, ["Nat"] * 4, ["Nat", "Nat", "Int"], ["Int", "Nat", "Nat"]):
            forged = deepcopy(table)
            forged[2][2] = carriers
            with self.assertRaisesRegex(ValueError, "binary natural table"):
                tr.check_application_table(t, key, tr.digest(raw), forged)
        with patch.object(tr, "render_linked", return_value=(proof, [n for n in names if not n.endswith(".binaryHead")])), \
                self.assertRaisesRegex(ValueError, "missing binary natural application"):
            tr.verify(batch, records, True, canonical)
        for expr in ({"var": 1}, {"var": 3}, {"var": False}, {"var": 4}, {"ref": [key, []]},
                     {"prim": ["int.sub", [{"var": 2}, {"var": 0}]]}):
            bad = deepcopy(records)
            bad[key]["defn"]["body"]["fn"]["body"]["fn"]["body"] = expr
            with self.subTest(expr=expr), self.assertRaises(ValueError):
                tr.render_linked(batch, bad, canonical)
        args = [tr.base.wire("Nat", i, self.prefix) for i in (4, 3)]
        report = dict(kernelBodies=[dict(module="Init", sourceLF=t["sha256"],
                      definitions=[dict(name=t["name"], executableAgreement=True)])])
        binding = dict(step="step", proof="lean.proof.checked:" + "a" * 64,
                       table="lean.calls:" + "b" * 64, entry=key, inputs=args)
        row = dict(agreement="kernelDefEq", domains=["Nat", "Nat"], returns="Nat",
                   applicationBinding=binding, invocation=dict(args=args, result={"int": 1}))
        self.assertEqual(tr.catalog_call(t, report, row, args)["result"], 1)
        with self.assertRaisesRegex(ValueError, "different binary natural application operands"):
            tr.catalog_call(dict(t, inputs=[[3, 4]]), report, row, args)
        for forged in (dict(row, domains=["Int", "Nat"]), dict(row, domains=["Nat"]),
                       dict(row, applicationBinding=dict(binding, inputs=args[::-1])),
                       dict(row, invocation=dict(args=args[::-1], result={"int": 1}))):
            with self.assertRaises(ValueError):
                tr.catalog_call(t, report, forged, args)
        # One batch with a unary leaf, a binary leaf and a curried binary
        # root. The first operand includes a nested call and the second is
        # arithmetic in the caller's environment.
        from inventory_store import string
        bump = dict(t, id="u", name="Probe.increment", domain="Nat", inputs=[4])
        outer = dict(t, id="c", name="Probe.composed")
        unary, root = [self.prefix + task["name"] for task in (bump, outer)]
        inc = {"prim": ["int.add", [{"var": 0}, {"lit": {"int": 3}}]]}
        records[unary] = {"defn": dict(params=0, ty=arrow, body={"fn": dict(
            dom="int", eff=[], cod="int", body=inc)})}
        canonical[unary] = bytes([2, 0, 6, 0, 0, 0, 2, 0, 0, 0, 8, 0, 2, 0, 0, 1, 0, 0, 3])
        first = {"app": [{"ref": [unary, []]}, {"var": 2}]}
        second = {"prim": ["int.mul", [{"var": 0}, {"lit": {"int": 2}}]]}
        records[root] = deepcopy(records[key])
        root_fn = records[root]["defn"]["body"]["fn"]["body"]["fn"]
        root_fn["body"] = {"app": [{"app": [{"ref": [key, []]}, first]}, second]}
        canonical[root] = (raw[:20] + bytes([3, 3, 5]) + string(key) +
                           bytes([0, 3, 5]) + string(unary) + bytes([0, 0, 2, 8, 2, 2, 0, 0, 1, 0, 0, 2]))
        mixed = dict(tasks=[t, bump, outer])
        with self.assertRaisesRegex(ValueError, "catalog calls"):
            tr.render_verification(mixed, records, True, canonical, signed_nat=True)
        proof, names = tr.render_linked(mixed, records, canonical, signed_nat=True)
        for label in ("binaryCalls", "binaryHead", "helperSource1", "helperSource2",
                      "orderedArguments", "invocation", "boundForAll"):
            self.assertIn("Expected_c." + label, names)
        for task in mixed["tasks"]:
            for label in ("natCoverage", "signedIR0", "signedMachine", "signedAgreement"):
                self.assertIn("Expected_" + task["id"] + "." + label, names)
        for target, arg in ((key, first), (unary, second)):
            changed = deepcopy(records)
            changed_fn = changed[root]["defn"]["body"]["fn"]["body"]["fn"]
            changed_fn["body"] = ({"app": [{"ref": [target, []]}, arg]} if target == key else
                                  {"app": [{"app": [{"ref": [target, []]}, first]}, arg]})
            with self.assertRaisesRegex(ValueError, "wrong natural helper arity"):
                tr.render_linked(mixed, changed, canonical)
        proof = proof.replace(b"open Noema Noema.Ingest Noema.Parallel",
                              b"def Probe.difference (x y : Nat) := x - y\n"
                              b"def Probe.increment (x : Nat) := x + 3\n"
                              b"def Probe.composed (x y : Nat) := Probe.difference (Probe.increment x) (y * 2)\n"
                              b"open Noema Noema.Ingest Noema.Parallel")
        proof += """
namespace Expected_c
example : signedFn0 (-4) (-3) = 5 := by decide
example : signedFn0 (-4) 3 = 0 := by decide
example : signedFn0 4 (-3) = 13 := by decide
example : signedFn0 (-3) (-4) ≠ signedFn0 (-4) (-3) := by decide
example (live : Snapshot) (h0 : (live.get? key0).map Canon.encObject = some raw0)
    (h1 : (live.get? key1).map Canon.encObject = some raw1)
    (h2 : (live.get? key2).map Canon.encObject = some raw2) :
    ¬ ApplicationTransport.Head (headSide live) "Probe.composed"
      (.arrow .nat (.arrow .nat .nat)) (fun x y => Probe.difference (y * 2) (Probe.increment x)) := by
  intro swapped
  fail_if_success have := binaryHead live h0 h2 h1
  have eq := (binaryHead live h0 h1 h2).unique swapped
  exact (by decide : (1 : Nat) ≠ 0) (congrFun (congrFun eq 4) 3)
end Expected_c
namespace Expected_x
example : signedFn0 (-1) (-3) = 2 := by decide
example : signedFn0 (-3) (-1) = 0 := by decide
example (live : Snapshot) (h : (live.get? key0).map Canon.encObject = some raw0) :
    ¬ ApplicationTransport.Head (headSide live) "Probe.difference"
      (.arrow .nat (.arrow .nat .nat)) (fun x y => y - x) := by
  intro swapped
  have eq := (binaryHead live h).unique swapped
  exact (by decide : (1 : Nat) ≠ 0) (congrFun (congrFun eq 4) 3)
example : True := by
  fail_if_success have : ∃ a b body, extracted =
    [.func "Probe.difference" [] [(a, .int), (b, .nat)] .nat body] := irSignature
  exact True.intro
end Expected_x
""".encode()
        env = dict(os.environ, LEAN_PATH=str(tr.base.REPO / ".lake/build/lib/lean"))
        result = subprocess.run(["lean", "-t0", "-DwarningAsError=true", "--stdin"],
                                env=env, input=proof, capture_output=True)
        self.assertEqual(result.returncode, 0, (result.stdout + result.stderr).decode("utf8", "replace"))
        tr.audit(result.stdout.decode().splitlines(), names)

    def test_pinned_unary_nat_head(self):
        from unittest.mock import patch
        t = dict(self.batch["tasks"][0], path="Init.lean")
        batch = dict(tasks=[t])
        key = self.prefix + t["name"]
        records = {key: self.records[key]}
        canonical = {key: bytes([2, 0, 6, 0, 0, 0, 2, 0, 0, 0, 8, 0, 2, 8, 2, 2, 0, 0, 0, 0, 1, 0, 0, 1])}
        ordinary, labels = tr.render_linked(batch, records, canonical)
        self.assertNotIn("Expected_x.unaryHead", labels)
        with self.assertRaisesRegex(ValueError, "pinned extraction"):
            tr.verify(batch, records, True, unary_nat_head=True)
        with self.assertRaisesRegex(ValueError, "pinned extraction"):
            tr.generate(batch, records, False, canonical, unary_nat_head=True)
        with self.assertRaisesRegex(ValueError, "Nat to Nat"):
            tr.render_linked(dict(tasks=[dict(t, domain="Int")]), records, canonical, unary_nat_head=True)
        with patch.object(tr, "render_linked", return_value=(ordinary, labels)), \
                self.assertRaisesRegex(ValueError, "missing unary Nat head theorem"):
            tr.verify(batch, records, True, canonical, unary_nat_head=True)
        # Round up to a multiple of eight, saturate at zero, then take a
        # remainder with the original input, including its zero-divisor case.
        guarded = dict(t, id="g", name="Probe.guarded")
        guarded_key = self.prefix + guarded["name"]
        first, second, zero = {"var": 1}, {"var": 0}, self.zero
        le = {"prim": ["int.le", [first, second]]}
        eq = {"prim": ["int.eq", [second, zero]]}
        eight = {"lit": {"int": 8}}
        plus = {"prim": ["int.add", [second, {"lit": {"int": 7}}]]}
        div = {"if": [eq, zero, {"prim": ["int.div", [first, second]]}]}
        rounded = {"prim": ["int.mul", [{"let": [plus, {"let": [eight, div]}]}, eight]]}
        sub = {"if": [le, zero, {"prim": ["int.sub", [first, second]]}]}
        less = {"let": [rounded, {"let": [{"lit": {"int": 1}}, sub]}]}
        rem = {"if": [eq, first, {"prim": ["int.mod", [first, second]]}]}
        records[guarded_key] = deepcopy(records[key])
        records[guarded_key]["defn"]["body"]["fn"]["body"] = {"let": [less, {"let": [first, rem]}]}
        canonical[guarded_key] = bytes([
            2, 0, 6, 0, 0, 0, 2, 0, 0, 0, 4, 4, 8, 2, 2, 4, 8, 0, 2, 0, 0, 1, 0, 0, 7,
            4, 1, 0, 0, 8, 9, 8, 8, 2, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 8, 3, 2, 0, 1, 0, 0, 1, 0, 0, 8,
            4, 1, 0, 0, 1, 9, 8, 7, 2, 0, 1, 0, 0, 1, 0, 0, 0, 8, 1, 2, 0, 1, 0, 0,
            4, 0, 1, 9, 8, 8, 2, 0, 0, 1, 0, 0, 0, 0, 1, 8, 4, 2, 0, 1, 0, 0])
        # 3 % (x - x) keeps the nonzero dividend. The two x occurrences
        # under the outer let have distinct indices. x / 0 contributes zero.
        boundary = dict(t, id="z", name="Probe.boundary")
        boundary_key = self.prefix + boundary["name"]
        difference = {"let": [first, {"let": [{"var": 2}, sub]}]}
        remainder = {"let": [{"lit": {"int": 3}}, {"let": [difference, rem]}]}
        quotient = {"let": [second, {"let": [zero, div]}]}
        records[boundary_key] = deepcopy(records[key])
        records[boundary_key]["defn"]["body"]["fn"]["body"] = {"prim": ["int.add", [remainder, quotient]]}
        canonical[boundary_key] = bytes([
            2, 0, 6, 0, 0, 0, 2, 0, 0, 0, 8, 0, 2,
            4, 1, 0, 0, 3, 4, 4, 0, 1, 4, 0, 2,
            9, 8, 7, 2, 0, 1, 0, 0, 1, 0, 0, 0, 8, 1, 2, 0, 1, 0, 0,
            9, 8, 8, 2, 0, 0, 1, 0, 0, 0, 0, 1, 8, 4, 2, 0, 1, 0, 0,
            4, 0, 0, 4, 1, 0, 0, 0,
            9, 8, 8, 2, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 8, 3, 2, 0, 1, 0, 0])
        batch = dict(tasks=[t, guarded, boundary])
        proof, names = tr.generate(batch, records, True, canonical, unary_nat_head=True)
        self.assertTrue(set(labels) <= set(names))
        self.assertIn("Expected_x.unaryMeaning", names)
        self.assertIn("Expected_x.unaryHead", names)
        self.assertIn("Expected_g.unaryHead", names)
        self.assertIn("Expected_g.invocation", names)
        self.assertIn("Expected_z.unaryHead", names)
        self.assertIn("Expected_z.invocation", names)
        self.assertEqual((proof, names), tr.render_linked(dict(tasks=[dict(t, inputs=[0]), guarded, boundary]),
                                                         records, canonical, unary_nat_head=True))
        proof = proof.replace(b"open Noema Noema.Ingest Noema.Parallel",
                              b"def Probe.polynomial (x : Nat) := x * x + 1\n"
                              b"def Probe.guarded (x : Nat) := ((x + 7) / 8 * 8 - 1) % x\n"
                              b"def Probe.boundary (x : Nat) := 3 % (x - x) + x / 0\n"
                              b"example (x : Nat) : Probe.boundary x = 3 := by simp [Probe.boundary]\n"
                              b"open Noema Noema.Ingest Noema.Parallel")
        proof += """
namespace Expected_x
def stale : Snapshot := Snapshot.ofList
  [(key0, .defn ⟨0, .arrow .int [] .int, .fn .int [] .int (.lit (.int 1))⟩)]
#guard (stale.get? key0).map Canon.encObject != some raw0
example : ¬ ApplicationTransport.Head (headSide slice) "Probe.polynomial"
    (.arrow .nat .nat) (fun _ => 1) := by
  have pin : (slice.get? key0).map Canon.encObject = some raw0 := by
    rw [show slice.get? key0 = some (.defn decl0) from rfl]
    exact congrArg some bytes0
  have good := unaryHead slice pin
  fail_if_success have := unaryHead stale pin
  let wrongCarrier : Prop := ∃ arg body, extracted =
    [.func "Probe.polynomial" [] [(arg, .int)] .int body]
  fail_if_success have : wrongCarrier := irSignature
  -- The constant agrees at zero. An all-input head distinguishes it at one.
  intro other
  exact (by decide : (2 : Nat) ≠ 1) (congrFun (good.unique other) 1)
end Expected_x
""".encode()
        env = dict(os.environ, LEAN_PATH=str(tr.base.REPO / ".lake/build/lib/lean"))
        result = subprocess.run(["lean", "-t0", "-DwarningAsError=true", "--stdin"],
                                env=env, input=proof, capture_output=True)
        self.assertEqual(result.returncode, 0, (result.stdout + result.stderr).decode("utf8", "replace"))
        tr.audit(result.stdout.decode().splitlines(), names)

    def test_pinned_natural_application(self):
        t = dict(self.batch["tasks"][0], path="Init.lean")
        batch = dict(tasks=[t])
        key = self.prefix + t["name"]
        records = {key: self.records[key]}
        raw = bytes([2, 0, 6, 0, 0, 0, 2, 0, 0, 0, 8, 0, 2, 8, 2, 2, 0, 0, 0, 0, 1, 0, 0, 1])
        canonical = {key: raw}
        self.assertFalse(tr.linked_batch(batch, False))
        self.assertTrue(tr.linked_batch(batch, True))
        table = ("lean.checked.ScalarBody", 0, [t["name"], key, ["Nat", "Nat"], tr.digest(raw)])
        tr.check_application_table(t, key, tr.digest(raw), table)
        with self.assertRaisesRegex(ValueError, "unary scalar table"):
            tr.check_application_table(dict(t, domain="Int"), key, tr.digest(raw), table)
        for index, replacement in enumerate(["Other", key + "x", ["Nat", "Int"], "0" * 64]):
            forged = deepcopy(table)
            forged[2][index] = replacement
            with self.assertRaisesRegex(ValueError, "unary scalar table"):
                tr.check_application_table(t, key, tr.digest(raw), forged)
        with self.assertRaisesRegex(ValueError, "scalar application carrier"):
            tr.catalog_call(t, dict(kernelBodies=[dict(module=t["module"], sourceLF=t["sha256"],
                            definitions=[dict(name=t["name"], executableAgreement=True)])]),
                            dict(agreement="kernelDefEq", domains=["Int"], returns="Nat"), [{"int": 0}])
        with self.assertRaisesRegex(ValueError, "canonical"):
            tr.verify(batch, records, True, {})
        foreign = deepcopy(records)
        foreign[key]["defn"]["body"]["fn"]["body"] = {"ref": [key + "x", []]}
        with self.assertRaisesRegex(ValueError, "natural helper"):
            tr.render_linked(batch, foreign, canonical)
        for body in [{"let": [{"var": 0}, {"var": 0}]},
                     {"prim": ["int.sub", [{"var": 0}, self.zero]]}]:
            foreign[key]["defn"]["body"]["fn"]["body"] = body
            with self.assertRaisesRegex(ValueError, "unsupported pinned natural expression"):
                tr.render_linked(batch, foreign, canonical)
        # Exercise a genuine conditional through extraction, canonical lookup,
        # ordered uses, and the independently generated invocation theorem.
        maximum = dict(t, id="m", name="Probe.maximum")
        max_key = self.prefix + maximum["name"]
        maximum_body = deepcopy(records[key])
        x, one = {"var": 0}, {"lit": {"int": 1}}
        maximum_body["defn"]["body"]["fn"]["body"] = {"if": [{"prim": ["int.le", [x, one]]}, one, x]}
        max_raw = bytes([2, 0, 6, 0, 0, 0, 2, 0, 0, 0, 9, 8, 7, 2, 0, 0,
                         1, 0, 0, 1, 1, 0, 0, 1, 0, 0])
        with self.assertRaisesRegex(ValueError, "unary Nat head requires"):
            tr.render_linked(dict(tasks=[maximum]), {max_key: maximum_body}, {max_key: max_raw},
                             unary_nat_head=True)
        proof, names = tr.render_linked(dict(tasks=[t, maximum]), {**records, max_key: maximum_body},
                                        {**canonical, max_key: max_raw}, compiler_operands=True)
        self.assertIn("LeanElab.CallOperands.linked", names)
        self.assertIn("Expected_x.compilerArguments", names)
        self.assertIn("Expected_m.compilerArguments", names)
        # Both declarations contain primitives but no direct helper calls.
        evidence = tr.argument_evidence(names, compiler_operands=True)
        self.assertEqual(set(evidence), {"Expected_x.compilerArguments", "Expected_m.compilerArguments"})
        for scope in evidence.values():
            self.assertIn("Direct helper calls only", scope)
            self.assertIn("call list may be empty", scope)
            self.assertIn("excludes binding values and surrounding computation", scope)
        self.assertEqual(set(tr.argument_evidence(names, compiler_operands=False)),
                         {"Expected_x.orderedArguments", "Expected_m.orderedArguments"})
        self.assertIn("Expected_m.orderedUses", names)
        self.assertIn("Expected_m.orderedArguments", names)
        self.assertIn("Expected_m.invocation", names)
        self.assertIn("Expected_x.irSignature", names)
        self.assertIn("Expected_x.orderedUses", names)
        self.assertIn("Expected_x.orderedArguments", names)
        self.assertIn("Expected_x.boundForAll", names)
        self.assertIn("Expected_x.prepared", names)
        self.assertNotIn("Expected_x.coverage", names)  # typed integers include negative values
        self.assertIn(tr.digest(raw).encode(), proof)
        proof = proof.replace(b"open Noema Noema.Ingest Noema.Parallel",
                              b"def Probe.polynomial (x : Nat) := x * x + 1\n"
                              b"def Probe.maximum (x : Nat) := if x <= 1 then 1 else x\n"
                              b"open Noema Noema.Ingest Noema.Parallel")
        proof += """
#guard (LeanElab.Finite.replay Expected_m.slice Expected_m.table).toOption.isSome
#guard Expected_m.operandReports.map List.length == [0]
-- Negative integers are valid wire values, but they cannot represent a Nat.
#guard match LeanElab.Finite.prepare Expected_m.slice Expected_m.table [Api.encLit (.int (-1))] with
  | .error "argument 0 could be outside the Lean natural number domain" => true
  | _ => false
-- Use the same lowering on a conditional with real helper references.
-- The test observes both branches, even though any one run selects only one.
def Probe.bump (x : Nat) := x + 2
def Probe.branch (x : Nat) :=
  cond (Nat.ble (Probe.bump x) (Probe.polynomial x)) (Probe.polynomial x) (Probe.bump x)
namespace BranchUses
open CallOccurrences
def ds : List IngestDecl := extract_closure% Probe.branch
def compiler : Compiler := compiler_uses% Probe.branch
def live := Snapshot.ofList ((translate "branch" ds).toOption.getD [])
def rows := (inventory "branch" ds compiler live).getD []
example : Forall2 (Corresponds "branch" ds compiler live) ds rows :=
  (reconcile_sound (s := live) (fun _ _ h => h)
    (show reconcile "branch" ds compiler live rows = true from rfl)).2.2.2
#guard rows.any fun r =>
  r.caller == "branch.Probe.branch" &&
    r.source.map Prod.snd == ["Probe.bump", "Probe.polynomial", "Probe.polynomial", "Probe.bump"] &&
    r.stored.map Prod.fst == [[2,5,8,0,0], [2,5,8,1,0], [2,6,0], [2,7,0]]
-- Retain valid source routes but swap the two branches, or drop the final
-- reference whose target already appears in the guard. Recomputing the
-- report must reject each altered observation.
def changeTargets (f : List String → List String) : Compiler :=
  compiler.map fun (n, sites) => (n, (sites.map Prod.fst).zip (f (sites.map Prod.snd)))
#guard (inventory "branch" ds (changeTargets fun ks => ks.take 2 ++ (ks.drop 2).reverse) live).isNone
#guard (inventory "branch" ds (changeTargets fun ks => ks.take 3) live).isNone
end BranchUses
open Expected_x
def stale : Snapshot := Snapshot.ofList
  [(key0, .defn ⟨0, .arrow .int [] .int, .fn .int [] .int (.lit (.int 1))⟩)]
#guard (LeanElab.Finite.replay slice table).toOption.isSome
#guard (LeanElab.Finite.replay stale table).toOption.isNone
#guard (stale.get? key0).map Canon.encObject != some raw0
def largeArgs := [Api.encValue (input (2^4096))]
#guard (LeanElab.Finite.prepare slice table largeArgs).toOption.join.isSome
#guard match LeanElab.Finite.invoke slice table largeArgs with
  | .error "checked call exceeded the execution bound" => true
  | _ => false
example : True := by
  have pin : (slice.get? key0).map Canon.encObject = some raw0 := by
    rw [show slice.get? key0 = some (.defn decl0) from rfl]
    exact congrArg some bytes0
  have preparedAll := Expected_x.prepared slice pin
  have invokedAll := Expected_x.invocation slice pin
  fail_if_success have := Expected_x.invocation stale pin
  have operands := Expected_x.orderedArguments slice pin
  fail_if_success have := Expected_x.orderedArguments stale pin
  have compilerArgs := Expected_x.compilerArguments slice pin
  fail_if_success have := Expected_x.compilerArguments stale pin
  -- Elaborate the hostile propositions outside fail_if_success. Only a
  -- failure to supply the claimed proof can count as a rejection.
  let wrongTy : Prop := ∃ arg body, extracted =
    [.func "Probe.polynomial" [] [(arg, .int)] .int body]
  let wrongArgs : Prop := (n : Nat) → LeanElab.Finite.prepare slice table [Api.encValue (input n)] =
    .ok (some ⟨key0, [input (n+1)], .int, none⟩)
  let allRefused : Prop := (n : Nat) → LeanElab.Finite.invoke slice table [Api.encValue (input n)] =
    .error "checked call exceeded the execution bound"
  let wrongResult : Prop := (n : Nat) → LeanElab.Finite.invoke slice table [Api.encValue (input n)] =
    (match LeanElab.BoundedEval.run slice.toProgram (intended n) with
    | none => .error "checked call exceeded the execution bound"
    | some _ => .ok (.obj [("args", .arr [Api.encValue (input n)]),
        ("result", Api.encValue (output (Probe.polynomial n + 1)))]))
  let wrongDomain : Prop := (n : Int) → Application.Returns slice.toProgram (intended n.toNat)
    (output (Probe.polynomial n.toNat))
  fail_if_success have : wrongTy := Expected_x.irSignature
  fail_if_success have : wrongArgs := preparedAll
  fail_if_success have : allRefused := invokedAll
  fail_if_success have : wrongResult := invokedAll
  fail_if_success have : wrongDomain := Expected_x.allFuel slice pin
  exact True.intro
""".encode()
        env = dict(os.environ, LEAN_PATH=str(tr.base.REPO / ".lake/build/lib/lean"))
        result = subprocess.run(["lean", "-t0", "-DwarningAsError=true", "--stdin"],
                                env=env, input=proof, capture_output=True)
        self.assertEqual(result.returncode, 0, (result.stdout + result.stderr).decode("utf8", "replace"))
        tr.audit(result.stdout.decode().splitlines(), names)

    def test_linked_arithmetic_with_shadowing(self):
        source = r"""import Noema.Ingest.LinkedTranslation
open Noema Noema.Ingest
def arithmetic : IngestTerm :=
  .letE "x" (.prim "Nat.mul" [.var "x", .var "x"])
    (.prim "Nat.mod" [.prim "Nat.div" [.prim "Nat.add" [.var "x", .natLit 1], .var "y"],
      .prim "Nat.sub" [.var "x", .var "y"]])
theorem allInputs :
    ∃ es, translate "any" [.func "entry" [] [("x", .nat), ("y", .nat)] .nat arithmetic] = .ok es ∧
      ∀ n m, ∃ fuel, (run (Snapshot.ofList es).toProgram fuel
        (callConfig (objId "any" "entry") [natValue n, natValue m])).1 =
          .value (natValue (((n*n+1)/m)%(n*n-m))) := by
  apply translate_nat_binary "any" "entry" "x" "y" arithmetic
    (fun n m => ((n*n+1)/m)%(n*n-m)) (by decide)
  intro n m
  unfold arithmetic
  exact .letE (m := n*n)
    (.mul (.var rfl (by decide)) (.var rfl (by decide)))
    (.mod (.div (.add (.var rfl (by decide)) .natLit) (.var rfl (by decide)))
      (.sub (.var rfl (by decide)) (.var rfl (by decide))))
#print axioms allInputs
"""
        env = dict(os.environ, LEAN_PATH=str(tr.base.REPO / ".lake/build/lib/lean"))
        p = subprocess.run(["lean", "-t0", "-DwarningAsError=true", "--stdin"],
                           env=env, input=source.encode(), capture_output=True)
        self.assertEqual(p.returncode, 0, (p.stdout + p.stderr).decode("utf8", "replace"))
        tr.audit(p.stdout.decode().splitlines(), ["allInputs"])

    def test_all_inputs_without_examples(self):
        proof = kernel(self.batch, self.records)
        self.assertIn(b"theorem stored (x : Nat)", proof)
        self.assertIn(b"theorem stored (xs : List Nat)", proof)
        self.assertIn(b"theorem bounded", proof)
        changed = deepcopy(self.batch)
        for t in changed["tasks"]:
            t.update(inputs=[0], spec="irrelevant")
        self.assertEqual(tr.generate(self.batch, self.records), tr.generate(changed, self.records))

    def test_rejects_restriction_to_coercible_inputs(self):
        self.batch["tasks"][0]["name"] = "Probe.restricted"
        self.records[self.prefix + "Probe.restricted"] = self.records.pop(self.prefix + "Probe.polynomial")
        with self.assertRaisesRegex(ValueError, "Type mismatch"):
            kernel(self.batch, self.records)

    def test_kernel_rejects_incorrect_base_case(self):
        self.zero["lit"]["int"] = 1
        with self.assertRaisesRegex(ValueError, "error:"):
            kernel(self.batch, self.records)

    def test_unproved_dependency_is_refused(self):
        self.callback["app"][0]["ref"][0] = self.prefix + "other"
        with self.assertRaisesRegex(ValueError, "dependency"):
            tr.generate(self.batch, self.records)

    def test_bad_proof_evidence(self):
        with self.assertRaisesRegex(ValueError, "assumptions"):
            tr.audit(["'t' depends on axioms: [sorryAx]"], ["t"])
        with self.assertRaisesRegex(ValueError, "incomplete"):
            tr.audit([], ["t"])
        with self.assertRaisesRegex(ValueError, "symbol"):
            tr.quote({"ref": ['bad"\n#eval 0', []]})


class MutualRecursion(unittest.TestCase):
    traversal_axioms = [
        "Traversal." + name
        for name in ("linked", "verified", "stored", "layouts", "replayed", "uniqueOutput", "inLargerStore")
    ]

    def test_live_traversal(self):
        checks = {
            "CheckSparseCases": [],
            "CheckLiteralCases": [],
            "CheckMutualGroup": [],
            "CheckMutualCalls": [],
            "CheckAppendSemantics": [
                "Noema.Ingest.RecursiveCalls." + name
                for name in ("append_apply", "ev_list_append", "append_run")
            ],
            "CheckMutualTraversal": self.traversal_axioms,
        }
        env = dict(os.environ, LEAN_PATH=str(tr.base.REPO / ".lake/build/lib/lean"))
        for script, names in checks.items():
            with self.subTest(script=script):
                p = subprocess.run(
                    ["lean", "-DwarningAsError=true", f"scripts/{script}.lean"],
                    env=env, cwd=tr.base.REPO, capture_output=True, encoding="utf8",
                )
                self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
                if names:
                    tr.audit(p.stdout.splitlines(), names)

    def test_sqlite_readback(self):
        self.check_readback("IngestTy.refs", "Traversal", "CheckMutualTraversal")

    def test_term_traversal(self):
        self.check_readback("IngestTerm.refs", "TermTraversal", "CheckTermTraversal")

    def check_readback(self, root, namespace, proof_module):
        # Lean reifies the returned data. No object text is spliced into proof source.
        repo = tr.base.REPO
        env = dict(os.environ, LEAN_PATH=str(repo / ".lake/build/lib/lean"))
        cli = repo / ".lake/build/bin" / ("noema.exe" if os.name == "nt" else "noema")

        def lean(src, *, reject=False):
            result = subprocess.run(
                ["lean", "-DwarningAsError=true", "--stdin"], input=src.encode(),
                cwd=repo, env=env, capture_output=True,
            )
            if reject:
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(b"retrieved = TermTraversal.entries", result.stdout + result.stderr)
            else:
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            return result.stdout.decode()

        exported = json.loads(lean(f"""
import Noema.Api.Codec
import LeanElab.MutualExtract
open Noema Noema.Ingest
run_meta do
  let es ← LeanElab.MutualGroup.extract ``{root} "grp"
  let pairs := es.map fun (k,v) => Json.J.arr [.str k, Api.encObject v]
  IO.println (Json.J.arr pairs).render
"""))
        with tempfile.TemporaryDirectory() as temp:
            database = Path(temp) / "mutual.db"
            env["LEAN_PATH"] += os.pathsep + temp
            if namespace == "TermTraversal":
                # Build the script imports under a fresh root; never use a stale
                # proof from a previous run or add these fixtures to the library.
                modules = {
                    "CheckMutualTraversal": self.traversal_axioms,
                    "CheckArrayRefCases": [],
                    "CheckTermTraversal": [
                        "ArrayRefCases.ev_refs", "TermTraversal.layouts",
                        "TermTraversal.reject_substitution", "TermTraversal.complete",
                        "TermTraversal.linked", "TermTraversal.inLargerStore", "TermTraversal.verified",
                    ],
                    "CheckTermConsumer": [
                        "TermTraversal.closed_in_store", "TermTraversal.first_pass",
                        "TermTraversal.first_missing",
                    ],
                    "CheckTraversalEncoding": [
                        "Traversal.encode_injective", "Traversal.encodeList_injective",
                        "TermTraversal.encode_injective", "TermTraversal.alts_injective",
                        "TermTraversal.terms_injective",
                    ],
                }
                for module, names in modules.items():
                    p = subprocess.run(
                        ["lean", "-DwarningAsError=true", "-R", "scripts", "-o",
                         Path(temp) / f"{module}.olean", f"scripts/{module}.lean"],
                        cwd=repo, env=env, capture_output=True, encoding="utf8",
                    )
                    self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
                    if names:
                        tr.audit(p.stdout.splitlines(), names)

            def call(method, **params):
                p = subprocess.run(
                    [cli, "--db", database, "call", method, json.dumps(params, separators=(",", ":"))],
                    cwd=repo, capture_output=True, check=True,
                )
                response = json.loads(p.stdout)
                self.assertIn("result", response)
                return response["result"]

            base = call("rev.get")["rev"]
            tx = call("txn.commit", base=base, ops=[{"put": row} for row in exported])
            self.assertTrue(tx["committed"])
            rows = [[key, call("object.get", rev=tx["rev"], id=key)["object"]] for key, _ in exported]
            path = Path(temp) / "readback.json"
            path.write_text(json.dumps(rows, ensure_ascii=False), encoding="utf8")
            env["NOEMA_MUTUAL_ROWS"] = str(path)
            proof = ("import " + proof_module if namespace == "TermTraversal" else
                     (repo / f"scripts/{proof_module}.lean").read_text(encoding="utf8"))
            readback = "import Noema.Api.Codec\n" + proof + """
open Lean.Elab.Term in
elab "readback%" : term => do
  let some path ← IO.getEnv "NOEMA_MUTUAL_ROWS" | throwError "missing readback"
  let .ok (.arr rows) := Noema.Json.parse (← IO.FS.readFile path)
    | throwError "invalid readback"
  let mut es := #[]
  for row in rows do
    let .arr [.str key, raw] := row | throwError "invalid entry"
    let .ok obj := Noema.Api.decObject raw | throwError "invalid object"
    es := es.push (key, obj)
  LeanElab.quoteProgram es.toList

def retrieved : List (Noema.ObjId × Noema.SemObject) := readback%
theorem readback_exact : retrieved = GROUP.entries := rfl
theorem readback_correct (s : Noema.Snapshot)
    (live : ∀ row ∈ retrieved, s.get? row.1 = some row.2) (i : GROUP.Input) :
    GROUP.Correct s.toProgram i :=
  GROUP.inLargerStore s (readback_exact ▸ live) i
#print axioms readback_exact
#print axioms readback_correct
""".replace("GROUP.", namespace + ".")
            expected = [] if namespace == "TermTraversal" else self.traversal_axioms
            tr.audit(lean(readback).splitlines(), expected + ["readback_exact", "readback_correct"])
            if namespace == "TermTraversal":
                # Same name, signature and old results. Change only a previously
                # unrecognized key, using a second transaction in this test DB.
                key = "grp.Noema.Ingest.arrOpRefs"
                changed = deepcopy(dict(rows)[key])
                fn = changed["defn"]["body"]["fn"]
                test, yes, _ = deepcopy(fn["body"]["if"])
                test["prim"][1][1]["lit"]["str"] = "unobserved-op"
                fn["body"] = {"if": [test, yes, fn["body"]]}
                edit = call("txn.commit", base=tx["rev"], authorizedChanges=[key],
                            ops=[{"put": [key, changed]}])
                self.assertTrue(edit["committed"])
                fresh = [[k, call("object.get", rev=edit["rev"], id=k)["object"]] for k, _ in rows]
                self.assertEqual(dict(fresh)[key], changed)
                path.write_text(json.dumps(fresh, ensure_ascii=False), encoding="utf8")
                lean(readback, reject=True)


if __name__ == "__main__":
    unittest.main()
