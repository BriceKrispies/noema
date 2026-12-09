import NynPlugin.NMIR
import Noema.Graph.Object
import Noema.Layer2.Contract
/-!
# NMIR as per-function value objects (WG-6476)

An NMIR module (`NynPlugin.NMIR.Module`) is held as one object per function plus a header, not as one value:

```
nmir.module:<program>          nmir.Module  the header: producer, arities, contract, vocabulary, file table,
                                            repr table, the function keys in file order, kernels, externals
nmir.fn:<program>:<symbol>     nmir.Function  one function, every field of `NMIR.Function`
```

`<program>` names the nyn program the NMIR was written for (`nemora_render`); `<symbol>` is the function's own
symbol, which is unique in a module.  A function's object holds that function only, so a change to one function
changes its object and the header's key list (never another function's object).

The types are NMIR's own, one algebraic type per structure, field for field (`typeObjects`); lists, options and
pairs are the generic `nmir.List`, `nmir.Option` and `nmir.Pair`.  `Function.toD` and `Function.ofD` are inverse, and
`rebuild` puts a module back together from its header and its function objects: `NMIR.encode (rebuild ..)` is the
file's bytes (`noema-nmir-test --objects` checks it on real files).  Everything here is pure.
-/
namespace NynPlugin.NmirObj
open Noema NynPlugin.NMIR

def N (n : String) : TypeId := "nmir." ++ n
def tList : TypeId := N "List"
def tOpt : TypeId := N "Option"
def tPair : TypeId := N "Pair"

def nD (n : Nat) : DataVal := .lit (.int (Int.ofNat n))
def bD (b : Bool) : DataVal := .lit (.bool b)
def sD (s : String) : DataVal := .lit (.str s)
def yD (b : ByteArray) : DataVal := .lit (.bytes b)
def con (t : String) (args : List DataVal) : DataVal := .con (N t) 0 args

/-- A list as `Cons` cells (built from the last element: no deep recursion). -/
def lstD (xs : List DataVal) : DataVal := xs.reverse.foldl (fun acc x => .con tList 1 [x, acc]) (.con tList 0 [])
def optD : Option DataVal → DataVal
  | none => .con tOpt 0 []
  | some x => .con tOpt 1 [x]
def pairD (a b : DataVal) : DataVal := .con tPair 0 [a, b]

def nOf : DataVal → Option Nat
  | .lit (.int i) => if i < 0 then none else some i.toNat
  | _ => none
def bOf : DataVal → Option Bool
  | .lit (.bool b) => some b
  | _ => none
def sOf : DataVal → Option String
  | .lit (.str s) => some s
  | _ => none
def yOf : DataVal → Option ByteArray
  | .lit (.bytes b) => some b
  | _ => none

/-- The fields of a value of the one-constructor type `t`. -/
def fields (t : String) : DataVal → Option (List DataVal)
  | .con n 0 args => if n == N t then some args else none
  | _ => none

def lstGo {α : Type} (f : DataVal → Option α) : Nat → DataVal → List α → Option (List α)
  | 0, _, _ => none
  | _ + 1, .con t 0 [], acc => if t == tList then some acc.reverse else none
  | n + 1, .con t 1 [h, tl], acc => if t == tList then (f h).bind fun x => lstGo f n tl (x :: acc) else none
  | _, _, _ => none

/-- A `nmir.List`: the fuel is the number of cells, bounded by the value's size. -/
def lstOf {α : Type} (f : DataVal → Option α) (d : DataVal) : Option (List α) := lstGo f (d.size + 1) d []

def optOf {α : Type} (f : DataVal → Option α) : DataVal → Option (Option α)
  | .con t 0 [] => if t == tOpt then some none else none
  | .con t 1 [x] => if t == tOpt then (f x).map some else none
  | _ => none

def pairOf {α β : Type} (f : DataVal → Option α) (g : DataVal → Option β) : DataVal → Option (α × β)
  | .con t 0 [a, b] => if t == tPair then do some (← f a, ← g b) else none
  | _ => none

def arrD {α : Type} (f : α → DataVal) (xs : Array α) : DataVal := lstD (xs.toList.map f)
def arrOf {α : Type} (f : DataVal → Option α) (d : DataVal) : Option (Array α) := (lstOf f d).map List.toArray

/-! ## Types -/

