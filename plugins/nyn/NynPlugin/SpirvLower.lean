import Codegen.Spirv
import NynPlugin.SpirvKir
/-!
# `NynPlugin.SpirvLower`: nyn's kernel lowering to SPIR-V as Noema definitions (WG-6399)

Everything nyn-specific about how a `@kernel` becomes a SPIR-V module, on top of the general module
model `Codegen.Spirv`.  It follows nyn's own lowering at the pin
(`C:\dev\rho`, `modules/nyn-lowering/src/spv_emit.rs`, `spv_stages.rs`, `spv_literal.rs`,
`crates/nyn-spirv`), whose order of work decides every id in the module: the walk is post-order
with an explicit task stack, a call burns one id, the float type is declared before the entry point,
function ids are allocated first.  A form this port does not lower yet is *named* in `unported`
(never approximated); a refusal nyn itself would make is in `refused`.

Reading the code: `Em` is the module under construction (`m`), the type cache (`types`, record
index to SPIR-V id) and the state of the function being walked (`stack`, `values`, `homes`).
-/
namespace NynPlugin
namespace Spv
open Codegen.Spirv

/-! ## Lookups (monomorphic: the ingestible subset has no implicit polymorphism) -/

def nthNat : List Nat → Nat → Option Nat
  | [], _ => none
  | a :: _, 0 => some a
  | _ :: l, n + 1 => nthNat l n

def nthRec : List KRec → Nat → Option KRec
  | [], _ => none
  | a :: _, 0 => some a
  | _ :: l, n + 1 => nthRec l n

def nthNode : List KNode → Nat → Option KNode
  | [], _ => none
  | a :: _, 0 => some a
  | _ :: l, n + 1 => nthNode l n

def nthLocal : List KLocal → Nat → Option KLocal
  | [], _ => none
  | a :: _, 0 => some a
  | _ :: l, n + 1 => nthLocal l n

def nthTy : List KTy → Nat → Option KTy
  | [], _ => none
  | a :: _, 0 => some a
  | _ :: l, n + 1 => nthTy l n

def nthBool : List Bool → Nat → Bool
  | [], _ => false
  | a :: _, 0 => a
  | _ :: l, n + 1 => nthBool l n

def lookupNat : List (Nat × Nat) → Nat → Option Nat
  | [], _ => none
  | (k, v) :: rest, x => if k == x then some v else lookupNat rest x

def findBody : List KBody → Nat → Option KBody
  | [], _ => none
  | b :: rest, x => if b.identity == x then some b else findBody rest x

def memNat : Nat → List Nat → Bool
  | _, [] => false
  | x, y :: ys => if x == y then true else memNat x ys

def setNth : List Nat → Nat → Nat → List Nat
  | [], _, _ => []
  | _ :: l, 0, v => v :: l
  | a :: l, n + 1, v => a :: setNth l n v

def rev : List Nat → List Nat → List Nat
  | [], acc => acc
  | a :: l, acc => rev l (a :: acc)

def takeN : Nat → List Nat → List Nat
  | 0, _ => []
  | _, [] => []
  | n + 1, a :: l => a :: takeN n l

def dropN : Nat → List Nat → List Nat
  | 0, l => l
  | _, [] => []
  | n + 1, _ :: l => dropN n l

def zeros : Nat → List Nat
  | 0 => []
  | n + 1 => 0 :: zeros n

/-- Whether every element is `some`. -/
def allSome : List (Option Nat) → Bool
  | [] => true
  | none :: _ => false
  | some _ :: l => allSome l

def somes : List (Option Nat) → List Nat
  | [] => []
  | none :: l => somes l
  | some a :: l => a :: somes l

/-! ## Value classes and the operator tables (`spv_emit.rs`) -/

def cFloat : Nat := 0
def cSigned : Nat := 1
def cUnsigned : Nat := 2
def cMask : Nat := 3
def cOther : Nat := 4

/-- The class of a primitive code (`CLASSES`). -/
def classOfPrim (c : Nat) : Nat :=
  if c == 0 then cMask
  else if c == 3 || c == 4 then cSigned
  else if c == 9 || c == 10 then cUnsigned
  else if c == 14 then cFloat
  else cOther

def classOfTy : KTy → Nat
  | .prim c => classOfPrim c
  | .rc _ => cOther

