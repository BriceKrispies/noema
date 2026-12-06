import NoemaShell.Telemetry
import Lean
import Noema.Api.Codec
import Noema.Core.Check
import Noema.Core.Machine
import NoemaShell.Ingest
import Samples.IngestSample
import Samples.MapSamples

/-!
# `noema-ingest`: semantic ingestion of compiled Lean definitions, with a differential check

Loads the compiled environment of a module (default `Samples.IngestSample`), ingests the
requested constants with the Lean frontend (`NoemaShell.Ingest`), translates the IR to kernel
objects under the id prefix `lean`, type checks the resulting snapshot (`Check.checkSnapshot`),
and for a fixed list of sample calls compares

* the result of running the ingested kernel definition with `Noema.run`, against
* the result of calling the original Lean function directly (this executable links the samples
  module), rendered in the same JSON encoding of values.

Everything is reported as one JSON document on stdout: the objects, the type-check result, the
unsupported items and, per call, both results and `agree`.  Exit code 0 iff the snapshot type
checks, nothing failed to translate and every call agrees.

Run it with `lake exe noemaingest [--module M] [--const N]... [--no-objects]` (or
`lake env .lake/build/bin/noema-ingest.exe`; `lake env` provides `LEAN_PATH`).
-/

open Lean Noema Noema.Json Noema.Api

namespace NoemaShell.IngestMain

abbrev Expr := Noema.Expr

def pre : String := "lean"

/-! ## Samples as kernel values -/

/-- Lean values that have a kernel counterpart: its type, value and expression. -/
class K (α : Type) where
  ty : Ty
  val : α → Value
  expr : α → Expr

instance : K Nat := ⟨.int, fun n => .lit (.int n), fun n => .lit (.int n)⟩
instance : K Int := ⟨.int, fun n => .lit (.int n), fun n => .lit (.int n)⟩
instance : K Bool := ⟨.bool, fun b => .lit (.bool b), fun b => .lit (.bool b)⟩
instance : K String := ⟨.str, fun s => .lit (.str s), fun s => .lit (.str s)⟩

def listVal [K α] : List α → Value
  | [] => .con "lean.List" 0 []
  | x :: xs => .con "lean.List" 1 [K.val x, listVal xs]

def listExpr [K α] : List α → Expr
  | [] => .con "lean.List" [K.ty α] 0 []
  | x :: xs => .con "lean.List" [K.ty α] 1 [K.expr x, listExpr xs]

instance [K α] : K (List α) := ⟨.adt "lean.List" [K.ty α], listVal, listExpr⟩

def treeVal : Samples.Tree → Value
  | .leaf => .con "lean.Samples.Tree" 0 []
  | .node l x r => .con "lean.Samples.Tree" 1 [treeVal l, .lit (.int x), treeVal r]

def treeExpr : Samples.Tree → Expr
  | .leaf => .con "lean.Samples.Tree" [] 0 []
  | .node l x r => .con "lean.Samples.Tree" [] 1 [treeExpr l, .lit (.int x), treeExpr r]

instance : K Samples.Tree := ⟨.adt "lean.Samples.Tree" [], treeVal, treeExpr⟩

/-- An array literal is a chain of pushes onto the empty array. -/
instance [K α] : K (Array α) :=
  ⟨.array (K.ty α), fun xs => .arr (xs.map K.val),
   fun xs => xs.foldl (fun e x => .prim (.arrPush (K.ty α)) [e, K.expr x]) (.prim (.arrEmpty (K.ty α)) [])⟩

instance [K α] : K (Option α) :=
  ⟨.adt "lean.Option" [K.ty α], fun | none => .con "lean.Option" 0 [] | some x => .con "lean.Option" 1 [K.val x],
   fun | none => .con "lean.Option" [K.ty α] 0 [] | some x => .con "lean.Option" [K.ty α] 1 [K.expr x]⟩

/-- One differential check: the kernel call and the value the original Lean function returns. -/
structure Call where
  label : String
  defn : String
  targs : List Ty
  args : List Expr
  expect : Value

def c1 [K α] [K β] (n : String) (f : α → β) (a : α) (targs : List Ty := []) : Call :=
  { label := s!"{n} {(encValue (K.val a)).render}", defn := n, targs, args := [K.expr a], expect := K.val (f a) }