def tn (n : String) : Ty := .adt (N n) []
def lT (t : Ty) : Ty := .adt tList [t]
def oT (t : Ty) : Ty := .adt tOpt [t]
def pT (a b : Ty) : Ty := .adt tPair [a, b]
def decl (n : String) (fs : List Ty) : ObjId × SemObject := (N n, .type ⟨0, [⟨n, fs⟩]⟩)

def typeObjects : List (ObjId × SemObject) :=
  [(tList, .type ⟨1, [⟨"Nil", []⟩, ⟨"Cons", [.tvar 0, .adt tList [.tvar 0]]⟩]⟩),
   (tOpt, .type ⟨1, [⟨"None", []⟩, ⟨"Some", [.tvar 0]⟩]⟩),
   (tPair, .type ⟨2, [⟨"Pair", [.tvar 0, .tvar 1]⟩]⟩),
   decl "Span" [.int, .int, .int],
   decl "ReprRow" [.int, .int, .int, oT .int],
   decl "Flags" [.bool, .bool, .bool, .bool, .bool, .bool, .bool],
   decl "Argument" [.bool, .bool, .bool],
   decl "Spec" [.int, .int, .int, .int, .int],
   decl "Target" [.int, .int, .int, tn "Spec", .int, .int, oT .int, .int, .str, lT .str, .int, .int, .int, .int,
     .bool, .bool, .bool, .int, .int, .int, .int, .int],
   decl "Returns" [.int, .int, oT .int],
   decl "Tail" [.int, .int],
   decl "Param" [.int, .int, oT .int, .bool],
   decl "Sig" [.int, lT .int, tn "Returns", oT .int, tn "Tail"],
   decl "Symbol" [.str, .int, .int, .int, .int, .bool, oT .int],
   decl "Static" [.bytes, .int, .int, lT (pT .int .int)],
   decl "StackObj" [.int, .int, .bool],
   decl "Inst" [.int, oT .int, lT (oT .int), .int, oT .int, oT .int, oT .int, oT .int, lT .int, .int, oT .int,
     oT .int, tn "Span"],
   decl "Case" [.int, .int, lT .int],
   decl "Term" [.int, .int, oT .int, oT .int, lT (oT .int), lT (lT .int), oT .int, lT .int, lT (tn "Case"), .int,
     tn "Span"],
   decl "Block" [lT .int, .int, .int, tn "Span", .int, .int],
   decl "Site" [oT .str, tn "Span", oT .int],
   decl "Variable" [oT .str, .int, .int, tn "Span", oT .int, .int, .bool],
   decl "Debug" [tn "Span", lT (tn "Site"), lT (tn "Variable")],
   decl "Function" [.str, .str, .str, .str, lT .str, tn "Flags", lT (tn "Argument"), .int, tn "Target", .int,
     tn "Returns", tn "Tail", lT (tn "Param"), lT (pT .int .str), lT (tn "Symbol"), lT (tn "Static"), lT .int,
     lT (tn "StackObj"), lT (tn "Sig"), lT (tn "Inst"), .int, lT (tn "Block"), lT (tn "Term"), tn "Debug"],
   decl "Contract" [.int, .int, .int, .bool, .bool, .bool, .bool, .int, .int, .int, .int, .int, .int, .int],
   decl "Module" [.str, .int, .int, tn "Contract", lT (pT .str (lT .str)), lT (pT .int .str), lT (tn "ReprRow"),
     lT .str, lT (pT .str .bytes), lT .str]]

/-! ## Structures to values and back -/

end NynPlugin.NmirObj

namespace NynPlugin.NMIR
open Noema NynPlugin.NmirObj

def Span.toD (s : Span) : DataVal := con "Span" [nD s.file, nD s.line, nD s.column]
def Span.ofD (d : DataVal) : Option Span := do
  let [a, b, c] ← fields "Span" d | none
  some ⟨← nOf a, ← nOf b, ← nOf c⟩

def natOpt (o : Option Nat) : DataVal := optD (o.map nD)
def natOptOf (d : DataVal) : Option (Option Nat) := optOf nOf d
def natsD (xs : Array Nat) : DataVal := arrD nD xs
def natsOf (d : DataVal) : Option (Array Nat) := arrOf nOf d