/-- `BINARY`: the opcode for a binary operator code on a class; `0` is the absent opcode. -/
def binaryOp (cls code : Nat) : Nat :=
  if cls == cFloat then
    if code == 0 then Op.fAdd else if code == 1 then Op.fSub else if code == 2 then Op.fMul
    else if code == 3 then Op.fDiv else if code == 10 then Op.fOrdEqual
    else if code == 11 then Op.fUnordNotEqual else if code == 12 then Op.fOrdLessThan
    else if code == 13 then Op.fOrdLessThanEqual else if code == 14 then Op.fOrdGreaterThan
    else if code == 15 then Op.fOrdGreaterThanEqual else 0
  else if cls == cSigned then
    if code == 0 then Op.iAdd else if code == 1 then Op.iSub else if code == 2 then Op.iMul
    else if code == 5 then Op.bitwiseAnd else if code == 6 then Op.bitwiseOr
    else if code == 7 then Op.bitwiseXor else if code == 10 then Op.iEqual
    else if code == 11 then Op.iNotEqual else if code == 12 then Op.sLessThan
    else if code == 13 then Op.sLessThanEqual else if code == 14 then Op.sGreaterThan
    else if code == 15 then Op.sGreaterThanEqual else 0
  else if cls == cUnsigned then
    if code == 0 then Op.iAdd else if code == 1 then Op.iSub else if code == 2 then Op.iMul
    else if code == 5 then Op.bitwiseAnd else if code == 6 then Op.bitwiseOr
    else if code == 7 then Op.bitwiseXor else if code == 10 then Op.iEqual
    else if code == 11 then Op.iNotEqual else if code == 12 then Op.uLessThan
    else if code == 13 then Op.uLessThanEqual else if code == 14 then Op.uGreaterThan
    else if code == 15 then Op.uGreaterThanEqual else 0
  else if cls == cMask then
    if code == 5 then Op.logicalAnd else if code == 6 then Op.logicalOr
    else if code == 7 then Op.logicalNotEqual else if code == 10 then Op.logicalEqual
    else if code == 11 then Op.logicalNotEqual else 0
  else 0

/-- `DIVISIONS`: integer division and remainder by a literal the CPU cannot trap on. -/
def divisionOp (cls code : Nat) : Nat :=
  if cls == cSigned && code == 3 then Op.sDiv
  else if cls == cSigned && code == 4 then Op.sDiv
  else if cls == cUnsigned && code == 3 then Op.uDiv
  else if cls == cUnsigned && code == 4 then Op.uMod
  else 0

/-- `spv_literal::SHIFTS`, applied only when the amount is proved below the width. -/
def shiftOp (cls code : Nat) (bits : Option Nat) (width : Nat) : Nat :=
  let op :=
    if cls == cSigned && code == 8 then Op.shiftLeftLogical
    else if cls == cSigned && code == 9 then Op.shiftRightArithmetic
    else if cls == cUnsigned && code == 8 then Op.shiftLeftLogical
    else if cls == cUnsigned && code == 9 then Op.shiftRightLogical
    else 0
  match bits with
  | some b => if b < (if width < 32 then 32 else width) then op else 0
  | none => 0

/-- `CONVERT`: the opcode of a conversion by (source class, destination class). -/
def convertOp (from_ to : Nat) : Nat :=
  if from_ == cFloat && to == cSigned then Op.convertFToS
  else if from_ == cFloat && to == cUnsigned then Op.convertFToU
  else if from_ == cSigned && to == cFloat then Op.convertSToF
  else if from_ == cSigned && to == cUnsigned then Op.bitcast
  else if from_ == cUnsigned && to == cFloat then Op.convertUToF
  else if from_ == cUnsigned && to == cSigned then Op.bitcast
  else 0

/-! ## The module under construction -/

structure Em where
  m : SMod
  types : List (Nat × Nat)
  refused : List String
  unported : List String
  stack : List (Nat × Nat)
  values : List Nat
  homes : List Nat

def Em.empty : Em :=
  { m := SMod.empty, types := [], refused := [], unported := [], stack := [], values := [],
    homes := [] }

/-- What a walk of one body needs besides the state. -/
structure Ctx where
  k : KKernel
  b : KBody
  /-- Function ids by body identity. -/
  ids : List (Nat × Nat)

def Em.declare (e : Em) (op rt : Nat) (ops : List Nat) : Nat × Em :=
  match e.m.declare op rt ops with
  | (id, m) => (id, { e with m := m })

def Em.fresh (e : Em) : Nat × Em :=
  match e.m.fresh with
  | (id, m) => (id, { e with m := m })

def Em.emit (e : Em) (sec op : Nat) (ops : List Nat) : Em := { e with m := e.m.emit sec op ops }

def Em.emitF (e : Em) (op : Nat) (ops : List Nat) : Em := e.emit secFunctions op ops

def Em.refuse (e : Em) (why : String) : Em := { e with refused := why :: e.refused }

def Em.nope (e : Em) (what : String) : Em := { e with unported := what :: e.unported }

/-! ### Types (`Kernel::ty`, `scalar`, `structure`, `record`) -/

/-- `scalar`: `mask`, `i32`, `u32` and `f32` have a device type; 64-bit integers need a capability
this port does not carry yet. -/
def Em.scalar (e : Em) (c : Nat) : Option Nat × Em :=
  if c == K.primMask then
    match e.declare Op.typeBool 0 [] with | (i, e1) => (some i, e1)
  else if c == K.primI32 then
    match e.declare Op.typeInt 0 [32, 1] with | (i, e1) => (some i, e1)
  else if c == K.primU32 then
    match e.declare Op.typeInt 0 [32, 0] with | (i, e1) => (some i, e1)
  else if c == K.primF32 then
    match e.declare Op.typeFloat 0 [32] with | (i, e1) => (some i, e1)
  else (none, e)

def Em.memberIds : Em → List KTy → List (Option Nat) × Em
  | e, [] => ([], e)
  | e, t :: ts =>
    match (match t with
      | .rc j => (lookupNat e.types j, e)
      | .prim c => e.scalar c) with
    | (x, e1) =>
      match e1.memberIds ts with
      | (xs, e2) => (x :: xs, e2)

def allPrims : List KTy → Bool
  | [] => true
  | .prim _ :: l => allPrims l
  | .rc _ :: _ => false

