/-!
# `NynPlugin.SpirvKir`: nyn's kernel IR as Noema data (WG-6399)

The input of nyn's SPIR-V lowering is one function's HIR per reached body (`crates/nyn-hir`), with
the semantic types it names (`nyn-semantics::TypeArena`).  These types are that input as Noema data,
shaped like the HIR so that a dump of nyn's HIR maps onto them field for field:

* a body's expressions are a flat arena of `KNode` (kind, aux, immediate, type, local, children),
  evaluated by the lowering in arena and child order exactly as nyn's walk is;
* `kind` and `aux` carry nyn's own numeric codes (`nyn_hir::ExprKind`, `BinOp`, `UnOp`,
  `ConvertKind`; the codes are listed in `NynPlugin.Spv.K` below);
* a type is a primitive (`nyn_semantics::Primitive` code) or a record of the type arena, whose
  members are types again (a record flagged `vector` is a `@device_vector`: `OpTypeVector`);
* `callee` is the identity of the body the build resolved a call to (the resolver's answer).

Nothing here decides how SPIR-V is emitted; `NynPlugin.SpirvLower` does.
-/
namespace NynPlugin
namespace Spv

/-- A type: a primitive by nyn's code (`0` mask, `3` i32, `9` u32, `14` f32, `18` void) or the
`i`-th record of the kernel's type arena. -/
inductive KTy where
  | prim : Nat → KTy
  | rc : Nat → KTy

/-- A record of the type arena: its members by type. `vector` is a `@device_vector`. -/
structure KRec where
  vector : Bool
  members : List KTy
  /-- Per member, whether it carries `@flat` (interface records of render stages); may be shorter
  than `members`, the rest are not flat. -/
  flats : List Bool

/-- One HIR expression. -/
structure KNode where
  kind : Nat
  aux : Nat
  imm : Int
  ty : Option KTy
  loc : Option Nat
  kids : List Nat
  flags : Nat
  callee : Option Nat

/-- A local binding of a body (parameters are the first locals the body lists in `params`). -/
structure KLocal where
  ty : KTy
  mutable : Bool

/-- One body: the build's identity for it, its result type, locals, parameters (indices into
`locals`), expression arena and root. -/
structure KBody where
  identity : Nat
  result : KTy
  locals : List KLocal
  params : List Nat
  nodes : List KNode
  root : Option Nat

/-- A kernel as the lowering takes it: published module name, stage (0 vertex, 1 fragment,
2 compute), `@contract`, the type arena, every body the resolver can answer (the entry's identity
is `entry`). -/
structure KKernel where
  name : String
  stage : Nat
  earlyDepth : Bool
  contract : Bool
  recs : List KRec
  bodies : List KBody
  entry : Nat

/- nyn numeric codes, as named numbers. -/
namespace K
def kUnit : Nat := 1
def kIntConst : Nat := 2
def kFloatConst : Nat := 3
def kMaskConst : Nat := 4
def kLocal : Nat := 5
def kFunctionValue : Nat := 7
def kField : Nat := 9
def kCall : Nat := 12
def kUnary : Nat := 13
def kBinary : Nat := 14
def kConvert : Nat := 15
def kAggregate : Nat := 16
def kFieldInit : Nat := 17
def kLet : Nat := 22
def kBlock : Nat := 24
def primMask : Nat := 0
def primI32 : Nat := 3
def primU32 : Nat := 9
def primF32 : Nat := 14
def primVoid : Nat := 18
def opAdd : Nat := 0
def opSub : Nat := 1
def opMul : Nat := 2
def opDiv : Nat := 3
def opRem : Nat := 4
def opAnd : Nat := 5
def opOr : Nat := 6
def opXor : Nat := 7
def opShl : Nat := 8
def opShr : Nat := 9
def unNegate : Nat := 0
def cvValue : Nat := 0
def cvBitcast : Nat := 1
/-- `HirFlags::PRODUCES_VALUE`. -/
def flagProduces : Nat := 4
end K

/-! ### Constructors used when a body is written down -/

def node (kind aux : Nat) (imm : Int) (ty : Option KTy) (loc : Option Nat) (kids : List Nat)
    (flags : Nat) (callee : Option Nat) : KNode :=
  { kind := kind, aux := aux, imm := imm, ty := ty, loc := loc, kids := kids, flags := flags,
    callee := callee }

def nLit (kind : Nat) (t : KTy) (imm : Int) : KNode := node kind 0 imm (some t) none [] 0 none
def nLocal (t : KTy) (l : Nat) : KNode := node K.kLocal 0 0 (some t) (some l) [] 0 none
def nField (t : KTy) (idx : Nat) (e : Nat) : KNode := node K.kField 0 idx (some t) none [e] 0 none
def nBin (t : KTy) (op : Nat) (a b : Nat) : KNode := node K.kBinary op 0 (some t) none [a, b] 0 none
def nConvert (t : KTy) (a : Nat) : KNode := node K.kConvert K.cvValue 0 (some t) none [a] 0 none
def nCall (t : KTy) (callee : Nat) (kids : List Nat) : KNode :=
  node K.kCall 0 0 (some t) none kids 0 (some callee)
def nFnValue : KNode := node K.kFunctionValue 0 0 none none [] 0 none
def nLet (l : Nat) (e : Nat) : KNode := node K.kLet 0 0 none (some l) [e] 0 none
def nFieldInit (idx : Nat) (e : Nat) : KNode := node K.kFieldInit 0 idx none none [e] 0 none
def nAggregate (t : KTy) (inits : List Nat) : KNode := node K.kAggregate 0 0 (some t) none inits 0 none
def nBlock (t : KTy) (produces : Bool) (kids : List Nat) : KNode :=
  node K.kBlock 0 0 (some t) none kids (if produces then K.flagProduces else 0) none

end Spv
end NynPlugin