def ReprRow.toD (r : ReprRow) : DataVal := con "ReprRow" [nD r.klass, nD r.bits, nD r.passing, natOpt r.lane]
def ReprRow.ofD (d : DataVal) : Option ReprRow := do
  let [a, b, c, e] ← fields "ReprRow" d | none
  some ⟨← nOf a, ← nOf b, ← nOf c, ← natOptOf e⟩

def Flags.toD (f : Flags) : DataVal :=
  con "Flags" [bD f.entry, bD f.exported, bD f.generated, bD f.tailCycle, bD f.noInline, bD f.alwaysInline,
    bD f.willreturn]
def Flags.ofD (d : DataVal) : Option Flags := do
  let [a, b, c, e, f, g, h] ← fields "Flags" d | none
  some ⟨← bOf a, ← bOf b, ← bOf c, ← bOf e, ← bOf f, ← bOf g, ← bOf h⟩

def Argument.toD (a : Argument) : DataVal := con "Argument" [bD a.uncaptured, bD a.readonly, bD a.noalias]
def Argument.ofD (d : DataVal) : Option Argument := do
  let [a, b, c] ← fields "Argument" d | none
  some ⟨← bOf a, ← bOf b, ← bOf c⟩

def Spec.toD (s : Spec) : DataVal :=
  con "Spec" [nD s.pointerBits, nD s.machineFlags, nD s.interferenceExponent, nD s.objectMaxExponent,
    nD s.stackExponent]
def Spec.ofD (d : DataVal) : Option Spec := do
  let [a, b, c, e, f] ← fields "Spec" d | none
  some ⟨← nOf a, ← nOf b, ← nOf c, ← nOf e, ← nOf f⟩

def Target.toD (t : Target) : DataVal :=
  con "Target" [nD t.architecture, nD t.operatingSystem, nD t.environment, t.spec.toD, nD t.objectFormat,
    nD t.debugFormat, natOpt t.unwindFormat, nD t.relocationModel, sD t.linkerProgram, arrD sD t.linkerArguments,
    nD t.stackAlign, nD t.shadowSpace, nD t.functionAlign, nD t.minimumObjectAlign, bD t.usesFramePointer,
    bD t.usesRedZone, bD t.generatesCode, nD t.cConvention, nD t.isaLevel, nD t.destructiveInterferenceBytes,
    nD t.pageBytes, nD t.allocationGranularityBytes]
def Target.ofD (d : DataVal) : Option Target := do
  let [a1, a2, a3, sp, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15, a16, a17, a18, a19, a20, a21, a22] ←
    fields "Target" d | none
  some ⟨← nOf a1, ← nOf a2, ← nOf a3, ← Spec.ofD sp, ← nOf a5, ← nOf a6, ← natOptOf a7, ← nOf a8, ← sOf a9,
    ← arrOf sOf a10, ← nOf a11, ← nOf a12, ← nOf a13, ← nOf a14, ← bOf a15, ← bOf a16, ← bOf a17, ← nOf a18,
    ← nOf a19, ← nOf a20, ← nOf a21, ← nOf a22⟩

def Returns.toD (r : Returns) : DataVal := con "Returns" [nD r.kind, nD r.repr, natOpt r.boundary]
def Returns.ofD (d : DataVal) : Option Returns := do
  let [a, b, c] ← fields "Returns" d | none
  some ⟨← nOf a, ← nOf b, ← natOptOf c⟩

def Tail.toD (t : Tail) : DataVal := con "Tail" [nD t.positions, nD t.aggregateBytes]
def Tail.ofD (d : DataVal) : Option Tail := do
  let [a, b] ← fields "Tail" d | none
  some ⟨← nOf a, ← nOf b⟩

def Param.toD (p : Param) : DataVal := con "Param" [nD p.repr, nD p.register, natOpt p.home, bD p.sharesResult]
def Param.ofD (d : DataVal) : Option Param := do
  let [a, b, c, e] ← fields "Param" d | none
  some ⟨← nOf a, ← nOf b, ← natOptOf c, ← bOf e⟩

def Sig.toD (s : Sig) : DataVal :=
  con "Sig" [nD s.convention, natsD s.parameters, s.returns.toD, natOpt s.variadicFrom, s.tailReserve.toD]
def Sig.ofD (d : DataVal) : Option Sig := do
  let [a, b, c, e, f] ← fields "Sig" d | none
  some ⟨← nOf a, ← natsOf b, ← Returns.ofD c, ← natOptOf e, ← Tail.ofD f⟩