/-- `record`: one record whose record members are already declared. -/
def Em.record (e : Em) (recs : List KRec) (i : Nat) : Option Nat × Em :=
  match nthRec recs i with
  | none => (none, e)
  | some r =>
    match e.memberIds r.members with
    | (ids, e1) =>
      let words := somes ids
      let complete := allSome ids && !(words.isEmpty)
      let shaped := if r.vector then allPrims r.members else true
      if complete && shaped then
        let ops := if r.vector then [(match words with | a :: _ => a | [] => 0), words.length] else words
        match e1.declare (if r.vector then Op.typeVector else Op.typeStruct) 0 ops with
        | (id, e2) => (some id, e2)
      else (none, e1)

/-- The members of the records at `level`, level by level, at most `n` levels. -/
def nextLevel (recs : List KRec) : List Nat → List Nat
  | [] => []
  | i :: rest =>
    (match nthRec recs i with
      | none => []
      | some r => recIdx r.members) ++ nextLevel recs rest
where
  recIdx : List KTy → List Nat
    | [] => []
    | .rc j :: l => j :: recIdx l
    | .prim _ :: l => recIdx l

def nesting (recs : List KRec) : Nat → List Nat → List (List Nat)
  | 0, _ => []
  | _, [] => []
  | n + 1, level => level :: nesting recs n (nextLevel recs level)

def Em.declareLevel (e : Em) (recs : List KRec) : List Nat → Em
  | [] => e
  | c :: cs =>
    let e1 :=
      match lookupNat e.types c with
      | some _ => e
      | none =>
        match e.record recs c with
        | (some id, e2) => { e2 with types := (c, id) :: e2.types }
        | (none, e2) => e2
    e1.declareLevel recs cs

def Em.declareLevels (e : Em) (recs : List KRec) : List (List Nat) → Em
  | [] => e
  | l :: ls => (e.declareLevel recs l).declareLevels recs ls

def revLevels : List (List Nat) → List (List Nat) → List (List Nat)
  | [], acc => acc
  | l :: ls, acc => revLevels ls (l :: acc)

/-- `structure`: a record declared deepest first, to a limit of eight levels. -/
def Em.structure (e : Em) (recs : List KRec) (i : Nat) : Option Nat × Em :=
  let deep := (nesting recs 9 [i]).length > 8
  let levels := if deep then [] else nesting recs 8 [i]
  let e1 := e.declareLevels recs (revLevels levels [])
  ((if deep then none else lookupNat e1.types i), e1)

/-- `Kernel::ty`: the device type of a type, declared once. -/
def Em.ty (e : Em) (recs : List KRec) : KTy → Option Nat × Em
  | .rc i =>
    match lookupNat e.types i with
    | some id => (some id, e)
    | none => e.structure recs i
  | .prim c =>
    if c == K.primVoid then
      match e.declare Op.typeVoid 0 [] with | (i, e1) => (some i, e1)
    else e.scalar c

/-! ### The walk (`Emitter`) -/

def Ctx.node (c : Ctx) (n : Nat) : Option KNode := nthNode c.b.nodes n

def Ctx.kind (c : Ctx) (n : Nat) : Nat :=
  match c.node n with | some nd => nd.kind | none => 0

def Ctx.aux (c : Ctx) (n : Nat) : Nat :=
  match c.node n with | some nd => nd.aux | none => 0

def Ctx.imm (c : Ctx) (n : Nat) : Int :=
  match c.node n with | some nd => nd.imm | none => 0

def Ctx.kids (c : Ctx) (n : Nat) : List Nat :=
  match c.node n with | some nd => nd.kids | none => []

def Ctx.child (c : Ctx) (n i : Nat) : Option Nat := nthNat (c.kids n) i

def Ctx.tyOf (c : Ctx) (n : Nat) : Option KTy :=
  match c.node n with | some nd => nd.ty | none => none

def Ctx.classOf (c : Ctx) (n : Nat) : Nat :=
  match c.tyOf n with | some t => classOfTy t | none => cOther

def Ctx.primOf (c : Ctx) (n : Nat) : Option Nat :=
  match c.tyOf n with | some (.prim p) => some p | _ => none

def Em.push (e : Em) (v : Nat) : Em := { e with values := v :: e.values }

/-- The values `n`'s children left, in source order. -/
def Em.take (e : Em) (c : Ctx) (n : Nat) : List Nat × Em :=
  let count := (c.kids n).length
  (rev (takeN count e.values) [], { e with values := dropN count e.values })

/-- A node's device type, when it has one. -/
def Em.deviceTy (e : Em) (c : Ctx) (n : Nat) : Option Nat × Em :=
  match c.tyOf n with
  | some t => e.ty c.k.recs t
  | none => (none, e)

/-- Emit `op` producing a value of `n`'s type: its type first, then the result id. -/
def Em.produce (e : Em) (c : Ctx) (n op : Nat) (ops : List Nat) : Nat × Em :=
  match e.deviceTy c n with
  | (t, e1) =>
    match e1.fresh with
    | (id, e2) =>
      match t with
      | some tid => (id, e2.emitF op ([tid, id] ++ ops))
      | none => (id, e2.refuse "a value whose type has no device representation")

