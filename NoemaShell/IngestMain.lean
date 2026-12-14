import NoemaShell.Telemetry
import Lean
import LeanExport.Basic
import Noema.Api.Codec
import Noema.Core.Check
import Noema.Core.Machine
import Noema.Wasm.GenBase
import NoemaShell.Ingest
import LeanElab.Index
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

With explicit roots, the JSON report succeeds only if all roots translate, the snapshot checks
and the selected differential calls agree. The default demonstration also reports deliberate refusals.

`--export-elab --module M` emits the pinned compiler's kernel NDJSON for M and its dependencies.
`--index-db DB --module M` commits M's local kernel records and declaration index atomically.
`noema-dist --db DB call lean.declarations` filters that index by module, name, uses or typeUses.
`lean.kernelRecords` returns a module's ordered compiler records from the store.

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

instance : K UInt8 := ⟨.u8, fun n => .lit (.u8 n), fun n => .lit (.u8 n)⟩
instance : K UInt16 := ⟨.u16, fun n => .lit (.u16 n), fun n => .lit (.u16 n)⟩
instance : K UInt32 := ⟨.u32, fun n => .lit (.u32 n), fun n => .lit (.u32 n)⟩
instance : K UInt64 := ⟨.u64, fun n => .lit (.u64 n), fun n => .lit (.u64 n)⟩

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

/-- Edge values of each fixed-width type, and shift amounts at and beyond the width (WG-6416). -/
def u64s : List UInt64 := [0, 1, 2, 7, 8, 255, 256, 65535, 65536, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF, 0x100000000,
  0x7FFFFFFFFFFFFFFF, 0x8000000000000000, 0xFFFFFFFFFFFFFFFF]
def sh64 : List UInt64 := [0, 1, 7, 8, 31, 32, 63, 64, 65, 200, 0xFFFFFFFFFFFFFFFF]
def u32s : List UInt32 := [0, 1, 2, 31, 32, 33, 255, 65535, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF]
def u16s : List UInt16 := [0, 1, 2, 15, 16, 17, 255, 256, 0x7FFF, 0x8000, 0xFFFF]
def u8s : List UInt8 := [0, 1, 2, 7, 8, 9, 127, 128, 255]

def pairs (xs : List α) (ys : List β) : List (α × β) := xs.flatMap fun x => ys.map fun y => (x, y)