def Symbol.toD (s : Symbol) : DataVal :=
  con "Symbol" [sD s.name, nD s.kind, nD s.provenance, nD s.trap, nD s.returns, bD s.sharesMemory, natOpt s.data]
def Symbol.ofD (d : DataVal) : Option Symbol := do
  let [a, b, c, e, f, g, h] ← fields "Symbol" d | none
  some ⟨← sOf a, ← nOf b, ← nOf c, ← nOf e, ← nOf f, ← bOf g, ← natOptOf h⟩

def Static.toD (s : Static) : DataVal :=
  con "Static" [yD s.bytes, nD s.align, nD s.mutability, arrD (fun (p : Nat × Nat) => pairD (nD p.1) (nD p.2)) s.pointers]
def Static.ofD (d : DataVal) : Option Static := do
  let [a, b, c, e] ← fields "Static" d | none
  some ⟨← yOf a, ← nOf b, ← nOf c, ← arrOf (pairOf nOf nOf) e⟩

def StackObj.toD (s : StackObj) : DataVal := con "StackObj" [nD s.size, nD s.align, bD s.addressTaken]
def StackObj.ofD (d : DataVal) : Option StackObj := do
  let [a, b, c] ← fields "StackObj" d | none
  some ⟨← nOf a, ← nOf b, ← bOf c⟩

def Inst.toD (i : Inst) : DataVal :=
  con "Inst" [nD i.op, natOpt i.dest, arrD natOpt i.operands, nD i.immediate, natOpt i.access, natOpt i.symbol,
    natOpt i.stack, natOpt i.signature, natsD i.arguments, nD i.aux, natOpt i.debugVar, natOpt i.inlineSite,
    i.span.toD]
def Inst.ofD (d : DataVal) : Option Inst := do
  let [a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13] ← fields "Inst" d | none
  some ⟨← nOf a1, ← natOptOf a2, ← arrOf natOptOf a3, ← nOf a4, ← natOptOf a5, ← natOptOf a6, ← natOptOf a7,
    ← natOptOf a8, ← natsOf a9, ← nOf a10, ← natOptOf a11, ← natOptOf a12, ← Span.ofD a13⟩

def Case.toD (c : Case) : DataVal := con "Case" [nD c.value, nD c.target, natsD c.arguments]
def Case.ofD (d : DataVal) : Option Case := do
  let [a, b, c] ← fields "Case" d | none
  some ⟨← nOf a, ← nOf b, ← natsOf c⟩

def Term.toD (t : Term) : DataVal :=
  con "Term" [nD t.position, nD t.kind, natOpt t.condition, natOpt t.value, arrD natOpt t.targets,
    arrD natsD t.targetArguments, natOpt t.default, natsD t.defaultArguments, arrD Case.toD t.cases, nD t.aux,
    t.span.toD]
def Term.ofD (d : DataVal) : Option Term := do
  let [a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11] ← fields "Term" d | none
  some ⟨← nOf a1, ← nOf a2, ← natOptOf a3, ← natOptOf a4, ← arrOf natOptOf a5, ← arrOf natsOf a6, ← natOptOf a7,
    ← natsOf a8, ← arrOf Case.ofD a9, ← nOf a10, ← Span.ofD a11⟩

def Block.toD (b : Block) : DataVal :=
  con "Block" [natsD b.parameters, nD b.start, nD b.count, b.span.toD, nD b.terminatorStart, nD b.terminatorCount]
def Block.ofD (d : DataVal) : Option Block := do
  let [a, b, c, e, f, g] ← fields "Block" d | none
  some ⟨← natsOf a, ← nOf b, ← nOf c, ← Span.ofD e, ← nOf f, ← nOf g⟩

def strOpt (o : Option String) : DataVal := optD (o.map sD)

def Site.toD (s : Site) : DataVal := con "Site" [strOpt s.callee, s.call.toD, natOpt s.parent]
def Site.ofD (d : DataVal) : Option Site := do
  let [a, b, c] ← fields "Site" d | none
  some ⟨← optOf sOf a, ← Span.ofD b, ← natOptOf c⟩