/-- Emit `op` with result type `t` and a fresh id. -/
def Em.instruction (e : Em) (op t : Nat) (ops : List Nat) : Nat × Em :=
  match e.fresh with
  | (id, e1) => (id, e1.emitF op ([t, id] ++ ops))

def w32 : Nat := 4294967296

/-- `node.immediate() as u32`. -/
def immBits (i : Int) : Nat := Int.toNat (i % 4294967296)

def isDenormalF32 (bits : Nat) : Bool :=
  (bits / 8388608) % 256 == 0 && bits % 8388608 != 0

def Em.constant (e : Em) (c : Ctx) (n : Nat) : Em :=
  let kind := c.kind n
  match e.deviceTy c n with
  | (t, e1) =>
    let bits := immBits (c.imm n)
    let isMask := kind == K.kMaskConst
    let op := if isMask then (if bits != 0 then Op.constantTrue else Op.constantFalse) else Op.constant
    match t with
    | none => (e1.refuse "a literal whose type has no device representation").push 0
    | some tid =>
      match e1.declare op 1 (if isMask then [tid] else [tid, bits]) with
      | (v, e2) =>
        let e3 := if kind == K.kFloatConst && c.classOf n == cFloat && isDenormalF32 bits then
          e2.refuse "a denormal f32 literal" else e2
        e3.push v

def Em.local_ (e : Em) (c : Ctx) (n : Nat) : Em :=
  match c.node n with
  | some nd =>
    match nd.loc with
    | some l =>
      match nthLocal c.b.locals l with
      | some lc =>
        if lc.mutable then e.nope "a mutable local (Function variable)"
        else e.push (match nthNat e.homes l with | some h => h | none => 0)
      | none => e.push 0
    | none => e.push 0
  | none => e.push 0

/-- The literal-wrapping chain of `spv_literal::literal_bits`: negations and value conversions. -/
def Ctx.wraps (c : Ctx) (n : Nat) : Bool :=
  (c.kind n == 13 && c.aux n == K.unNegate) || (c.kind n == K.kConvert && c.aux n == K.cvValue)

def Ctx.chain (c : Ctx) : Nat → Nat → List Nat
  | 0, _ => []
  | f + 1, n =>
    n :: (if c.wraps n then (match c.child n 0 with | some k => c.chain f k | none => []) else [])

def lastOf : List Nat → Option Nat
  | [] => none
  | a :: [] => some a
  | _ :: l => lastOf l

def isIntClass (cls : Nat) : Bool := cls == cSigned || cls == cUnsigned

def allInt (c : Ctx) : List Nat → Bool
  | [] => true
  | n :: l => isIntClass (c.classOf n) && allInt c l

def countNeg (c : Ctx) : List Nat → Nat
  | [] => 0
  | n :: l => (if c.kind n == 13 && c.aux n == K.unNegate then 1 else 0) + countNeg c l

def foldNeg : Nat → Nat → Nat
  | 0, b => b
  | k + 1, b => foldNeg k ((w32 - b) % w32)

/-- `representable`: a value as the 32 bits of a literal of `cls`, when it fits. -/
def representable (v : Int) (cls : Nat) : Option Nat :=
  let ok :=
    if cls == cSigned then (v >= -2147483648 && v <= 2147483647)
    else (v >= 0 && v <= 4294967295)
  if ok then some (Int.toNat (v % 4294967296)) else none

/-- `spv_literal::literal_bits`. -/
def Ctx.literalBits (c : Ctx) (n : Nat) : Option Nat :=
  let ch := c.chain 8 n
  let leaf := lastOf ch
  let lit :=
    match leaf with
    | some l => if c.kind l == K.kIntConst then some (c.imm l) else none
    | none => none
  let cls := match leaf with | some l => c.classOf l | none => cSigned
  if allInt c ch then
    match lit with
    | some v =>
      match representable v cls with
      | some bits => some (foldNeg (countNeg c ch) bits)
      | none => none
    | none => none
  else none

/-- `spv_literal::masked_bound`: `n & K` with `K` below the width. -/
def Ctx.maskedBound (c : Ctx) (amount width : Nat) : Option Nat :=
  let masks := c.kind amount == K.kBinary && c.aux amount == K.opAnd
  let pick : List (Option Nat) :=
    [(match c.child amount 0 with | some s => c.literalBits s | none => none),
     (match c.child amount 1 with | some s => c.literalBits s | none => none)]
  let found := firstBelow pick width
  if masks && isIntClass (c.classOf amount) then found else none
where
  firstBelow : List (Option Nat) → Nat → Option Nat
    | [], _ => none
    | none :: l, w => firstBelow l w
    | some b :: l, w => if b < w then some b else firstBelow l w

def Ctx.convPath (c : Ctx) : Nat → Nat → List Nat
  | 0, _ => []
  | f + 1, n =>
    n :: (if c.kind n == K.kConvert && c.aux n == K.cvValue then
      (match c.child n 0 with | some k => c.convPath f k | none => []) else [])