def c2 [K α] [K β] [K γ] (n : String) (f : α → β → γ) (a : α) (b : β) : Call :=
  { label := s!"{n} {(encValue (K.val a)).render} {(encValue (K.val b)).render}", defn := n, targs := [],
    args := [K.expr a, K.expr b], expect := K.val (f a b) }

def sampleCalls : List Call :=
  let t1 := Samples.Tree.ofList [5, 3, 8, 1, 4, 7]
  [ c1 "Samples.fact" Samples.fact 0, c1 "Samples.fact" Samples.fact 5, c1 "Samples.fact" Samples.fact 12,
    c1 "Samples.fib" Samples.fib 0, c1 "Samples.fib" Samples.fib 1, c1 "Samples.fib" Samples.fib 11,
    c1 "Samples.sumList" Samples.sumList ([] : List Nat), c1 "Samples.sumList" Samples.sumList [1, 2, 3, 40],
    c1 "Samples.doubleAll" Samples.doubleAll [1, 5, 2, 9],
    c1 "Samples.keepBig" Samples.keepBig [1, 5, 2, 9, 3, 4],
    c1 "Samples.length'" (Samples.length' (α := Nat)) [7, 8, 9] [.int],
    c1 "Samples.length'" (Samples.length' (α := String)) ["a", "b"] [.str],
    c1 "Samples.Tree.size" Samples.Tree.size t1,
    c1 "Samples.Tree.size" Samples.Tree.size Samples.Tree.leaf,
    c2 "Samples.Tree.insert" Samples.Tree.insert t1 6,
    c2 "Samples.Tree.insert" Samples.Tree.insert t1 5,
    c2 "Samples.Tree.insert" Samples.Tree.insert Samples.Tree.leaf 2,
    c2 "Samples.Tree.contains" Samples.Tree.contains t1 7,
    c2 "Samples.Tree.contains" Samples.Tree.contains t1 2,
    c1 "Samples.Tree.ofList" Samples.Tree.ofList [3, 1, 2],
    c1 "Samples.Tree.toList" Samples.Tree.toList t1,
    c2 "Samples.subSat" Samples.subSat (3 : Nat) (5 : Nat), c2 "Samples.subSat" Samples.subSat (9 : Nat) (4 : Nat),
    c2 "Samples.divNat" Samples.divNat (7 : Nat) (2 : Nat), c2 "Samples.divNat" Samples.divNat (7 : Nat) (0 : Nat),
    c2 "Samples.modNat" Samples.modNat (7 : Nat) (3 : Nat), c2 "Samples.modNat" Samples.modNat (7 : Nat) (0 : Nat),
    c2 "Samples.divInt" Samples.divInt (-7 : Int) (2 : Int), c2 "Samples.divInt" Samples.divInt (7 : Int) (-2 : Int),
    c2 "Samples.divInt" Samples.divInt (-7 : Int) (-2 : Int), c2 "Samples.divInt" Samples.divInt (-7 : Int) (0 : Int),
    c2 "Samples.modInt" Samples.modInt (-7 : Int) (2 : Int), c2 "Samples.modInt" Samples.modInt (7 : Int) (-2 : Int),
    c2 "Samples.modInt" Samples.modInt (-7 : Int) (0 : Int),
    c2 "Samples.absDiff" Samples.absDiff (3 : Int) (-4 : Int), c2 "Samples.absDiff" Samples.absDiff (-4 : Int) (3 : Int),
    c1 "Samples.isEven" Samples.isEven (10 : Nat), c1 "Samples.isEven" Samples.isEven (7 : Nat),
    c1 "Samples.Maps.intSize" Samples.Maps.intSize [3, 1, 2, 1], c2 "Samples.Maps.intProbe" Samples.Maps.intProbe [5, 3, 8, 1] 3,
    c2 "Samples.Maps.intProbe" Samples.Maps.intProbe [4, 2, 4] 2, c2 "Samples.Maps.intProbe" Samples.Maps.intProbe [5, 3, 8] 9,
    c2 "Samples.Maps.strProbe" Samples.Maps.strProbe ["pear", "apple", "fig"] "apple",
    c2 "Samples.Maps.strProbe" Samples.Maps.strProbe ["pear", "apple", "fig"] "kiwi",
    c2 "Samples.both" Samples.both true false, c2 "Samples.both" Samples.both true true,
    c1 "Samples.greet" Samples.greet "world", c1 "Samples.nameLen" Samples.nameLen "héllo",
    c2 "Samples.sameName" Samples.sameName "a" "a", c2 "Samples.sameName" Samples.sameName "a" "b",
    c1 "Samples.arrRange" Samples.arrRange 0, c1 "Samples.arrRange" Samples.arrRange 6,
    c1 "Samples.arrSum" Samples.arrSum #[], c1 "Samples.arrSum" Samples.arrSum #[3, 4, 50],
    c2 "Samples.arrGetOpt" Samples.arrGetOpt #[3, 4, 50] 1, c2 "Samples.arrGetOpt" Samples.arrGetOpt #[3, 4, 50] 3,
    c2 "Samples.arrBump" Samples.arrBump #[3, 4, 50] 2, c2 "Samples.arrBump" Samples.arrBump #[3, 4, 50] 9,
    c1 "Samples.arrOfList" Samples.arrOfList ([] : List Nat), c1 "Samples.arrOfList" Samples.arrOfList [9, 8, 7],
    c1 "Samples.arrLit" Samples.arrLit 4, c1 "Samples.arrNames" Samples.arrNames #["a", "b"],
    c1 "Samples.arrFlags" Samples.arrFlags 3,
    c1 "Samples.arrToListMap" Samples.arrToListMap #[], c1 "Samples.arrToListMap" Samples.arrToListMap #[3, 4, 50],
    c1 "Samples.arrHead" Samples.arrHead #[], c1 "Samples.arrHead" Samples.arrHead #[7, 8],
    c1 "Samples.arrMk" Samples.arrMk [], c1 "Samples.arrMk" Samples.arrMk [4, 5, 6],
    c1 "Samples.arrMatch" Samples.arrMatch #[], c1 "Samples.arrMatch" Samples.arrMatch #[7, 8, 9],
    c1 "Samples.intCase" Samples.intCase (0 : Int), c1 "Samples.intCase" Samples.intCase (5 : Int),
    c1 "Samples.intCase" Samples.intCase (-1 : Int), c1 "Samples.intCase" Samples.intCase (-4 : Int) ]

/-- Run a call on the ingested program. -/
def runCall (P : Program) (fuel : Nat) (c : Call) : String :=
  let f : Expr := .ref (pre ++ "." ++ c.defn) c.targs
  let e := c.args.foldl Noema.Expr.app f
  match (run P fuel (Noema.Config.start e)).1 with
  | .value v => (encValue v).render
  | .failed m => s!"failed: {m}"
  | .stuck w => s!"stuck: {w}"
  | .request op _ _ => s!"effect request: {op}"
  | .exhausted _ => "out of fuel"

/-! ## Command line -/

structure Config where
  module : Name := `Samples.IngestSample
  consts : List Name := []
  objects : Bool := true

def defaultConsts : List Name :=
  [`Samples.fact, `Samples.fib, `Samples.sumList, `Samples.doubleAll, `Samples.keepBig, `Samples.length',
   `Samples.Tree.size, `Samples.Tree.insert, `Samples.Tree.contains, `Samples.Tree.ofList,
   `Samples.Tree.toList, `Samples.subSat, `Samples.divNat, `Samples.modNat, `Samples.divInt,
   `Samples.modInt, `Samples.absDiff, `Samples.isEven, `Samples.both, `Samples.greet,
   `Samples.nameLen, `Samples.sameName, `Samples.arrRange, `Samples.arrSum, `Samples.arrGetOpt,
   `Samples.arrBump, `Samples.arrOfList, `Samples.arrLit, `Samples.arrNames, `Samples.arrFlags, `Samples.arrToListMap, `Samples.arrHead,
   `Samples.arrMk, `Samples.arrMatch, `Samples.intCase,
   `Samples.floatScale, `Samples.shout, `Samples.usesFloat,
   `Samples.Maps.intSize, `Samples.Maps.intProbe, `Samples.Maps.strProbe]

def parseArgs : List String → Config → Except String Config
  | [], c => .ok c
  | "--module" :: m :: r, c => parseArgs r { c with module := m.toName }
  | "--const" :: n :: r, c => parseArgs r { c with consts := c.consts ++ [n.toName] }
  | "--no-objects" :: r, c => parseArgs r { c with objects := false }
  | a :: _, _ => .error s!"unknown or incomplete argument `{a}`"

def usage : String :=
  "usage: noema-ingest [--module <Module>] [--const <Name>]... [--no-objects]\n" ++
  "run via `lake exe noemaingest` (or `lake env .lake/build/bin/noema-ingest.exe`)"

def jstr (s : String) : J := .str s
def jlist (xs : List J) : J := .arr xs

def run (args : List String) : IO UInt32 := do
  if args.contains "--help" then
    IO.println usage
    return 0
  let cfg ← match parseArgs args {} with
    | .ok c => pure c
    | .error e =>
      IO.eprintln e
      IO.eprintln usage
      return 2
  let consts := if cfg.consts.isEmpty then defaultConsts else cfg.consts
  unsafe enableInitializersExecution
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := cfg.module }] {} (loadExts := true)
  let ctx : Core.Context := { fileName := "<ingest>", fileMap := default }
  let (ing0, _) ← ((NoemaShell.Ingest.ingest consts).run').toIO ctx { env }
  let roots := consts.map NoemaShell.Ingest.irName
  let ing := ing0.pruneTo roots
  -- report the unsupported items that matter: each requested one with its chain down to the
  -- root cause; items only met while exploring dependencies are counted
  let chain := roots.flatMap fun r => Ingest.unsupportedChain ing.unsupported (ing.unsupported.length + 1) r
  let shown := ing.unsupported.filter fun u => chain.any (·.name == u.name)
  let unsupported := shown.map fun u =>
    J.obj [("name", jstr u.name), ("head", jstr u.head), ("reason", jstr u.reason),
      ("requested", .bool (roots.contains u.name))]
  let mut fields : List (String × J) := [
    ("module", jstr cfg.module.toString), ("prefix", jstr pre),
    ("requested", jlist (consts.map fun n => jstr n.toString)),
    ("ingested", jlist (ing.decls.map fun d => jstr d.name)),
    ("unsupported", jlist unsupported),
    ("unsupported_not_shown", .num (ing.unsupported.length - shown.length))]
  let mut ok := true
  match Ingest.translate pre ing.decls with
  | .error ds =>
    ok := false
    fields := fields ++ [("translate_errors", jlist (ds.map fun d =>
      J.obj [("decl", jstr d.decl), ("msg", jstr d.msg)]))]
  | .ok entries =>
    let snap : Snapshot := ⟨entries⟩
    if cfg.objects then
      fields := fields ++ [("objects", jlist (entries.map fun (id, o) =>
        J.obj [("id", jstr id), ("object", encObject o)]))]
    let checkJ ← match Check.checkSnapshot snap with
      | .ok () => pure (J.obj [("ok", .bool true), ("diagnostics", jlist [])])
      | .error ds =>
        ok := false
        pure (J.obj [("ok", .bool false), ("diagnostics", jlist (ds.map fun (id, d) =>
          J.obj [("id", jstr id), ("diag", jstr (reprStr d))]))])
    fields := fields ++ [("check", checkJ)]
    let P := snap.toProgram
    let mut results : List J := []
    let mut agreeN := 0
    for c in sampleCalls do
      let kernel := runCall P 5000000 c
      let lean := (encValue c.expect).render
      let agree := kernel == lean
      if agree then agreeN := agreeN + 1 else ok := false
      results := results ++ [J.obj [("call", jstr c.label), ("kernel", jstr kernel),
        ("lean", jstr lean), ("agree", .bool agree)]]
    fields := fields ++ [("differential", jlist results),
      ("summary", J.obj [("objects", .num entries.length), ("unsupported", .num shown.length),
        ("calls", .num sampleCalls.length), ("agree", .num agreeN)])]
  fields := fields ++ [("ok", .bool ok)]
  IO.println (J.obj fields).render
  return if ok then 0 else 1

end NoemaShell.IngestMain

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args NoemaShell.IngestMain.run