def Variable.toD (v : Variable) : DataVal :=
  con "Variable" [strOpt v.name, nD v.ty, nD v.repr, v.span.toD, natOpt v.storage, nD v.role, bD v.optimisedOut]
def Variable.ofD (d : DataVal) : Option Variable := do
  let [a, b, c, e, f, g, h] ← fields "Variable" d | none
  some ⟨← optOf sOf a, ← nOf b, ← nOf c, ← Span.ofD e, ← natOptOf f, ← nOf g, ← bOf h⟩

def DebugInfo.toD (x : DebugInfo) : DataVal := con "Debug" [x.span.toD, arrD Site.toD x.sites, arrD Variable.toD x.variables]
def DebugInfo.ofD (d : DataVal) : Option DebugInfo := do
  let [a, b, c] ← fields "Debug" d | none
  some ⟨← Span.ofD a, ← arrOf Site.ofD b, ← arrOf Variable.ofD c⟩

/-- A function as its object value: every field of `NMIR.Function`. -/
def Function.toD (f : Function) : DataVal :=
  con "Function" [sD f.symbol, sD f.written, sD f.module, sD f.span, arrD sD f.roots, f.flags.toD,
    arrD Argument.toD f.arguments, nD f.memory, f.target.toD, nD f.convention, f.returns.toD, f.tailReserve.toD,
    arrD Param.toD f.parameters, arrD (fun (b : Nat × String) => pairD (nD b.1) (sD b.2)) f.blobs,
    arrD Symbol.toD f.symbols, arrD Static.toD f.statics, natsD f.registers, arrD StackObj.toD f.stack,
    arrD Sig.toD f.signatures, arrD Inst.toD f.instructions, nD f.entry, arrD Block.toD f.blocks,
    arrD Term.toD f.terminators, f.debug.toD]

def Function.ofD (d : DataVal) : Option Function := do
  let [a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15, a16, a17, a18, a19, a20, a21, a22, a23,
    a24] ← fields "Function" d | none
  some { symbol := ← sOf a1, written := ← sOf a2, module := ← sOf a3, span := ← sOf a4, roots := ← arrOf sOf a5,
         flags := ← Flags.ofD a6, arguments := ← arrOf Argument.ofD a7, memory := ← nOf a8,
         target := ← Target.ofD a9, convention := ← nOf a10, returns := ← Returns.ofD a11,
         tailReserve := ← Tail.ofD a12, parameters := ← arrOf Param.ofD a13,
         blobs := ← arrOf (pairOf nOf sOf) a14, symbols := ← arrOf Symbol.ofD a15,
         statics := ← arrOf Static.ofD a16, registers := ← natsOf a17, stack := ← arrOf StackObj.ofD a18,
         signatures := ← arrOf Sig.ofD a19, instructions := ← arrOf Inst.ofD a20, entry := ← nOf a21,
         blocks := ← arrOf Block.ofD a22, terminators := ← arrOf Term.ofD a23, debug := ← DebugInfo.ofD a24 }

def Contract.toD (c : Contract) : DataVal :=
  con "Contract" [nD c.mode, nD c.examinationBudget, nD c.coalescingBudget, bD c.honorsAlwaysInline,
    bD c.keepsBoundsChecks, bD c.traceProbes, bD c.cTrace, nD c.inlineBudget, nD c.aggregateBudget,
    nD c.unrollBudget, nD c.leafInlineBudget, nD c.leafInlineGrowth, nD c.leafInlineRounds, nD c.inlineRounds]
def Contract.ofD (d : DataVal) : Option Contract := do
  let [a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14] ← fields "Contract" d | none
  some ⟨← nOf a1, ← nOf a2, ← nOf a3, ← bOf a4, ← bOf a5, ← bOf a6, ← bOf a7, ← nOf a8, ← nOf a9, ← nOf a10,
    ← nOf a11, ← nOf a12, ← nOf a13, ← nOf a14⟩

end NynPlugin.NMIR

namespace NynPlugin.NmirObj
open Noema NynPlugin.NMIR

/-- The module's header: everything in the file but the functions, which are named by their keys. -/
structure Header where
  producer : String
  maxOperands : Nat
  maxTargets : Nat
  contract : Contract
  vocabulary : Array (String × Array String)
  files : Array (Nat × String)
  reprs : Array ReprRow
  functions : Array String
  kernels : Array (String × ByteArray)
  externals : Array String