/-- `literal_divisor`: the literal divisor of an integer `/` or `%` the CPU cannot trap on. -/
def Ctx.literalDivisor (c : Ctx) (at_ : Nat) (cls : Nat) : Option Int :=
  let own := c.primOf at_
  let path := c.convPath 4 at_
  let identity := allSame c own path
  let leaf := lastOf path
  let negated :=
    match leaf with
    | some l => if c.kind l == 13 && c.aux l == K.unNegate then some l else none
    | none => none
  let litNode :=
    match negated with
    | some nn => (match c.child nn 0 with | some k => some k | none => leaf)
    | none => leaf
  let lit :=
    match litNode with
    | some l => if c.kind l == K.kIntConst then some (c.imm l) else none
    | none => none
  match lit with
  | none => none
  | some v0 =>
    let v := match negated with | some _ => -v0 | none => v0
    if isIntClass cls && identity && v != 0 &&
        ((cls == cUnsigned && v > 0) || (cls == cSigned && v != -1)) then some v else none
where
  allSame (c : Ctx) (own : Option Nat) : List Nat → Bool
    | [] => true
    | n :: l => c.primOf n == own && allSame c own l

/-- `Emitter::arithmetic`. -/
def Em.arithmetic (e : Em) (c : Ctx) (n cls code lhs rhs : Nat) (divisor : Option Nat) : Nat × Em :=
  let literal := match divisor with | some d => c.literalDivisor d cls | none => none
  let divided :=
    match literal with
    | some _ => divisionOp cls code
    | none => 0
  let amount :=
    match divisor with
    | some d => (match c.literalBits d with | some b => some b | none => c.maskedBound d 32)
    | none => none
  let shifted := shiftOp cls code amount 32
  let op :=
    if divided != 0 then divided
    else if shifted != 0 then shifted
    else binaryOp cls code
  let e1 := if op == 0 then e.refuse "a binary operator with no device operation on this type" else e
  let composed := divided != 0 && cls == cSigned && code == K.opRem
  let (id, e2) :=
    if composed then
      match e1.deviceTy c n with
      | (t, e1a) =>
        let int := match t with | some x => x | none => 0
        match e1a.instruction Op.sDiv int [lhs, rhs] with
        | (q, e1b) =>
          match e1b.instruction Op.iMul int [q, rhs] with
          | (p, e1c) => e1c.produce c n Op.iSub [lhs, p]
    else e1.produce c n op [lhs, rhs]
  let contracted := cls == cFloat && code <= K.opDiv && !c.k.contract
  (id, if contracted then e2.emit secAnnotations Op.decorate [id, Enum.decNoContraction] else e2)

def Em.binaryExit (e : Em) (c : Ctx) (n : Nat) : Em :=
  match e.take c n with
  | (args, e1) =>
    let operand := match c.child n 0 with | some o => o | none => n
    let cls := c.classOf operand
    let lhs := match nthNat args 0 with | some a => a | none => 0
    let rhs := match nthNat args 1 with | some a => a | none => 0
    match e1.arithmetic c n cls (c.aux n) lhs rhs (c.child n 1) with
    | (id, e2) => e2.push id

def Em.convertExit (e : Em) (c : Ctx) (n : Nat) : Em :=
  match e.take c n with
  | (args, e1) =>
    let value := match nthNat args 0 with | some a => a | none => 0
    let source := match c.child n 0 with | some s => s | none => n
    let from_ := c.classOf source
    let to := c.classOf n
    let aux := c.aux n
    let valueKind := aux == K.cvValue
    let bitScalar := fun (n2 : Nat) =>
      (match c.primOf n2 with
        | some p => p == K.primF32 || p == K.primI32 || p == K.primU32
        | none => false)
    let reinterpreted := aux == K.cvBitcast && bitScalar source && bitScalar n
    let identity := (valueKind || reinterpreted) && from_ == to && from_ != cOther
    let op := if valueKind then convertOp from_ to else if reinterpreted then Op.bitcast else 0
    if identity then e1.push value
    else if op == Op.convertFToS || op == Op.convertFToU then
      (e1.nope "a float to integer conversion (the saturating form of spec 37)").push 0
    else if op == 0 then (e1.refuse "a conversion with no device operation").push 0
    else
      match e1.produce c n op [value] with
      | (id, e2) => e2.push id

def Em.fieldExit (e : Em) (c : Ctx) (n : Nat) : Em :=
  match e.take c n with
  | (args, e1) =>
    let a := match nthNat args 0 with | some a => a | none => 0
    match e1.produce c n Op.compositeExtract [a, Int.toNat (c.imm n)] with
    | (id, e2) => e2.push id

/-- Stable placement of an aggregate's initialisers by field index. -/
def insertSorted (p : Nat × Nat) : List (Nat × Nat) → List (Nat × Nat)
  | [] => [p]
  | q :: rest => if p.1 < q.1 then p :: q :: rest else q :: insertSorted p rest

def sortPairs : List (Nat × Nat) → List (Nat × Nat)
  | [] => []
  | p :: rest => insertSorted p (sortPairs rest)

def zipPairs : List Nat → List Nat → List (Nat × Nat)
  | a :: l, b :: m => (a, b) :: zipPairs l m
  | _, _ => []

def seconds : List (Nat × Nat) → List Nat
  | [] => []
  | (_, b) :: l => b :: seconds l

def Em.aggregateExit (e : Em) (c : Ctx) (n : Nat) : Em :=
  match e.take c n with
  | (args, e1) =>
    let order := (c.kids n).map fun k => Int.toNat (c.imm k)
    let words := seconds (sortPairs (zipPairs order args))
    match e1.produce c n Op.compositeConstruct words with
    | (id, e2) => e2.push id