def uintCalls : List Call :=
  let p2 (n : String) (f : UInt64 → UInt64 → UInt64) : List Call := (pairs u64s u64s).map fun (a, b) => c2 n f a b
  p2 "Samples.u64Add" Samples.u64Add ++ p2 "Samples.u64Sub" Samples.u64Sub ++ p2 "Samples.u64Mul" Samples.u64Mul
  ++ p2 "Samples.u64Div" Samples.u64Div ++ p2 "Samples.u64Mod" Samples.u64Mod ++ p2 "Samples.u64And" Samples.u64And
  ++ p2 "Samples.u64Or" Samples.u64Or ++ p2 "Samples.u64Xor" Samples.u64Xor ++ p2 "Samples.u64Pick" Samples.u64Pick
  ++ (pairs u64s sh64).map (fun (a, b) => c2 "Samples.u64Shl" Samples.u64Shl a b)
  ++ (pairs u64s sh64).map (fun (a, b) => c2 "Samples.u64Shr" Samples.u64Shr a b)
  ++ (pairs u64s u64s).map (fun (a, b) => c2 "Samples.u64Lt" Samples.u64Lt a b)
  ++ (pairs u64s u64s).map (fun (a, b) => c2 "Samples.u64Le" Samples.u64Le a b)
  ++ (pairs u64s u64s).map (fun (a, b) => c2 "Samples.u64Eq" Samples.u64Eq a b)
  ++ u64s.map (fun a => c1 "Samples.u64Not" Samples.u64Not a)
  ++ u64s.map (fun a => c1 "Samples.u64ToNat" Samples.u64ToNat a)
  ++ u64s.map (fun a => c1 "Samples.u64Narrow" Samples.u64Narrow a)
  ++ u64s.map (fun a => c1 "Samples.u64Narrow8" Samples.u64Narrow8 a)
  ++ [0, 1, 255, 2 ^ 32, 2 ^ 63, 2 ^ 64 - 1, 2 ^ 64, 2 ^ 64 + 5, 2 ^ 70 + 3].map (fun n => c1 "Samples.u64OfNat" Samples.u64OfNat n)
  ++ u32s.map (fun a => c1 "Samples.u32Wide" Samples.u32Wide a)
  ++ (pairs u32s u32s).map (fun (a, b) => c2 "Samples.u32Add" Samples.u32Add a b)
  ++ (pairs u32s u32s).map (fun (a, b) => c2 "Samples.u32Shl" Samples.u32Shl a b)
  ++ (pairs u32s u32s).map (fun (a, b) => c2 "Samples.u32Div" Samples.u32Div a b)
  ++ (pairs u32s u32s).map (fun (a, b) => c2 "Samples.u32Mod" Samples.u32Mod a b)
  ++ (pairs u16s u16s).map (fun (a, b) => c2 "Samples.u16Mul" Samples.u16Mul a b)
  ++ (pairs u16s u16s).map (fun (a, b) => c2 "Samples.u16Shr" Samples.u16Shr a b)
  ++ (pairs u16s u16s).map (fun (a, b) => c2 "Samples.u16Lt" Samples.u16Lt a b)
  ++ (pairs u8s u8s).map (fun (a, b) => c2 "Samples.u8Add" Samples.u8Add a b)
  ++ (pairs u8s u8s).map (fun (a, b) => c2 "Samples.u8Shl" Samples.u8Shl a b)
  ++ (pairs u8s u8s).map (fun (a, b) => c2 "Samples.u8Div" Samples.u8Div a b)
  ++ (pairs u8s u8s).map (fun (a, b) => c2 "Samples.u8Mod" Samples.u8Mod a b)
  ++ u8s.map (fun a => c1 "Samples.u8Widen" Samples.u8Widen a)
  ++ [c2 "Samples.leWord" Samples.leWord #[1, 2, 3, 4, 5, 6, 7, 255, 9] 8, c2 "Samples.leWord" Samples.leWord #[1, 2, 3, 4, 5, 6, 7, 255, 9] 5,
      c2 "Samples.leWord" Samples.leWord #[200, 201] 2]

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
    c1 "Samples.intCase" Samples.intCase (-1 : Int), c1 "Samples.intCase" Samples.intCase (-4 : Int) ] ++ uintCalls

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
  moduleGiven : Bool := false
  kernelExport : Bool := false
  indexDb : Option String := none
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
   `Samples.u64Add, `Samples.u64Sub, `Samples.u64Mul, `Samples.u64Div, `Samples.u64Mod, `Samples.u64And, `Samples.u64Or,
   `Samples.u64Xor, `Samples.u64Shl, `Samples.u64Shr, `Samples.u64Not, `Samples.u64OfNat, `Samples.u64ToNat,
   `Samples.u64Lt, `Samples.u64Le, `Samples.u64Eq, `Samples.u64Pick, `Samples.u64Lit, `Samples.u64Narrow, `Samples.u64Narrow8,
   `Samples.u32Wide, `Samples.u32Add, `Samples.u32Shl, `Samples.u32Div, `Samples.u32Mod, `Samples.u16Mul, `Samples.u16Shr,
   `Samples.u16Lt, `Samples.u8Add, `Samples.u8Shl, `Samples.u8Div, `Samples.u8Mod, `Samples.u8Widen, `Samples.leFold, `Samples.leWord,
   `Samples.floatScale, `Samples.shout, `Samples.usesFloat,
   `Samples.Maps.intSize, `Samples.Maps.intProbe, `Samples.Maps.strProbe]

private def parseName (s : String) : Except String Name :=
  match Syntax.decodeNameLit ("`" ++ s) with
  | some n => .ok n
  | none => .error s!"invalid Lean name: {s}"