def Header.toD (h : Header) : DataVal :=
  con "Module" [sD h.producer, nD h.maxOperands, nD h.maxTargets, h.contract.toD,
    arrD (fun (v : String × Array String) => pairD (sD v.1) (arrD sD v.2)) h.vocabulary,
    arrD (fun (f : Nat × String) => pairD (nD f.1) (sD f.2)) h.files, arrD ReprRow.toD h.reprs,
    arrD sD h.functions, arrD (fun (k : String × ByteArray) => pairD (sD k.1) (yD k.2)) h.kernels,
    arrD sD h.externals]

def Header.ofD (d : DataVal) : Option Header := do
  let [a1, a2, a3, a4, a5, a6, a7, a8, a9, a10] ← fields "Module" d | none
  some ⟨← sOf a1, ← nOf a2, ← nOf a3, ← Contract.ofD a4, ← arrOf (pairOf sOf (arrOf sOf)) a5,
    ← arrOf (pairOf nOf sOf) a6, ← arrOf ReprRow.ofD a7, ← arrOf sOf a8, ← arrOf (pairOf sOf yOf) a9,
    ← arrOf sOf a10⟩

/-! ## Keys and ids -/

/-- A function's key: the program and its symbol.  The program name has no `:`. -/
def fnKey (program symbol : String) : String := program ++ ":" ++ symbol
def fnPrefix : String := "nmir.fn:"
def fnId (program symbol : String) : ObjId := fnPrefix ++ fnKey program symbol
def moduleId (program : String) : ObjId := "nmir.module:" ++ program

/-- The dialect declaration (`docs/plugins.md`, "The layer-2 dialect contract").  The constructs are the functions;
the module header is a support object, not a construct.  The rules are those of the translation to layer 3
(`NynPlugin.Nmir3`, WG-6646): `nmir.lower` defines a function by its lowering; the others are refusals: `nmir.adapt`
(the adapter refuses the function), `nmir.opcode` (an opcode the lowering does not cover), `nmir.incoming-area` (an
incoming-argument area outside a tail-call cycle), `nmir.width` (a type wider than 64 bits), `nmir.form` (a lowered
form the translation has no rule for), `nmir.callee` (it calls a refused function). -/
def dialect : Noema.Layer2.Dialect :=
  { name := "nmir"
    grammar := "nyn"
    kinds := [{ name := "fn", typeId := N "Function", idPrefix := fnPrefix }]
    rules := ["nmir.lower", "nmir.adapt", "nmir.opcode", "nmir.incoming-area", "nmir.width", "nmir.form", "nmir.callee"]
    keys := "<program>:<symbol>: the nyn program the NMIR was written for, and the function's own symbol" }

/-! ## Split and rebuild -/

/-- The header and the function objects of a module: `(key, value)` per function in file order.  `none` when two
functions share a symbol (the keys would collide) or the program name has a `:`. -/
def split (program : String) (m : Module) : Except String (Header × Array (String × DataVal)) := do
  if program.isEmpty || program.any (· == ':') then throw s!"program name `{program}` must be non-empty and have no `:`"
  let mut seen : Std.HashSet String := {}
  for f in m.functions do
    if seen.contains f.symbol then throw s!"two functions have the symbol `{f.symbol}`"
    seen := seen.insert f.symbol
  let fns := m.functions.map fun f => (fnKey program f.symbol, f.toD)
  let h : Header := ⟨m.producer, m.maxOperands, m.maxTargets, m.contract, m.vocabulary, m.files, m.reprs,
    fns.map (·.1), m.kernels, m.externals⟩
  return (h, fns)

/-- The module a header and its function objects make.  `fetch` gives a function object by key. -/
def rebuild (h : Header) (fetch : String → Option DataVal) : Except String Module := do
  let mut fs : Array Function := #[]
  for k in h.functions do
    match fetch k with
    | none => throw s!"no function object {k}"
    | some d =>
      match Function.ofD d with
      | none => throw s!"{k} is not a function object"
      | some f => fs := fs.push f
  return { producer := h.producer, maxOperands := h.maxOperands, maxTargets := h.maxTargets,
           contract := h.contract, vocabulary := h.vocabulary, files := h.files, reprs := h.reprs,
           functions := fs, kernels := h.kernels, externals := h.externals }

end NynPlugin.NmirObj
