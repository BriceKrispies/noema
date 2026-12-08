import Noema.Graph.Object
import RustMir.Blob
/-!
# Rust MIR as Noema value objects (WG-6440)

A decoded crate (`RustMir.Crate`) as first-order Noema data, so the code is in the store and queries read it there.

## Representation

One algebraic type per type of the model, field for field and constructor for constructor (`typeObjects`,
declared as `type` objects named `rust.mir.<Type>`).  Lists are `rust.mir.List`, options `rust.mir.Option`,
pairs `rust.mir.Pair` (each polymorphic).  Numbers are `int`, flags `bool`, string-table entries and constant
bytes `bytes` (any byte string is held exactly).

A crate is committed as

* `rust.mir.crate:<crate>`: one value of type `rust.mir.Tables` (the header, the strings, spans, defs, types,
  consts and allocs tables, and the ADT, impl, trait, alias and foreign records);
* `rust.mir.promoted:<crate>`: one value of type `rust.mir.PromotedGroup`, the crate's promoted bodies in blob order;
* `rust.mir.callees:<crate>`: one value of type `rust.mir.CalleeGroup`, the crate's callee records in blob order;
* `rust.mir.instances:<crate>`: one value of type `rust.mir.InstanceGroup`, the crate's monomorphised instance records
  and its ADT projection records, in blob order;
* `rust.mir.bodies:<crate>:<module>`: one value of type `rust.mir.BodyGroup` per module of the crate: its bodies in
  blob order, each with its place in the blob (its ordinal).  The module is the unique path of the item up to its
  first `{...}` segment (an impl, a closure, a constant), or without its last segment (a function): the unit a
  source file is.  A module keeps its id when other modules change, and only the modules whose bodies changed get new
  content.  (One object per body would be 44,248 objects for rho; the store's commit and load costs grow with the
  number of objects in a snapshot, WG-6436, so the module is the grain.)

Indices inside a body (types, defs, spans, strings) are the crate's table indices, as in the blob.  A body's
content id therefore changes when the tables are renumbered (the export interns in order of first use); an
unchanged export gives the same ids and the same content ids everywhere.