def Em.passExit (e : Em) (c : Ctx) (n : Nat) : Em :=
  match e.take c n with
  | (args, e1) => e1.push (match rev args [] with | a :: _ => a | [] => 0)

def Em.callExit (e : Em) (c : Ctx) (n : Nat) : Em :=
  match e.take c n with
  | (args, e1) =>
    let callee := match c.node n with | some nd => nd.callee | none => none
    let target := match callee with | some i => lookupNat c.ids i | none => none
    -- `Compute::instIdx` allocates an id for every call it does not specialise.
    match e1.fresh with
    | (_, e2) =>
      let e3 := match target with
        | some _ => e2
        | none => e2.refuse "a call this build cannot resolve to exactly one Nyn body"
      let words := (match target with | some t => t | none => 0) :: (dropN 1 args)
      let isVoid := c.primOf n == some K.primVoid
      if isVoid then
        match e3.declare Op.typeVoid 0 [] with
        | (v, e4) =>
          match e4.instruction Op.functionCall v words with
          | (id, e5) => e5.push id
      else
        match e3.produce c n Op.functionCall words with
        | (id, e4) => e4.push id

def Em.letExit (e : Em) (c : Ctx) (n : Nat) : Em :=
  match e.take c n with
  | (args, e1) =>
    match c.node n with
    | some nd =>
      match nd.loc, nthNat args 0 with
      | some l, some v =>
        let mut_ := match nthLocal c.b.locals l with | some lc => lc.mutable | none => false
        if mut_ then (e1.nope "a mutable local (Function variable)").push 0
        else ({ e1 with homes := setNth e1.homes l v }).push 0
      | _, _ => (e1.refuse "a binding with no initialiser").push 0
    | none => e1.push 0

def Em.blockExit (e : Em) (c : Ctx) (n : Nat) : Em :=
  match e.take c n with
  | (args, e1) =>
    let produces := match c.node n with | some nd => (nd.flags / 4) % 2 == 1 | none => false
    e1.push (if produces then (match rev args [] with | a :: _ => a | [] => 0) else 0)

/-- `KIND_STEPS`: the first step of a node kind. -/
def kindStep (kind : Nat) : Nat :=
  if kind == 1 || kind == 7 then 4
  else if kind == 2 || kind == 3 || kind == 4 then 1
  else if kind == 5 then 2
  else if kind == 9 || kind == 12 || kind == 13 || kind == 14 || kind == 15 || kind == 16
      || kind == 17 || kind == 22 || kind == 23 || kind == 24 then 3
  else 100

/-- `EXITS`: the exit step `enter` schedules after a node's children. -/
def exitStep (kind : Nat) : Nat :=
  if kind == 9 then 9 else if kind == 12 then 12 else if kind == 14 then 5
  else if kind == 15 then 7 else if kind == 16 then 10 else if kind == 17 then 11
  else if kind == 22 then 13 else if kind == 23 then 15 else if kind == 24 then 14
  else 100

def Em.spawn (c : Ctx) (n : Nat) : Nat × Nat := (kindStep (c.kind n), n)

def Em.schedule (e : Em) (tasks : List (Nat × Nat)) : Em := { e with stack := tasks ++ e.stack }

def Em.enter (e : Em) (c : Ctx) (n : Nat) : Em :=
  e.schedule ((c.kids n).map (fun k => Em.spawn c k) ++ [(exitStep (c.kind n), n)])

def Em.dispatch (e : Em) (c : Ctx) (step n : Nat) : Em :=
  if step == 1 then e.constant c n
  else if step == 2 then e.local_ c n
  else if step == 3 then e.enter c n
  else if step == 4 then e.push 0
  else if step == 5 then e.binaryExit c n
  else if step == 7 then e.convertExit c n
  else if step == 9 then e.fieldExit c n
  else if step == 10 then e.aggregateExit c n
  else if step == 11 then e.passExit c n
  else if step == 12 then e.callExit c n
  else if step == 13 then e.letExit c n
  else if step == 14 then e.blockExit c n
  else if step == 15 then (match e.take c n with | (_, e1) => e1.push 0)
  else (e.nope ("an expression form of kind " ++ Nat.repr (c.kind n))).push 0

def Em.drive (e : Em) (c : Ctx) : Nat → Em
  | 0 => e
  | f + 1 =>
    match e.stack with
    | [] => e
    | (s, n) :: rest => ({ e with stack := rest }.dispatch c s n).drive c f

def isVoidTy : KTy → Bool
  | .prim p => p == K.primVoid
  | .rc _ => false

/-! ### Functions (`function`) -/

def Em.paramTypes (e : Em) (c : Ctx) : List Nat → List (Option Nat) × Em
  | [] => ([], e)
  | p :: ps =>
    let t := match nthLocal c.b.locals p with | some l => l.ty | none => KTy.prim 18
    match e.ty c.k.recs t with
    | (x, e1) =>
      match e1.paramTypes c ps with
      | (xs, e2) => (x :: xs, e2)

def Em.emitParams (e : Em) : List Nat → List (Option Nat) → Em
  | [], _ => e
  | _, [] => e
  | p :: ps, t :: ts =>
    match e.fresh with
    | (v, e1) =>
      let e2 := e1.emitF Op.functionParameter [(match t with | some x => x | none => 0), v]
      ({ e2 with homes := setNth e2.homes p v }).emitParams ps ts