def parseArgs : List String → Config → Except String Config
  | [], c => .ok c
  | "--module" :: m :: r, c => do parseArgs r { c with module := ← parseName m, moduleGiven := true }
  | "--export-elab" :: r, c => parseArgs r { c with kernelExport := true }
  | "--index-db" :: db :: r, c => parseArgs r { c with indexDb := some db }
  | "--const" :: n :: r, c => do parseArgs r { c with consts := c.consts ++ [← parseName n] }
  | "--no-objects" :: r, c => parseArgs r { c with objects := false }
  | a :: _, _ => .error s!"unknown or incomplete argument `{a}`"

def usage : String :=
  "usage: noema-ingest [--module <Module>] [--const <Name>]... [--no-objects]\n" ++
  "       noema-ingest --export-elab --module <Module> [--const <Name>]...\n" ++
  "       noema-ingest --index-db <DB> --module <Module>\n" ++
  "An explicit module selects its own declarations. --export-elab writes Lean kernel NDJSON with dependencies.\n" ++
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
  if cfg.kernelExport && (!cfg.moduleGiven || !cfg.objects) then
    IO.eprintln "--export-elab requires --module and produces objects"
    return 2
  if cfg.indexDb.isSome && (!cfg.moduleGiven || !cfg.consts.isEmpty || cfg.kernelExport || !cfg.objects) then
    IO.eprintln "--index-db requires a complete --module"
    return 2
  -- Reading compiled declarations for export needs no module initializers.
  let lowering := !cfg.kernelExport && cfg.indexDb.isNone
  if lowering then unsafe enableInitializersExecution
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := cfg.module }] {} (loadExts := lowering)
  let demo := !cfg.moduleGiven && cfg.consts.isEmpty
  let some idx := env.getModuleIdx? cfg.module | throw (IO.userError s!"module not loaded: {cfg.module}")
  let some modData := env.header.moduleData[idx.toNat]? | throw (IO.userError s!"missing declarations: {cfg.module}")
  if let some db := cfg.indexDb then
    return ← LeanElab.commit db env cfg.module modData
  let consts := if !cfg.consts.isEmpty then cfg.consts else if demo then defaultConsts
    else (modData.constNames.qsort Name.quickLt).toList
  if cfg.kernelExport then
    for n in consts do
      unless (env.find? n).isSome do
        IO.eprintln s!"unknown constant: {n}"
        return 1
    LeanExport.dumpEnv env (some consts) ["--export-unsafe", "--export-mdata"]
    return 0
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
  -- The demonstration includes deliberate refusal examples. Explicit roots must all translate.
  let mut ok := demo || shown.isEmpty
  match Ingest.translate pre ing.decls with
  | .error ds =>
    ok := false
    fields := fields ++ [("translate_errors", jlist (ds.map fun d =>
      J.obj [("decl", jstr d.decl), ("msg", jstr d.msg)]))]
  | .ok entries =>
    let snap : Snapshot := Snapshot.ofList entries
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
    let calls := if demo then sampleCalls else
      (c1 "Noema.Wasm.Gen.importName" Noema.Wasm.Gen.importName "host.file.read" :: sampleCalls).filter
        fun c => roots.contains c.defn
    for c in calls do
      let kernel := runCall P 5000000 c
      let lean := (encValue c.expect).render
      let agree := kernel == lean
      if agree then agreeN := agreeN + 1 else ok := false
      results := results ++ [J.obj [("call", jstr c.label), ("kernel", jstr kernel),
        ("lean", jstr lean), ("agree", .bool agree)]]
    fields := fields ++ [("differential", jlist results),
      ("summary", J.obj [("objects", .num entries.length), ("unsupported", .num shown.length),
        ("calls", .num calls.length), ("agree", .num agreeN)])]
  fields := fields ++ [("ok", .bool ok)]
  IO.println (J.obj fields).render
  return if ok then 0 else 1

end NoemaShell.IngestMain

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args NoemaShell.IngestMain.run