`Crate.toTables`/`Body.toD` and `Tables.ofD`/`Body.ofD` are inverse (the tool checks, per crate, that a crate read
back from the store re-encodes to the exporter's blob).  Everything here is pure.
-/
set_option linter.unusedSimpArgs false

namespace RustMir
open Noema (DataVal TypeId ObjId SemObject)

/-- Noema's own type language (the model has a `Ty` of its own). -/
abbrev NTy := Noema.Ty

def T (n : String) : TypeId := "rust.mir." ++ n
def tList : TypeId := T "List"
def tOpt : TypeId := T "Option"
def tPair : TypeId := T "Pair"

/-! ## Building values -/

def nD (n : Nat) : DataVal := .lit (.int (Int.ofNat n))
def bD (b : Bool) : DataVal := .lit (.bool b)
def finD' {n : Nat} (f : Fin n) : DataVal := nD f.val
def u8D (b : UInt8) : DataVal := nD b.toNat
def con (t : String) (k : Nat) (args : List DataVal) : DataVal := .con (T t) k args
def lstD (xs : List DataVal) : DataVal := xs.foldr (fun x acc => .con tList 1 [x, acc]) (.con tList 0 [])
def optD' : Option DataVal → DataVal
  | none => .con tOpt 0 []
  | some x => .con tOpt 1 [x]
def pairD' (a b : DataVal) : DataVal := .con tPair 0 [a, b]

/-! ## Reading values back -/

def nOf : DataVal → Option Nat
  | .lit (.int i) => if i < 0 then none else some i.toNat
  | _ => none

def bOf : DataVal → Option Bool
  | .lit (.bool b) => some b
  | _ => none

def u8Of (d : DataVal) : Option UInt8 := do
  let n ← nOf d
  if n < 256 then some (UInt8.ofNat n) else none

def finOf (n : Nat) (d : DataVal) : Option (Fin n) := do
  let k ← nOf d
  if h : k < n then some ⟨k, h⟩ else none

def bytesOf : DataVal → Option ByteArray
  | .lit (.bytes b) => some b
  | _ => none

/-- A list's items; the fuel is only a bound (a list is never longer). -/
def lstOfAux {α : Type} (f : DataVal → Option α) : Nat → DataVal → List α → Option (List α)
  | 0, _, _ => none
  | _ + 1, .con t 0 [], acc => if t == tList then some acc.reverse else none
  | fuel + 1, .con t 1 [x, rest], acc =>
    if t == tList then
      match f x with
      | some a => lstOfAux f fuel rest (a :: acc)
      | none => none
    else none
  | _, _, _ => none

def lstOf {α : Type} (f : DataVal → Option α) (d : DataVal) : Option (List α) :=
  lstOfAux f 1000000000000 d []

def optOf {α : Type} (f : DataVal → Option α) : DataVal → Option (Option α)
  | .con t 0 [] => if t == tOpt then some none else none
  | .con t 1 [x] => if t == tOpt then (f x).map some else none
  | _ => none

def pairOf {α β : Type} (f : DataVal → Option α) (g : DataVal → Option β) : DataVal → Option (α × β)
  | .con t 0 [a, b] => if t == tPair then do some (← f a, ← g b) else none
  | _ => none

/-! ## Type declarations -/

def iT : NTy := .int
def bT : NTy := .bool
def aT (n : String) : NTy := .adt (T n) []
def lT (t : NTy) : NTy := .adt tList [t]
def oT (t : NTy) : NTy := .adt tOpt [t]
def pT (a b : NTy) : NTy := .adt tPair [a, b]

def decl (n : String) (ctors : List (String × List NTy)) (arity : Nat := 0) : ObjId × SemObject :=
  (T n, .type ⟨arity, ctors.map fun (c, fs) => ⟨c, fs⟩⟩)

def intN (n : Nat) : List NTy := List.replicate n iT

/-- Every type of the representation, in dependency-free order (a type may name any other). -/
def typeObjects : List (ObjId × SemObject) :=
  [(tList, .type ⟨1, [⟨"Nil", []⟩, ⟨"Cons", [.tvar 0, .adt tList [.tvar 0]]⟩]⟩),
   (tOpt, .type ⟨1, [⟨"None", []⟩, ⟨"Some", [.tvar 0]⟩]⟩),
   (tPair, .type ⟨2, [⟨"Pair", [.tvar 0, .tvar 1]⟩]⟩),
   decl "GArg" [("Lifetime", []), ("Ty", [iT]), ("Const", [iT])],
   decl "Term" [("Ty", [iT]), ("Const", [iT])],
   decl "Span" [("Span", intN 5)],
   decl "DefRef" [("DefRef", intN 5)],
   decl "DynPred" [("Trait", [iT, lT (aT "GArg")]), ("Proj", [iT, lT (aT "GArg"), aT "Term"]), ("Auto", [iT])],
   decl "Ty"
     [("Bool", []), ("Char", []), ("Sint", [iT]), ("Uint", [iT]), ("Float", [iT]),
      ("Adt", [iT, lT (aT "GArg")]), ("ForeignTy", [iT]), ("Str", []), ("Array", [iT, iT]), ("Pattern", [iT]),
      ("Slice", [iT]), ("RawPtr", [bT, iT]), ("Ref", [bT, iT]), ("FnItem", [iT, lT (aT "GArg")]),
      ("FnPtr", [bT, bT, iT, lT iT]), ("UnsafeBinder", []), ("Dyn", [lT (aT "DynPred")]),
      ("Closure", [iT, lT (aT "GArg")]), ("CoroutineClosure", [iT, lT (aT "GArg")]),
      ("Coroutine", [iT, lT (aT "GArg")]), ("CoroutineWitness", [iT, lT (aT "GArg")]), ("Never", []),
      ("Tuple", [lT iT]), ("Alias", [iT, iT, lT (aT "GArg")]), ("Param", [iT, iT]), ("Bound", []),
      ("Placeholder", []), ("Infer", []), ("Error", [])],
   decl "ValTree" [("Leaf", [iT, iT]), ("Branch", [lT iT]), ("Other", [])],
   decl "Const"
     [("Value", [iT, aT "ValTree"]), ("Param", [iT, iT]), ("Unevaluated", [iT, lT (aT "GArg")]), ("Infer", []),
      ("Bound", []), ("Placeholder", []), ("Error", []), ("Expr", [])],
   decl "Alloc"
     [("Memory", [bT, iT, .bytes, lT (pT iT iT), lT (pT iT iT)]), ("Static", [iT, bT]),
      ("Function", [iT, lT (aT "GArg")]), ("Vtable", [iT]), ("TypeId", []), ("Deep", [])],
   decl "ParamKind" [("Lifetime", []), ("Ty", [bT, bT]), ("Const", [bT])],
   decl "Param" [("Param", [aT "ParamKind", iT, iT])],
   decl "Pred"
     [("Trait", [iT, iT, lT (aT "GArg")]), ("Proj", [iT, lT (aT "GArg"), aT "Term"]), ("RegionOutlives", [iT, iT]),
      ("TyOutlives", [iT]), ("ConstArgHasType", []), ("WellFormed", []), ("ConstEvaluatable", []),
      ("HostEffect", []), ("UnstableFeature", [])],
   decl "Generics" [("Generics", [iT, lT (aT "Param"), lT (aT "Pred")])],
   decl "Field" [("Field", [iT, bT, iT])],
   decl "Variant" [("Variant", [iT, iT, oT iT, lT (aT "Field")])],
   decl "AdtDef" [("AdtDef", [iT, iT, iT, aT "Generics", iT, lT (aT "Variant")])],
   decl "TraitRef" [("TraitRef", [iT, lT (aT "GArg"), iT, bT])],
   decl "ImplItem" [("ImplItem", [iT, oT iT, oT iT])],
   decl "ImplDef" [("ImplDef", [iT, aT "Generics", iT, oT (aT "TraitRef"), lT (aT "ImplItem")])],
   decl "TraitItem" [("TraitItem", [iT, bT])],
   decl "TraitDef" [("TraitDef", [iT, aT "Generics", bT, bT, bT, lT (aT "TraitItem")])],
   decl "Proj"
     [("Deref", []), ("Field", [iT, iT]), ("Index", [iT]), ("ConstIndex", [iT, iT, bT]),
      ("Subslice", [iT, iT, bT]), ("Downcast", [iT]), ("OpaqueCast", [iT]), ("UnwrapBinder", [iT])],
   decl "Place" [("Place", [iT, lT (aT "Proj")])],
   decl "ConstValue"
     [("ScalarInt", [iT, iT]), ("ScalarPtr", [iT, iT]), ("ZeroSized", []), ("Slice", [iT, iT]),
      ("Indirect", [iT, iT])],
   decl "Constant"
     [("TypeLevel", [iT, iT]), ("Unevaluated", [iT, iT, lT (aT "GArg"), oT iT]), ("Value", [iT, aT "ConstValue"])],
   decl "Operand"
     [("Copy", [aT "Place"]), ("Move", [aT "Place"]), ("Const", [aT "Constant"]), ("RuntimeCheck", [iT])],
   decl "CastKind"
     [("ExposeProvenance", []), ("WithExposedProvenance", []), ("PtrCoercion", [iT, iT]), ("IntToInt", []),
      ("FloatToInt", []), ("FloatToFloat", []), ("IntToFloat", []), ("PtrToPtr", []), ("FnPtrToPtr", []),
      ("Transmute", []), ("Subtype", [])],
   decl "AggKind"
     [("Array", [iT]), ("Tuple", []), ("Adt", [iT, iT, lT (aT "GArg"), oT iT]), ("Closure", [iT, lT (aT "GArg")]),
      ("Coroutine", [iT, lT (aT "GArg")]), ("CoroutineClosure", [iT, lT (aT "GArg")]), ("RawPtr", [iT, bT])],
   decl "Rvalue"
     [("Use", [aT "Operand"]), ("Repeat", [aT "Operand", iT]), ("Ref", [iT, aT "Place"]), ("ThreadLocalRef", [iT]),
      ("RawPtr", [iT, aT "Place"]), ("Cast", [aT "CastKind", aT "Operand", iT]),
      ("Binary", [iT, aT "Operand", aT "Operand"]), ("Unary", [iT, aT "Operand"]), ("Discriminant", [aT "Place"]),
      ("Aggregate", [aT "AggKind", lT (aT "Operand")]), ("CopyForDeref", [aT "Place"]),
      ("WrapUnsafeBinder", [aT "Operand", iT])],
   decl "StmtKind"
     [("Assign", [aT "Place", aT "Rvalue"]), ("FakeRead", [iT, aT "Place"]), ("SetDiscriminant", [aT "Place", iT]),
      ("StorageLive", [iT]), ("StorageDead", [iT]), ("Retag", [iT, aT "Place"]), ("PlaceMention", [aT "Place"]),
      ("AscribeUserType", [aT "Place", iT]), ("Coverage", []), ("Assume", [aT "Operand"]),
      ("CopyNonoverlapping", [aT "Operand", aT "Operand", aT "Operand"]), ("ConstEvalCounter", []), ("Nop", []),
      ("BackwardIncompatibleDropHint", [aT "Place", iT])],
   decl "Stmt" [("Stmt", [iT, aT "StmtKind"])],
   decl "Unwind" [("Continue", []), ("Unreachable", []), ("Terminate", [iT]), ("Cleanup", [iT])],
   decl "AssertMsg"
     [("BoundsCheck", [aT "Operand", aT "Operand"]), ("Overflow", [iT, aT "Operand", aT "Operand"]),
      ("OverflowNeg", [aT "Operand"]), ("DivisionByZero", [aT "Operand"]), ("RemainderByZero", [aT "Operand"]),
      ("ResumedAfterReturn", []), ("ResumedAfterPanic", []), ("ResumedAfterDrop", []),
      ("MisalignedPointer", [aT "Operand", aT "Operand"]), ("NullPointerDereference", []),
      ("InvalidEnumConstruction", [aT "Operand"])],
   decl "Resolution"
     [("Unknown", []), ("Item", [iT, lT (aT "GArg")]), ("Virtual", [iT, iT, lT (aT "GArg")]),
      ("Generic", [iT, lT (aT "GArg")]), ("Intrinsic", [iT, lT (aT "GArg")]), ("Shim", [iT, iT, lT (aT "GArg")]),
      ("FnPointer", []), ("Closure", [])],
   decl "TermKind"
     [("Goto", [iT]), ("SwitchInt", [aT "Operand", lT (pT iT iT), iT]), ("UnwindResume", []),
      ("UnwindTerminate", [iT]), ("Return", []), ("Unreachable", []),
      ("Drop", [aT "Place", iT, aT "Unwind", bT]),
      ("Call", [aT "Operand", lT (aT "Operand"), aT "Place", oT iT, aT "Unwind", iT, aT "Resolution"]),
      ("TailCall", [aT "Operand", lT (aT "Operand"), aT "Resolution"]),
      ("Assert", [aT "Operand", bT, aT "AssertMsg", iT, aT "Unwind"]), ("Yield", []), ("CoroutineDrop", []),
      ("FalseEdge", [iT, iT]), ("FalseUnwind", [iT, aT "Unwind"]), ("InlineAsm", [iT, lT iT, aT "Unwind"])],
   decl "Terminator" [("Terminator", [iT, aT "TermKind"])],
   decl "Block" [("Block", [bT, lT (aT "Stmt"), aT "Terminator"])],
   decl "Sig" [("Sig", [bT, bT, iT, lT iT, lT (lT iT)])],
   decl "Local" [("Local", [iT, bT, iT])],
   decl "DebugVal" [("Place", [aT "Place"]), ("Const", [])],
   decl "DebugInfo" [("DebugInfo", [iT, iT, aT "DebugVal"])],
   decl "Body"
     [("Body", [iT, iT, oT (aT "Sig"), aT "Generics", iT, iT, lT (aT "Local"), lT (aT "DebugInfo"),
        lT (aT "Block")])],
   decl "PromotedBody"
     [("PromotedBody", [iT, iT, iT, lT (aT "Local"), lT (aT "DebugInfo"), lT (aT "Block")])],
   decl "PromotedGroup" [("PromotedGroup", [lT (aT "PromotedBody")])],
   decl "CalleeDef" [("CalleeDef", [iT, oT (aT "Sig"), aT "Generics"])],
   decl "CalleeGroup" [("CalleeGroup", [lT (aT "CalleeDef")])],
   decl "InstanceBody"
     [("InstanceBody", [iT, lT (aT "GArg"), oT (aT "Sig"), iT, iT, lT (aT "Local"), lT (aT "DebugInfo"),
        lT (aT "Block")])],
   decl "AdtProj" [("AdtProj", [iT, lT iT])],
   decl "InstanceGroup" [("InstanceGroup", [lT (aT "InstanceBody"), lT (aT "AdtProj")])],
   decl "BodyAt" [("BodyAt", [iT, aT "Body"])],
   decl "BodyGroup" [("BodyGroup", [lT (aT "BodyAt")])],
   decl "Tables"
     [("Tables", [iT, iT, iT, bT, lT .bytes, lT (aT "Span"), lT (aT "DefRef"), lT (aT "Ty"), lT (aT "Const"),
        lT (aT "Alloc"), lT (aT "AdtDef"), lT (aT "ImplDef"), lT (aT "TraitDef"), lT (pT iT iT), lT iT])]]

/-! ## Values of the model's types -/

def GArg.toD : GArg → DataVal
  | .lifetime => con "GArg" 0 []
  | .ty t => con "GArg" 1 [nD t]
  | .const c => con "GArg" 2 [nD c]

def GArg.ofD : DataVal → Option GArg
  | .con _ 0 [] => some .lifetime
  | .con _ 1 [t] => do some (.ty (← nOf t))
  | .con _ 2 [c] => do some (.const (← nOf c))
  | _ => none

def Term.toD : Term → DataVal
  | .ty t => con "Term" 0 [nD t]
  | .const c => con "Term" 1 [nD c]

def Term.ofD : DataVal → Option Term
  | .con _ 0 [t] => do some (.ty (← nOf t))
  | .con _ 1 [c] => do some (.const (← nOf c))
  | _ => none

def Span.toD (s : Span) : DataVal := con "Span" 0 [nD s.file, nD s.lineLo, nD s.colLo, nD s.lineHi, nD s.colHi]

def Span.ofD : DataVal → Option Span
  | .con _ 0 [a, b, c, d, e] => do some ⟨← nOf a, ← nOf b, ← nOf c, ← nOf d, ← nOf e⟩
  | _ => none

def DefRef.toD (d : DefRef) : DataVal :=
  con "DefRef" 0 [finD' d.kind, finD' d.cls, nD d.crate, nD d.path, nD d.display]

def DefRef.ofD : DataVal → Option DefRef
  | .con _ 0 [a, b, c, d, e] => do some ⟨← finOf 32 a, ← finOf 5 b, ← nOf c, ← nOf d, ← nOf e⟩
  | _ => none

def DynPred.toD : DynPred → DataVal
  | .trait d a => con "DynPred" 0 [nD d, lstD (a.map GArg.toD)]
  | .proj d a t => con "DynPred" 1 [nD d, lstD (a.map GArg.toD), t.toD]
  | .auto d => con "DynPred" 2 [nD d]

def DynPred.ofD : DataVal → Option DynPred
  | .con _ 0 [d, a] => do some (.trait (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 1 [d, a, t] => do some (.proj (← nOf d) (← lstOf GArg.ofD a) (← Term.ofD t))
  | .con _ 2 [d] => do some (.auto (← nOf d))
  | _ => none

def Ty.toD : Ty → DataVal
  | .bool => con "Ty" 0 []
  | .char => con "Ty" 1 []
  | .sint k => con "Ty" 2 [finD' k]
  | .uint k => con "Ty" 3 [finD' k]
  | .float k => con "Ty" 4 [finD' k]
  | .adt d a => con "Ty" 5 [nD d, lstD (a.map GArg.toD)]
  | .foreignTy d => con "Ty" 6 [nD d]
  | .str => con "Ty" 7 []
  | .array t n => con "Ty" 8 [nD t, nD n]
  | .pattern t => con "Ty" 9 [nD t]
  | .slice t => con "Ty" 10 [nD t]
  | .rawPtr m t => con "Ty" 11 [bD m, nD t]
  | .ref m t => con "Ty" 12 [bD m, nD t]
  | .fnItem d a => con "Ty" 13 [nD d, lstD (a.map GArg.toD)]
  | .fnPtr u v abi tys => con "Ty" 14 [bD u, bD v, nD abi, lstD (tys.map nD)]
  | .unsafeBinder => con "Ty" 15 []
  | .dyn ps => con "Ty" 16 [lstD (ps.map DynPred.toD)]
  | .closure d a => con "Ty" 17 [nD d, lstD (a.map GArg.toD)]
  | .coroutineClosure d a => con "Ty" 18 [nD d, lstD (a.map GArg.toD)]
  | .coroutine d a => con "Ty" 19 [nD d, lstD (a.map GArg.toD)]
  | .coroutineWitness d a => con "Ty" 20 [nD d, lstD (a.map GArg.toD)]
  | .never => con "Ty" 21 []
  | .tuple tys => con "Ty" 22 [lstD (tys.map nD)]
  | .alias k d a => con "Ty" 23 [finD' k, nD d, lstD (a.map GArg.toD)]
  | .param i n => con "Ty" 24 [nD i, nD n]
  | .bound => con "Ty" 25 []
  | .placeholder => con "Ty" 26 []
  | .infer => con "Ty" 27 []
  | .error => con "Ty" 28 []

def Ty.ofD : DataVal → Option Ty
  | .con _ 0 [] => some .bool
  | .con _ 1 [] => some .char
  | .con _ 2 [k] => do some (.sint (← finOf 6 k))
  | .con _ 3 [k] => do some (.uint (← finOf 6 k))
  | .con _ 4 [k] => do some (.float (← finOf 4 k))
  | .con _ 5 [d, a] => do some (.adt (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 6 [d] => do some (.foreignTy (← nOf d))
  | .con _ 7 [] => some .str
  | .con _ 8 [t, n] => do some (.array (← nOf t) (← nOf n))
  | .con _ 9 [t] => do some (.pattern (← nOf t))
  | .con _ 10 [t] => do some (.slice (← nOf t))
  | .con _ 11 [m, t] => do some (.rawPtr (← bOf m) (← nOf t))
  | .con _ 12 [m, t] => do some (.ref (← bOf m) (← nOf t))
  | .con _ 13 [d, a] => do some (.fnItem (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 14 [u, v, abi, tys] => do some (.fnPtr (← bOf u) (← bOf v) (← nOf abi) (← lstOf nOf tys))
  | .con _ 15 [] => some .unsafeBinder
  | .con _ 16 [ps] => do some (.dyn (← lstOf DynPred.ofD ps))
  | .con _ 17 [d, a] => do some (.closure (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 18 [d, a] => do some (.coroutineClosure (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 19 [d, a] => do some (.coroutine (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 20 [d, a] => do some (.coroutineWitness (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 21 [] => some .never
  | .con _ 22 [tys] => do some (.tuple (← lstOf nOf tys))
  | .con _ 23 [k, d, a] => do some (.alias (← finOf 4 k) (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 24 [i, n] => do some (.param (← nOf i) (← nOf n))
  | .con _ 25 [] => some .bound
  | .con _ 26 [] => some .placeholder
  | .con _ 27 [] => some .infer
  | .con _ 28 [] => some .error
  | _ => none

def ValTree.toD : ValTree → DataVal
  | .leaf s b => con "ValTree" 0 [u8D s, nD b]
  | .branch cs => con "ValTree" 1 [lstD (cs.map nD)]
  | .other => con "ValTree" 2 []

def ValTree.ofD : DataVal → Option ValTree
  | .con _ 0 [s, b] => do some (.leaf (← u8Of s) (← nOf b))
  | .con _ 1 [cs] => do some (.branch (← lstOf nOf cs))
  | .con _ 2 [] => some .other
  | _ => none

def Const.toD : Const → DataVal
  | .value t v => con "Const" 0 [nD t, v.toD]
  | .param i n => con "Const" 1 [nD i, nD n]
  | .unevaluated d a => con "Const" 2 [nD d, lstD (a.map GArg.toD)]
  | .infer => con "Const" 3 []
  | .bound => con "Const" 4 []
  | .placeholder => con "Const" 5 []
  | .error => con "Const" 6 []
  | .expr => con "Const" 7 []

def Const.ofD : DataVal → Option Const
  | .con _ 0 [t, v] => do some (.value (← nOf t) (← ValTree.ofD v))
  | .con _ 1 [i, n] => do some (.param (← nOf i) (← nOf n))
  | .con _ 2 [d, a] => do some (.unevaluated (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 3 [] => some .infer
  | .con _ 4 [] => some .bound
  | .con _ 5 [] => some .placeholder
  | .con _ 6 [] => some .error
  | .con _ 7 [] => some .expr
  | _ => none

def natPairD (p : Nat × Nat) : DataVal := pairD' (nD p.1) (nD p.2)

def Alloc.toD : Alloc → DataVal
  | .memory m a b u r =>
    con "Alloc" 0 [bD m, nD a, .lit (.bytes b), lstD (u.map natPairD), lstD (r.map natPairD)]
  | .static d m => con "Alloc" 1 [nD d, bD m]
  | .function d a => con "Alloc" 2 [nD d, lstD (a.map GArg.toD)]
  | .vtable t => con "Alloc" 3 [nD t]
  | .typeId => con "Alloc" 4 []
  | .deep => con "Alloc" 5 []

def Alloc.ofD : DataVal → Option Alloc
  | .con _ 0 [m, a, b, u, r] => do
    some (.memory (← bOf m) (← nOf a) (← bytesOf b) (← lstOf (pairOf nOf nOf) u) (← lstOf (pairOf nOf nOf) r))
  | .con _ 1 [d, m] => do some (.static (← nOf d) (← bOf m))
  | .con _ 2 [d, a] => do some (.function (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 3 [t] => do some (.vtable (← nOf t))
  | .con _ 4 [] => some .typeId
  | .con _ 5 [] => some .deep
  | _ => none

def ParamKind.toD : ParamKind → DataVal
  | .lifetime => con "ParamKind" 0 []
  | .ty d s => con "ParamKind" 1 [bD d, bD s]
  | .const d => con "ParamKind" 2 [bD d]

def ParamKind.ofD : DataVal → Option ParamKind
  | .con _ 0 [] => some .lifetime
  | .con _ 1 [d, s] => do some (.ty (← bOf d) (← bOf s))
  | .con _ 2 [d] => do some (.const (← bOf d))
  | _ => none

def Param.toD (p : Param) : DataVal := con "Param" 0 [p.kind.toD, nD p.index, nD p.name]

def Param.ofD : DataVal → Option Param
  | .con _ 0 [k, i, n] => do some ⟨← ParamKind.ofD k, ← nOf i, ← nOf n⟩
  | _ => none

def Pred.toD : Pred → DataVal
  | .trait p d a => con "Pred" 0 [finD' p, nD d, lstD (a.map GArg.toD)]
  | .proj d a t => con "Pred" 1 [nD d, lstD (a.map GArg.toD), t.toD]
  | .regionOutlives a b => con "Pred" 2 [nD a, nD b]
  | .tyOutlives t => con "Pred" 3 [nD t]
  | .constArgHasType => con "Pred" 4 []
  | .wellFormed => con "Pred" 5 []
  | .constEvaluatable => con "Pred" 6 []
  | .hostEffect => con "Pred" 7 []
  | .unstableFeature => con "Pred" 8 []

def Pred.ofD : DataVal → Option Pred
  | .con _ 0 [p, d, a] => do some (.trait (← finOf 2 p) (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 1 [d, a, t] => do some (.proj (← nOf d) (← lstOf GArg.ofD a) (← Term.ofD t))
  | .con _ 2 [a, b] => do some (.regionOutlives (← nOf a) (← nOf b))
  | .con _ 3 [t] => do some (.tyOutlives (← nOf t))
  | .con _ 4 [] => some .constArgHasType
  | .con _ 5 [] => some .wellFormed
  | .con _ 6 [] => some .constEvaluatable
  | .con _ 7 [] => some .hostEffect
  | .con _ 8 [] => some .unstableFeature
  | _ => none

def Generics.toD (g : Generics) : DataVal :=
  con "Generics" 0 [nD g.parentCount, lstD (g.params.map Param.toD), lstD (g.preds.map Pred.toD)]

def Generics.ofD : DataVal → Option Generics
  | .con _ 0 [c, ps, qs] => do some ⟨← nOf c, ← lstOf Param.ofD ps, ← lstOf Pred.ofD qs⟩
  | _ => none

def Field.toD (f : Field) : DataVal := con "Field" 0 [nD f.name, bD f.isPublic, nD f.ty]

def Field.ofD : DataVal → Option Field
  | .con _ 0 [n, p, t] => do some ⟨← nOf n, ← bOf p, ← nOf t⟩
  | _ => none

def Variant.toD (v : Variant) : DataVal :=
  con "Variant" 0 [nD v.name, finD' v.ctor, optD' (v.discr.map nD), lstD (v.fields.map Field.toD)]

def Variant.ofD : DataVal → Option Variant
  | .con _ 0 [n, c, d, fs] => do some ⟨← nOf n, ← finOf 3 c, ← optOf nOf d, ← lstOf Field.ofD fs⟩
  | _ => none

def AdtDef.toD (a : AdtDef) : DataVal :=
  con "AdtDef" 0 [nD a.def_, finD' a.kind, u8D a.repr, a.generics.toD, nD a.span, lstD (a.variants.map Variant.toD)]

def AdtDef.ofD : DataVal → Option AdtDef
  | .con _ 0 [d, k, r, g, s, vs] => do
    some ⟨← nOf d, ← finOf 3 k, ← u8Of r, ← Generics.ofD g, ← nOf s, ← lstOf Variant.ofD vs⟩
  | _ => none

def TraitRef.toD (t : TraitRef) : DataVal :=
  con "TraitRef" 0 [nD t.trait, lstD (t.args.map GArg.toD), finD' t.polarity, bD t.unsafe_]

def TraitRef.ofD : DataVal → Option TraitRef
  | .con _ 0 [t, a, p, u] => do some ⟨← nOf t, ← lstOf GArg.ofD a, ← finOf 3 p, ← bOf u⟩
  | _ => none

def ImplItem.toD (i : ImplItem) : DataVal :=
  con "ImplItem" 0 [nD i.def_, optD' (i.traitItem.map nD), optD' (i.value.map nD)]

def ImplItem.ofD : DataVal → Option ImplItem
  | .con _ 0 [d, t, v] => do some ⟨← nOf d, ← optOf nOf t, ← optOf nOf v⟩
  | _ => none

def ImplDef.toD (i : ImplDef) : DataVal :=
  con "ImplDef" 0 [nD i.def_, i.generics.toD, nD i.selfTy, optD' (i.traitRef.map TraitRef.toD),
    lstD (i.items.map ImplItem.toD)]

def ImplDef.ofD : DataVal → Option ImplDef
  | .con _ 0 [d, g, s, t, is] => do
    some ⟨← nOf d, ← Generics.ofD g, ← nOf s, ← optOf TraitRef.ofD t, ← lstOf ImplItem.ofD is⟩
  | _ => none

def TraitItem.toD (i : TraitItem) : DataVal := con "TraitItem" 0 [nD i.def_, bD i.hasDefault]

def TraitItem.ofD : DataVal → Option TraitItem
  | .con _ 0 [d, h] => do some ⟨← nOf d, ← bOf h⟩
  | _ => none

def TraitDef.toD (t : TraitDef) : DataVal :=
  con "TraitDef" 0 [nD t.def_, t.generics.toD, bD t.unsafe_, bD t.dynCompatible, bD t.auto,
    lstD (t.items.map TraitItem.toD)]

def TraitDef.ofD : DataVal → Option TraitDef
  | .con _ 0 [d, g, u, c, a, is] => do
    some ⟨← nOf d, ← Generics.ofD g, ← bOf u, ← bOf c, ← bOf a, ← lstOf TraitItem.ofD is⟩
  | _ => none

def Proj.toD : Proj → DataVal
  | .deref => con "Proj" 0 []
  | .field i t => con "Proj" 1 [nD i, nD t]
  | .index l => con "Proj" 2 [nD l]
  | .constIndex o m e => con "Proj" 3 [nD o, nD m, bD e]
  | .subslice a b e => con "Proj" 4 [nD a, nD b, bD e]
  | .downcast v => con "Proj" 5 [nD v]
  | .opaqueCast t => con "Proj" 6 [nD t]
  | .unwrapBinder t => con "Proj" 7 [nD t]

def Proj.ofD : DataVal → Option Proj
  | .con _ 0 [] => some .deref
  | .con _ 1 [i, t] => do some (.field (← nOf i) (← nOf t))
  | .con _ 2 [l] => do some (.index (← nOf l))
  | .con _ 3 [o, m, e] => do some (.constIndex (← nOf o) (← nOf m) (← bOf e))
  | .con _ 4 [a, b, e] => do some (.subslice (← nOf a) (← nOf b) (← bOf e))
  | .con _ 5 [v] => do some (.downcast (← nOf v))
  | .con _ 6 [t] => do some (.opaqueCast (← nOf t))
  | .con _ 7 [t] => do some (.unwrapBinder (← nOf t))
  | _ => none

def Place.toD (p : Place) : DataVal := con "Place" 0 [nD p.loc, lstD (p.projs.map Proj.toD)]

def Place.ofD : DataVal → Option Place
  | .con _ 0 [l, ps] => do some ⟨← nOf l, ← lstOf Proj.ofD ps⟩
  | _ => none

def ConstValue.toD : ConstValue → DataVal
  | .scalarInt s b => con "ConstValue" 0 [u8D s, nD b]
  | .scalarPtr a o => con "ConstValue" 1 [nD a, nD o]
  | .zeroSized => con "ConstValue" 2 []
  | .slice a l => con "ConstValue" 3 [nD a, nD l]
  | .indirect a o => con "ConstValue" 4 [nD a, nD o]

def ConstValue.ofD : DataVal → Option ConstValue
  | .con _ 0 [s, b] => do some (.scalarInt (← u8Of s) (← nOf b))
  | .con _ 1 [a, o] => do some (.scalarPtr (← nOf a) (← nOf o))
  | .con _ 2 [] => some .zeroSized
  | .con _ 3 [a, l] => do some (.slice (← nOf a) (← nOf l))
  | .con _ 4 [a, o] => do some (.indirect (← nOf a) (← nOf o))
  | _ => none

def Constant.toD : Constant → DataVal
  | .typeLevel t c => con "Constant" 0 [nD t, nD c]
  | .unevaluated t d a p => con "Constant" 1 [nD t, nD d, lstD (a.map GArg.toD), optD' (p.map nD)]
  | .value t v => con "Constant" 2 [nD t, v.toD]

def Constant.ofD : DataVal → Option Constant
  | .con _ 0 [t, c] => do some (.typeLevel (← nOf t) (← nOf c))
  | .con _ 1 [t, d, a, p] => do some (.unevaluated (← nOf t) (← nOf d) (← lstOf GArg.ofD a) (← optOf nOf p))
  | .con _ 2 [t, v] => do some (.value (← nOf t) (← ConstValue.ofD v))
  | _ => none

def Operand.toD : Operand → DataVal
  | .copy p => con "Operand" 0 [p.toD]
  | .move p => con "Operand" 1 [p.toD]
  | .const c => con "Operand" 2 [c.toD]
  | .runtimeCheck k => con "Operand" 3 [finD' k]

def Operand.ofD : DataVal → Option Operand
  | .con _ 0 [p] => do some (.copy (← Place.ofD p))
  | .con _ 1 [p] => do some (.move (← Place.ofD p))
  | .con _ 2 [c] => do some (.const (← Constant.ofD c))
  | .con _ 3 [k] => do some (.runtimeCheck (← finOf 3 k))
  | _ => none

def CastKind.toD : CastKind → DataVal
  | .exposeProvenance => con "CastKind" 0 []
  | .withExposedProvenance => con "CastKind" 1 []
  | .ptrCoercion c s => con "CastKind" 2 [finD' c, finD' s]
  | .intToInt => con "CastKind" 3 []
  | .floatToInt => con "CastKind" 4 []
  | .floatToFloat => con "CastKind" 5 []
  | .intToFloat => con "CastKind" 6 []
  | .ptrToPtr => con "CastKind" 7 []
  | .fnPtrToPtr => con "CastKind" 8 []
  | .transmute => con "CastKind" 9 []
  | .subtype => con "CastKind" 10 []

def CastKind.ofD : DataVal → Option CastKind
  | .con _ 0 [] => some .exposeProvenance
  | .con _ 1 [] => some .withExposedProvenance
  | .con _ 2 [c, s] => do some (.ptrCoercion (← finOf 6 c) (← finOf 2 s))
  | .con _ 3 [] => some .intToInt
  | .con _ 4 [] => some .floatToInt
  | .con _ 5 [] => some .floatToFloat
  | .con _ 6 [] => some .intToFloat
  | .con _ 7 [] => some .ptrToPtr
  | .con _ 8 [] => some .fnPtrToPtr
  | .con _ 9 [] => some .transmute
  | .con _ 10 [] => some .subtype
  | _ => none

def AggKind.toD : AggKind → DataVal
  | .array t => con "AggKind" 0 [nD t]
  | .tuple => con "AggKind" 1 []
  | .adt d v a f => con "AggKind" 2 [nD d, nD v, lstD (a.map GArg.toD), optD' (f.map nD)]
  | .closure d a => con "AggKind" 3 [nD d, lstD (a.map GArg.toD)]
  | .coroutine d a => con "AggKind" 4 [nD d, lstD (a.map GArg.toD)]
  | .coroutineClosure d a => con "AggKind" 5 [nD d, lstD (a.map GArg.toD)]
  | .rawPtr t m => con "AggKind" 6 [nD t, bD m]

def AggKind.ofD : DataVal → Option AggKind
  | .con _ 0 [t] => do some (.array (← nOf t))
  | .con _ 1 [] => some .tuple
  | .con _ 2 [d, v, a, f] => do some (.adt (← nOf d) (← nOf v) (← lstOf GArg.ofD a) (← optOf nOf f))
  | .con _ 3 [d, a] => do some (.closure (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 4 [d, a] => do some (.coroutine (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 5 [d, a] => do some (.coroutineClosure (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 6 [t, m] => do some (.rawPtr (← nOf t) (← bOf m))
  | _ => none

def Rvalue.toD : Rvalue → DataVal
  | .use o => con "Rvalue" 0 [o.toD]
  | .repeat_ o n => con "Rvalue" 1 [o.toD, nD n]
  | .ref b p => con "Rvalue" 2 [finD' b, p.toD]
  | .threadLocalRef d => con "Rvalue" 3 [nD d]
  | .rawPtr k p => con "Rvalue" 4 [finD' k, p.toD]
  | .cast k o t => con "Rvalue" 5 [k.toD, o.toD, nD t]
  | .binary op a b => con "Rvalue" 6 [finD' op, a.toD, b.toD]
  | .unary op o => con "Rvalue" 7 [finD' op, o.toD]
  | .discriminant p => con "Rvalue" 8 [p.toD]
  | .aggregate k ops => con "Rvalue" 9 [k.toD, lstD (ops.map Operand.toD)]
  | .copyForDeref p => con "Rvalue" 10 [p.toD]
  | .wrapUnsafeBinder o t => con "Rvalue" 11 [o.toD, nD t]

def Rvalue.ofD : DataVal → Option Rvalue
  | .con _ 0 [o] => do some (.use (← Operand.ofD o))
  | .con _ 1 [o, n] => do some (.repeat_ (← Operand.ofD o) (← nOf n))
  | .con _ 2 [b, p] => do some (.ref (← finOf 6 b) (← Place.ofD p))
  | .con _ 3 [d] => do some (.threadLocalRef (← nOf d))
  | .con _ 4 [k, p] => do some (.rawPtr (← finOf 3 k) (← Place.ofD p))
  | .con _ 5 [k, o, t] => do some (.cast (← CastKind.ofD k) (← Operand.ofD o) (← nOf t))
  | .con _ 6 [op, a, b] => do some (.binary (← finOf 26 op) (← Operand.ofD a) (← Operand.ofD b))
  | .con _ 7 [op, o] => do some (.unary (← finOf 3 op) (← Operand.ofD o))
  | .con _ 8 [p] => do some (.discriminant (← Place.ofD p))
  | .con _ 9 [k, ops] => do some (.aggregate (← AggKind.ofD k) (← lstOf Operand.ofD ops))
  | .con _ 10 [p] => do some (.copyForDeref (← Place.ofD p))
  | .con _ 11 [o, t] => do some (.wrapUnsafeBinder (← Operand.ofD o) (← nOf t))
  | _ => none

def StmtKind.toD : StmtKind → DataVal
  | .assign p r => con "StmtKind" 0 [p.toD, r.toD]
  | .fakeRead c p => con "StmtKind" 1 [finD' c, p.toD]
  | .setDiscriminant p v => con "StmtKind" 2 [p.toD, nD v]
  | .storageLive l => con "StmtKind" 3 [nD l]
  | .storageDead l => con "StmtKind" 4 [nD l]
  | .retag k p => con "StmtKind" 5 [finD' k, p.toD]
  | .placeMention p => con "StmtKind" 6 [p.toD]
  | .ascribeUserType p v => con "StmtKind" 7 [p.toD, finD' v]
  | .coverage => con "StmtKind" 8 []
  | .assume o => con "StmtKind" 9 [o.toD]
  | .copyNonoverlapping a b c => con "StmtKind" 10 [a.toD, b.toD, c.toD]
  | .constEvalCounter => con "StmtKind" 11 []
  | .nop => con "StmtKind" 12 []
  | .backwardIncompatibleDropHint p r => con "StmtKind" 13 [p.toD, u8D r]

def StmtKind.ofD : DataVal → Option StmtKind
  | .con _ 0 [p, r] => do some (.assign (← Place.ofD p) (← Rvalue.ofD r))
  | .con _ 1 [c, p] => do some (.fakeRead (← finOf 5 c) (← Place.ofD p))
  | .con _ 2 [p, v] => do some (.setDiscriminant (← Place.ofD p) (← nOf v))
  | .con _ 3 [l] => do some (.storageLive (← nOf l))
  | .con _ 4 [l] => do some (.storageDead (← nOf l))
  | .con _ 5 [k, p] => do some (.retag (← finOf 4 k) (← Place.ofD p))
  | .con _ 6 [p] => do some (.placeMention (← Place.ofD p))
  | .con _ 7 [p, v] => do some (.ascribeUserType (← Place.ofD p) (← finOf 4 v))
  | .con _ 8 [] => some .coverage
  | .con _ 9 [o] => do some (.assume (← Operand.ofD o))
  | .con _ 10 [a, b, c] => do some (.copyNonoverlapping (← Operand.ofD a) (← Operand.ofD b) (← Operand.ofD c))
  | .con _ 11 [] => some .constEvalCounter
  | .con _ 12 [] => some .nop
  | .con _ 13 [p, r] => do some (.backwardIncompatibleDropHint (← Place.ofD p) (← u8Of r))
  | _ => none

def Stmt.toD (s : Stmt) : DataVal := con "Stmt" 0 [nD s.span, s.kind.toD]

def Stmt.ofD : DataVal → Option Stmt
  | .con _ 0 [s, k] => do some ⟨← nOf s, ← StmtKind.ofD k⟩
  | _ => none

def Unwind.toD : Unwind → DataVal
  | .continue_ => con "Unwind" 0 []
  | .unreachable => con "Unwind" 1 []
  | .terminate r => con "Unwind" 2 [finD' r]
  | .cleanup b => con "Unwind" 3 [nD b]

def Unwind.ofD : DataVal → Option Unwind
  | .con _ 0 [] => some .continue_
  | .con _ 1 [] => some .unreachable
  | .con _ 2 [r] => do some (.terminate (← finOf 2 r))
  | .con _ 3 [b] => do some (.cleanup (← nOf b))
  | _ => none

def AssertMsg.toD : AssertMsg → DataVal
  | .boundsCheck l i => con "AssertMsg" 0 [l.toD, i.toD]
  | .overflow op a b => con "AssertMsg" 1 [finD' op, a.toD, b.toD]
  | .overflowNeg o => con "AssertMsg" 2 [o.toD]
  | .divisionByZero o => con "AssertMsg" 3 [o.toD]
  | .remainderByZero o => con "AssertMsg" 4 [o.toD]
  | .resumedAfterReturn => con "AssertMsg" 5 []
  | .resumedAfterPanic => con "AssertMsg" 6 []
  | .resumedAfterDrop => con "AssertMsg" 7 []
  | .misalignedPointer r f => con "AssertMsg" 8 [r.toD, f.toD]
  | .nullPointerDereference => con "AssertMsg" 9 []
  | .invalidEnumConstruction o => con "AssertMsg" 10 [o.toD]

def AssertMsg.ofD : DataVal → Option AssertMsg
  | .con _ 0 [l, i] => do some (.boundsCheck (← Operand.ofD l) (← Operand.ofD i))
  | .con _ 1 [op, a, b] => do some (.overflow (← finOf 8 op) (← Operand.ofD a) (← Operand.ofD b))
  | .con _ 2 [o] => do some (.overflowNeg (← Operand.ofD o))
  | .con _ 3 [o] => do some (.divisionByZero (← Operand.ofD o))
  | .con _ 4 [o] => do some (.remainderByZero (← Operand.ofD o))
  | .con _ 5 [] => some .resumedAfterReturn
  | .con _ 6 [] => some .resumedAfterPanic
  | .con _ 7 [] => some .resumedAfterDrop
  | .con _ 8 [r, f] => do some (.misalignedPointer (← Operand.ofD r) (← Operand.ofD f))
  | .con _ 9 [] => some .nullPointerDereference
  | .con _ 10 [o] => do some (.invalidEnumConstruction (← Operand.ofD o))
  | _ => none

def Resolution.toD : Resolution → DataVal
  | .unknown => con "Resolution" 0 []
  | .item d a => con "Resolution" 1 [nD d, lstD (a.map GArg.toD)]
  | .virtual_ d s a => con "Resolution" 2 [nD d, nD s, lstD (a.map GArg.toD)]
  | .generic d a => con "Resolution" 3 [nD d, lstD (a.map GArg.toD)]
  | .intrinsic d a => con "Resolution" 4 [nD d, lstD (a.map GArg.toD)]
  | .shim k d a => con "Resolution" 5 [u8D k, nD d, lstD (a.map GArg.toD)]
  | .fnPointer => con "Resolution" 6 []
  | .closure => con "Resolution" 7 []

def Resolution.ofD : DataVal → Option Resolution
  | .con _ 0 [] => some .unknown
  | .con _ 1 [d, a] => do some (.item (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 2 [d, s, a] => do some (.virtual_ (← nOf d) (← nOf s) (← lstOf GArg.ofD a))
  | .con _ 3 [d, a] => do some (.generic (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 4 [d, a] => do some (.intrinsic (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 5 [k, d, a] => do some (.shim (← u8Of k) (← nOf d) (← lstOf GArg.ofD a))
  | .con _ 6 [] => some .fnPointer
  | .con _ 7 [] => some .closure
  | _ => none

def TermKind.toD : TermKind → DataVal
  | .goto b => con "TermKind" 0 [nD b]
  | .switchInt o ts ow => con "TermKind" 1 [o.toD, lstD (ts.map natPairD), nD ow]
  | .unwindResume => con "TermKind" 2 []
  | .unwindTerminate r => con "TermKind" 3 [finD' r]
  | .return_ => con "TermKind" 4 []
  | .unreachable => con "TermKind" 5 []
  | .drop p t u r => con "TermKind" 6 [p.toD, nD t, u.toD, bD r]
  | .call f a d t u s r =>
    con "TermKind" 7 [f.toD, lstD (a.map Operand.toD), d.toD, optD' (t.map nD), u.toD, finD' s, r.toD]
  | .tailCall f a r => con "TermKind" 8 [f.toD, lstD (a.map Operand.toD), r.toD]
  | .assert c e m t u => con "TermKind" 9 [c.toD, bD e, m.toD, nD t, u.toD]
  | .yield => con "TermKind" 10 []
  | .coroutineDrop => con "TermKind" 11 []
  | .falseEdge a b => con "TermKind" 12 [nD a, nD b]
  | .falseUnwind a u => con "TermKind" 13 [nD a, u.toD]
  | .inlineAsm n ts u => con "TermKind" 14 [nD n, lstD (ts.map nD), u.toD]

def TermKind.ofD : DataVal → Option TermKind
  | .con _ 0 [b] => do some (.goto (← nOf b))
  | .con _ 1 [o, ts, ow] => do some (.switchInt (← Operand.ofD o) (← lstOf (pairOf nOf nOf) ts) (← nOf ow))
  | .con _ 2 [] => some .unwindResume
  | .con _ 3 [r] => do some (.unwindTerminate (← finOf 2 r))
  | .con _ 4 [] => some .return_
  | .con _ 5 [] => some .unreachable
  | .con _ 6 [p, t, u, r] => do some (.drop (← Place.ofD p) (← nOf t) (← Unwind.ofD u) (← bOf r))
  | .con _ 7 [f, a, d, t, u, s, r] => do
    some (.call (← Operand.ofD f) (← lstOf Operand.ofD a) (← Place.ofD d) (← optOf nOf t) (← Unwind.ofD u)
      (← finOf 5 s) (← Resolution.ofD r))
  | .con _ 8 [f, a, r] => do some (.tailCall (← Operand.ofD f) (← lstOf Operand.ofD a) (← Resolution.ofD r))
  | .con _ 9 [c, e, m, t, u] => do
    some (.assert (← Operand.ofD c) (← bOf e) (← AssertMsg.ofD m) (← nOf t) (← Unwind.ofD u))
  | .con _ 10 [] => some .yield
  | .con _ 11 [] => some .coroutineDrop
  | .con _ 12 [a, b] => do some (.falseEdge (← nOf a) (← nOf b))
  | .con _ 13 [a, u] => do some (.falseUnwind (← nOf a) (← Unwind.ofD u))
  | .con _ 14 [n, ts, u] => do some (.inlineAsm (← nOf n) (← lstOf nOf ts) (← Unwind.ofD u))
  | _ => none

def Terminator.toD (t : Terminator) : DataVal := con "Terminator" 0 [nD t.span, t.kind.toD]

def Terminator.ofD : DataVal → Option Terminator
  | .con _ 0 [s, k] => do some ⟨← nOf s, ← TermKind.ofD k⟩
  | _ => none

def Block.toD (b : Block) : DataVal := con "Block" 0 [bD b.cleanup, lstD (b.stmts.map Stmt.toD), b.term.toD]

def Block.ofD : DataVal → Option Block
  | .con _ 0 [c, ss, t] => do some ⟨← bOf c, ← lstOf Stmt.ofD ss, ← Terminator.ofD t⟩
  | _ => none

def Sig.toD (s : Sig) : DataVal := con "Sig" 0 [bD s.unsafe_, bD s.variadic, nD s.abi, lstD (s.tys.map nD), lstD (s.regions.map fun r => lstD (r.map nD))]

def Sig.ofD : DataVal → Option Sig
  | .con _ 0 [u, v, a, ts, rs] => do some ⟨← bOf u, ← bOf v, ← nOf a, ← lstOf nOf ts, ← lstOf (lstOf nOf) rs⟩
  | _ => none

def Local.toD (l : Local) : DataVal := con "Local" 0 [nD l.ty, bD l.mutable, nD l.span]

def Local.ofD : DataVal → Option Local
  | .con _ 0 [t, m, s] => do some ⟨← nOf t, ← bOf m, ← nOf s⟩
  | _ => none

def DebugVal.toD : DebugVal → DataVal
  | .place p => con "DebugVal" 0 [p.toD]
  | .const => con "DebugVal" 1 []

def DebugVal.ofD : DataVal → Option DebugVal
  | .con _ 0 [p] => do some (.place (← Place.ofD p))
  | .con _ 1 [] => some .const
  | _ => none

def DebugInfo.toD (d : DebugInfo) : DataVal := con "DebugInfo" 0 [nD d.name, nD d.span, d.val.toD]

def DebugInfo.ofD : DataVal → Option DebugInfo
  | .con _ 0 [n, s, v] => do some ⟨← nOf n, ← nOf s, ← DebugVal.ofD v⟩
  | _ => none

def Body.toD (b : Body) : DataVal :=
  con "Body" 0 [nD b.def_, finD' b.kind, optD' (b.sig.map Sig.toD), b.generics.toD, nD b.span, nD b.argCount,
    lstD (b.locals.map Local.toD), lstD (b.debug.map DebugInfo.toD), lstD (b.blocks.map Block.toD)]

def Body.ofD : DataVal → Option Body
  | .con _ 0 [d, k, s, g, sp, ac, ls, db, bs] => do
    some ⟨← nOf d, ← finOf 32 k, ← optOf Sig.ofD s, ← Generics.ofD g, ← nOf sp, ← nOf ac,
      ← lstOf Local.ofD ls, ← lstOf DebugInfo.ofD db, ← lstOf Block.ofD bs⟩
  | _ => none

def PromotedBody.toD (b : PromotedBody) : DataVal :=
  con "PromotedBody" 0 [nD b.owner, nD b.index, nD b.argCount, lstD (b.locals.map Local.toD),
    lstD (b.debug.map DebugInfo.toD), lstD (b.blocks.map Block.toD)]

def PromotedBody.ofD : DataVal → Option PromotedBody
  | .con _ 0 [o, i, ac, ls, db, bs] => do
    some ⟨← nOf o, ← nOf i, ← nOf ac, ← lstOf Local.ofD ls, ← lstOf DebugInfo.ofD db, ← lstOf Block.ofD bs⟩
  | _ => none

/-- A crate's promoted bodies, in blob order. -/
def PromotedGroup.toD (bs : List PromotedBody) : DataVal := con "PromotedGroup" 0 [lstD (bs.map PromotedBody.toD)]

def PromotedGroup.ofD : DataVal → Option (List PromotedBody)
  | .con _ 0 [l] => lstOf PromotedBody.ofD l
  | _ => none

def CalleeDef.toD (c : CalleeDef) : DataVal :=
  con "CalleeDef" 0 [nD c.def_, optD' (c.sig.map Sig.toD), c.generics.toD]

def CalleeDef.ofD : DataVal → Option CalleeDef
  | .con _ 0 [d, s, g] => do some ⟨← nOf d, ← optOf Sig.ofD s, ← Generics.ofD g⟩
  | _ => none

/-- A crate's callee records, in blob order. -/
def CalleeGroup.toD (cs : List CalleeDef) : DataVal := con "CalleeGroup" 0 [lstD (cs.map CalleeDef.toD)]

def CalleeGroup.ofD : DataVal → Option (List CalleeDef)
  | .con _ 0 [l] => lstOf CalleeDef.ofD l
  | _ => none

def InstanceBody.toD (b : InstanceBody) : DataVal :=
  con "InstanceBody" 0 [nD b.def_, lstD (b.args.map GArg.toD), optD' (b.sig.map Sig.toD), nD b.span, nD b.argCount,
    lstD (b.locals.map Local.toD), lstD (b.debug.map DebugInfo.toD), lstD (b.blocks.map Block.toD)]

def InstanceBody.ofD : DataVal → Option InstanceBody
  | .con _ 0 [d, a, s, sp, ac, ls, db, bs] => do
    some ⟨← nOf d, ← lstOf GArg.ofD a, ← optOf Sig.ofD s, ← nOf sp, ← nOf ac, ← lstOf Local.ofD ls,
      ← lstOf DebugInfo.ofD db, ← lstOf Block.ofD bs⟩
  | _ => none

def AdtProj.toD (r : AdtProj) : DataVal := con "AdtProj" 0 [nD r.ty, lstD (r.slots.map nD)]

def AdtProj.ofD : DataVal → Option AdtProj
  | .con _ 0 [t, l] => do some ⟨← nOf t, ← lstOf nOf l⟩
  | _ => none

/-- A crate's monomorphised instance records and its ADT projection records, in blob order. -/
def InstanceGroup.toD (bs : List InstanceBody) (ps : List AdtProj) : DataVal :=
  con "InstanceGroup" 0 [lstD (bs.map InstanceBody.toD), lstD (ps.map AdtProj.toD)]

def InstanceGroup.ofD : DataVal → Option (List InstanceBody × List AdtProj)
  | .con _ 0 [l, p] => do some (← lstOf InstanceBody.ofD l, ← lstOf AdtProj.ofD p)
  | _ => none

/-- A body with its place in the blob. -/
def BodyAt.toD (ordinal : Nat) (b : Body) : DataVal := con "BodyAt" 0 [nD ordinal, b.toD]

def BodyAt.ofD : DataVal → Option (Nat × Body)
  | .con _ 0 [o, b] => do some (← nOf o, ← Body.ofD b)
  | _ => none

/-- The crate without its bodies. -/
structure Tables where
  crateName : Ix
  crateType : Ix
  edition : Ix
  overflowChecks : Bool
  strings : List ByteArray
  spans : List Span
  defs : List DefRef
  types : List Ty
  consts : List Const
  allocs : List Alloc
  adts : List AdtDef
  impls : List ImplDef
  traits : List TraitDef
  aliases : List (Ix × Ix)
  foreign : List Ix

def Crate.tables (c : Crate) : Tables :=
  ⟨c.crateName, c.crateType, c.edition, c.overflowChecks, c.strings, c.spans, c.defs, c.types, c.consts, c.allocs,
    c.adts, c.impls, c.traits, c.aliases, c.foreign⟩

def Tables.toCrate (t : Tables) (bodies : List Body) (promoted : List PromotedBody) (callees : List CalleeDef)
    (instances : List InstanceBody) (adtProjs : List AdtProj) : Crate :=
  ⟨t.crateName, t.crateType, t.edition, t.overflowChecks, t.strings, t.spans, t.defs, t.types, t.consts, t.allocs,
    t.adts, t.impls, t.traits, t.aliases, t.foreign, bodies, promoted, callees, instances, adtProjs⟩

def Tables.toD (t : Tables) : DataVal :=
  con "Tables" 0 [nD t.crateName, nD t.crateType, nD t.edition, bD t.overflowChecks,
    lstD (t.strings.map fun s => .lit (.bytes s)), lstD (t.spans.map Span.toD), lstD (t.defs.map DefRef.toD),
    lstD (t.types.map Ty.toD), lstD (t.consts.map Const.toD), lstD (t.allocs.map Alloc.toD),
    lstD (t.adts.map AdtDef.toD), lstD (t.impls.map ImplDef.toD), lstD (t.traits.map TraitDef.toD),
    lstD (t.aliases.map natPairD), lstD (t.foreign.map nD)]

def Tables.ofD : DataVal → Option Tables
  | .con _ 0 [cn, ct, ed, ov, ss, sp, df, ty, co, al, ad, im, tr, ai, fo] => do
    some ⟨← nOf cn, ← nOf ct, ← nOf ed, ← bOf ov, ← lstOf bytesOf ss, ← lstOf Span.ofD sp,
      ← lstOf DefRef.ofD df, ← lstOf Ty.ofD ty, ← lstOf Const.ofD co, ← lstOf Alloc.ofD al,
      ← lstOf AdtDef.ofD ad, ← lstOf ImplDef.ofD im, ← lstOf TraitDef.ofD tr, ← lstOf (pairOf nOf nOf) ai,
      ← lstOf nOf fo⟩
  | _ => none

/-- A module's bodies. -/
def BodyGroup.toD (bs : List (Nat × Body)) : DataVal :=
  con "BodyGroup" 0 [lstD (bs.map fun (o, b) => BodyAt.toD o b)]

def BodyGroup.ofD : DataVal → Option (List (Nat × Body))
  | .con _ 0 [l] => lstOf BodyAt.ofD l
  | _ => none

def tablesTy : NTy := aT "Tables"
def bodyGroupTy : NTy := aT "BodyGroup"
def promotedGroupTy : NTy := aT "PromotedGroup"
def calleeGroupTy : NTy := aT "CalleeGroup"
def instanceGroupTy : NTy := aT "InstanceGroup"

/-! ## Object ids -/

def utf8 (b : ByteArray) : String := (String.fromUTF8? b).getD ""

def crateObjId (name : String) : ObjId := "rust.mir.crate:" ++ name
def bodyGroupId (crate modulePath : String) : ObjId := "rust.mir.bodies:" ++ crate ++ ":" ++ modulePath
def promotedGroupId (crate : String) : ObjId := "rust.mir.promoted:" ++ crate
def calleeGroupId (crate : String) : ObjId := "rust.mir.callees:" ++ crate
def instanceGroupId (crate : String) : ObjId := "rust.mir.instances:" ++ crate

/-- The module a body's unique path belongs to (see the header). -/
def moduleOf (path : String) : String :=
  let segs := path.splitOn "::"
  let keep := match segs.findIdx? (·.startsWith "{") with
    | some i => segs.take i
    | none => segs.dropLast
  if keep.isEmpty then path else "::".intercalate keep

/-- The crate's name, from its strings table. -/
def Tables.name (t : Tables) : String := utf8 (t.strings.getD t.crateName ByteArray.empty)

end RustMir