/-- Emit one body as a SPIR-V function with id `id`. -/
def Em.function (e : Em) (c : Ctx) (id : Nat) : Em :=
  let b := c.b
  match e.ty c.k.recs b.result with
  | (result, e1) =>
    match e1.paramTypes c b.params with
    | (pts, e2) =>
      let r := match result with | some x => x | none => 0
      let sig := r :: (pts.map fun t => match t with | some x => x | none => 0)
      match e2.declare Op.typeFunction 0 sig with
      | (ft, e3) =>
        let e4 := e3.emitF Op.function [r, id, 0, ft]
        let e5 := { e4 with homes := zeros b.locals.length }.emitParams b.params pts
        match e5.fresh with
        | (label, e6) =>
          let e7 := e6.emitF Op.label [label]
          let e8 :=
            match b.root with
            | some root => ({ e7 with stack := [Em.spawn c root], values := [] }).drive c 1048576
            | none => e7.refuse "a function with no body"
          let isVoid := isVoidTy b.result
          let v := match e8.values with | x :: _ => x | [] => 0
          let e9 := if isVoid then e8.emitF Op.returnOp [] else e8.emitF Op.returnValue [v]
          e9.emitF Op.functionEnd []

/-! ### Entry points of the render stages (`spv_stages.rs`) -/

def Em.interfaceVariable (e : Em) (class_ ty : Nat) (builtin : Option Nat) (loc : Nat) (flat : Bool) :
    Nat × Em :=
  match e.declare Op.typePointer 0 [class_, ty] with
  | (ptr, e1) =>
    match e1.fresh with
    | (v, e2) =>
      let e3 := e2.emit secGlobals Op.variableOp [ptr, v, class_]
      let e4 :=
        match builtin with
        | some bi => e3.emit secAnnotations Op.decorate [v, Enum.decBuiltIn, bi]
        | none => e3.emit secAnnotations Op.decorate [v, Enum.decLocation, loc]
      (v, if flat then e4.emit secAnnotations Op.decorate [v, Enum.decFlat] else e4)

/-- The members of an interface record with their `@flat` flags. -/
def memberTys (r : KRec) : List (KTy × Bool) := zipFlat r.members r.flats
where
  zipFlat : List KTy → List Bool → List (KTy × Bool)
    | [], _ => []
    | t :: ts, [] => (t, false) :: zipFlat ts []
    | t :: ts, f :: fs => (t, f) :: zipFlat ts fs

/-- `is_integer`: a scalar or a vector's element that is `i32` or `u32`. -/
def isIntegerTy (recs : List KRec) : KTy → Bool
  | .prim p => p == K.primI32 || p == K.primU32
  | .rc i =>
    match nthRec recs i with
    | some r =>
      if r.vector then
        (match r.members with
          | .prim p :: _ => p == K.primI32 || p == K.primU32
          | _ => false)
      else false
    | none => false

def Em.outputs (e : Em) (recs : List KRec) : List (KTy × Bool) → Nat → List (Nat × Nat) × Em
  | [], _ => ([], e)
  | (t, flat) :: rest, pos =>
    match e.ty recs t with
    | (sp, e1) =>
      let s := match sp with | some x => x | none => 0
      match (if pos == 0 then e1.interfaceVariable Enum.scOutput s (some Enum.biPosition) 0 false
             else e1.interfaceVariable Enum.scOutput s none (pos - 1) (flat || isIntegerTy recs t)) with
      | (v, e2) =>
        match e2.outputs recs rest (pos + 1) with
        | (vs, e3) => ((v, s) :: vs, e3)

def firstOf : List (Nat × Nat) → List Nat
  | [] => []
  | (v, _) :: l => v :: firstOf l

def Em.extracts (e : Em) (returned : Nat) : List (Nat × Nat) → Nat → Em
  | [], _ => e
  | (v, s) :: rest, pos =>
    match e.fresh with
    | (part, e1) =>
      let e2 := e1.emitF Op.compositeExtract [s, part, returned, pos]
      (e2.emitF Op.store [v, part]).extracts returned rest (pos + 1)

def mainBytes : List Nat := [109, 97, 105, 110]

/-- The vertex entry point: loads the builtins into a `Vertex`, calls the kernel, stores each
member of the returned interface record. -/
def Em.vertexEntry (e : Em) (recs : List KRec) (entry : Nat) (first result : KTy) : Nat × Em :=
  let e0 := { e with m := e.m.setVersion Enum.version13 }
  match e0.declare Op.typeVoid 0 [] with
  | (void, e1) =>
    match e1.scalar K.primU32 with
    | (uintO, e2) =>
      let uint := match uintO with | some x => x | none => 0
      match e2.interfaceVariable Enum.scInput uint (some Enum.biVertexIndex) 0 false with
      | (index, e3) =>
        match e3.interfaceVariable Enum.scInput uint (some Enum.biInstanceIndex) 0 false with
        | (instIdx, e4) =>
          let members :=
            match result with
            | .rc i => (match nthRec recs i with | some r => memberTys r | none => [])
            | .prim _ => []
          match e4.outputs recs members 0 with
          | (outs, e5) =>
            match e5.fresh with
            | (main, e6) =>
              let point := [Enum.modelVertex, main] ++ literalBytes mainBytes ++ [index, instIdx]
                ++ firstOf outs
              match e6.declare Op.typeFunction 0 [void] with
              | (ft, e7) =>
                let e8 := e7.emit secMemoryModel Op.memoryModel [Enum.addressingLogical, Enum.memoryGlsl450]
                let e9 := e8.emit secEntryPoints Op.entryPoint point
                let e10 := e9.emitF Op.function [void, main, 0, ft]
                match e10.fresh with
                | (label, e11) =>
                  let e12 := e11.emitF Op.label [label]
                  match e12.ty recs first with
                  | (vt, e13) =>
                    match e13.ty recs result with
                    | (rt, e14) =>
                      let vtid := match vt with | some x => x | none => 0
                      let rtid := match rt with | some x => x | none => 0
                      match e14.fresh with
                      | (vi, e15) =>
                      match e15.fresh with
                      | (ii, e16) =>
                      match e16.fresh with
                      | (vx, e17) =>
                        let e18 := e17.emitF Op.load [uint, vi, index]
                        let e19 := e18.emitF Op.load [uint, ii, instIdx]
                        let e20 := e19.emitF Op.compositeConstruct [vtid, vx, vi, ii]
                        match e20.fresh with
                        | (ret, e21) =>
                          let e22 := e21.emitF Op.functionCall [rtid, ret, entry, vx]
                          let e23 := e22.extracts ret outs 0
                          let e24 := e23.emitF Op.returnOp []
                          (main, e24.emitF Op.functionEnd [])

/-! ### The module (`LowerApi::kernel`) -/

/-- `reach`: the bodies a kernel reaches, entry first, callees in the order their call sites appear
in the walk of each body in turn (arena order). -/
def callSites (b : KBody) : List Nat := go b.nodes
where
  go : List KNode → List Nat
    | [] => []
    | n :: rest =>
      (if n.kind == K.kCall then (match n.callee with | some x => [x] | none => []) else []) ++ go rest

def appendNew (fs : List Nat) : List Nat → List Nat
  | [] => fs
  | x :: xs => if memNat x fs then appendNew fs xs else appendNew (fs ++ [x]) xs

def reachGo (k : KKernel) : Nat → Nat → List Nat → List Nat
  | 0, _, fs => fs
  | f + 1, i, fs =>
    match nthNat fs i with
    | none => fs
    | some ident =>
      match findBody k.bodies ident with
      | none => reachGo k f (i + 1) fs
      | some b => reachGo k f (i + 1) (appendNew fs (callSites b))

def allocIds : Em → List Nat → List (Nat × Nat) × Em
  | e, [] => ([], e)
  | e, i :: is =>
    match e.fresh with
    | (id, e1) =>
      match allocIds e1 is with
      | (rest, e2) => ((i, id) :: rest, e2)

def Em.functions (e : Em) (k : KKernel) (ids : List (Nat × Nat)) : List Nat → Em
  | [] => e
  | i :: is =>
    match findBody k.bodies i, lookupNat ids i with
    | some b, some id => (e.function { k := k, b := b, ids := ids } id).functions k ids is
    | _, _ => (e.refuse "a reached body with no lowering input").functions k ids is

/-- `compute_capabilities`: `Shader`, and unless `@contract` the float controls. -/
def Em.capabilities (e : Em) (contract : Bool) (main : Nat) : Em :=
  let e1 := e.emit secCapabilities Op.capability [Enum.capShader]
  if contract then e1
  else
    let e2 := e1.emit secCapabilities Op.capability [4466]
    let e3 := e2.emit secExtensions Op.extension (literalBytes extName)
    e3.emit secExecutionModes Op.executionMode [main, 4461, 32]
where
  extName : List Nat :=
    [83, 80, 86, 95, 75, 72, 82, 95, 102, 108, 111, 97, 116, 95, 99, 111, 110, 116, 114, 111, 108, 115]

/-- The lowering's result: the module, and why there is none. -/
structure Lowered where
  m : SMod
  refused : List String
  unported : List String

/-- Lower one kernel to a module. -/
def lower (k : KKernel) : Lowered :=
  let fs := reachGo k 256 0 [k.entry]
  match allocIds Em.empty fs with
  | (ids, e0) =>
    -- `entry_main` declares `f32` first.
    match e0.declare Op.typeFloat 0 [32] with
    | (_, e1) =>
      match findBody k.bodies k.entry, lookupNat ids k.entry with
      | some eb, some entryId =>
        let first := match eb.params with
          | p :: _ => (match nthLocal eb.locals p with | some l => l.ty | none => KTy.prim 18)
          | [] => KTy.prim 18
        if k.stage == 0 then
          match e1.vertexEntry k.recs entryId first eb.result with
          | (main, e2) =>
            let e3 := e2.functions k ids fs
            let e4 := e3.capabilities k.contract main
            { m := e4.m, refused := e4.refused, unported := e4.unported }
        else
          { m := e1.m, refused := e1.refused,
            unported := "a fragment or compute entry point" :: e1.unported }
      | _, _ => { m := e1.m, refused := ["the entry body"], unported := [] }

/-- The module's bytes, or `none` with the reasons. -/
def kernelBytes (k : KKernel) : Option (List Nat) :=
  let r := lower k
  if r.refused.isEmpty && r.unported.isEmpty then r.m.bytes else none

end Spv
end NynPlugin
