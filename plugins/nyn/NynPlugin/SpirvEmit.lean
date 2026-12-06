import NynPlugin.SpirvState
/-!
# `NynPlugin.SpirvEmit`: the expression steps of nyn's SPIR-V lowering (WG-6399)

`spv_emit.rs`, `spv_literal.rs` and `spv_division.rs` as Noema definitions: the accessors over the current
body, the operator tables, the post-order steps of the worklist machine (constants, locals, operators,
conversions, selects, records, calls' common part) and the float operations.  Step numbers are nyn's.
-/
namespace NynPlugin
namespace Spv
open Codegen.Spirv

/-! ## Accessors over the body being lowered -/

def body : L KBody := do
  let s ← get
  return (s.kernel.functions[s.cur]?.getD default)

def ex (i : Nat) : L KExpr := do return ((← body).exprs[i]?.getD default)

def kindE (i : Nat) : L Nat := do
  return match (← body).exprs[i]? with | some e => e.kind | none => 0

def auxE (i : Nat) : L Nat := do
  return match (← body).exprs[i]? with | some e => e.aux | none => 0

def immE (i : Nat) : L Int := do
  return match (← body).exprs[i]? with | some e => e.imm | none => 0

def hasFlag (i bit : Nat) : L Bool := do
  return match (← body).exprs[i]? with | some e => (e.flags / 2 ^ bit) % 2 == 1 | none => false

def childrenE (i : Nat) : L (Array Nat) := do
  let b ← body
  match b.exprs[i]? with
  | some e => return b.children.extract e.cstart (e.cstart + e.ccount)
  | none => return #[]

def childAt (i n : Nat) : L (Option Nat) := do return (← childrenE i)[n]?

def tyOfE (i : Nat) : L (Option Nat) := do
  return match (← body).exprs[i]? with | some e => some e.ty | none => none

def localOf (i : Nat) : L (Option Nat) := do
  return match (← body).exprs[i]? with | some e => e.loc | none => none

def bodyLen : L Nat := do return (← body).exprs.size

def deviceTy (i : Nat) : L (Option Nat) := do
  match (← tyOfE i) with
  | some t => ty t
  | none => return none

def classOf (i : Nat) : L Nat := do
  match (← tyOfE i) with
  | some t => return classOfPrim (primitiveOf (← arenaOf) t)
  | none => return cOther

def classOfTy (t : Nat) : L Nat := do return classOfPrim (primitiveOf (← arenaOf) t)

def isResourceTyped (i : Nat) : L Bool := do
  match (← tyOfE i) with
  | some t => return isResource (← arenaOf) t
  | none => return false

def handing (i : Nat) : L Nat := do
  let a ← arenaOf
  match (← tyOfE i) with
  | none => return 0
  | some t =>
    let handle := isHandle a t
    let storage := resourceKindOf a t == some rStorage
    return (if handle then 1 else 0) + (if handle && storage then 1 else 0)

def resourceIndex (i : Nat) : L (Option Nat) := do
  match (← localOf i) with
  | some l => return ((← get).resLocals[l]?).bind (fun x => x)
  | none => return none

def isClaimed : L Bool := do return ((← body).flags / 2) % 2 == 1

def refuseIfClaimed (what : String) : L Unit := do
  if (← isClaimed) then refuse s!"{what} under a deterministic claim"

/-- One instruction of the function being emitted. -/
def label (l : Nat) : L Unit := do
  emitF Op.label [l]
  modify fun s => { s with block := l, terminated := false }

def pushV (v : Nat) : L Unit := modify fun s => { s with values := s.values.push v }

def popV : L Nat := do
  let s ← get
  match s.values.back? with
  | some v => set { s with values := s.values.pop }; return v
  | none => return 0

def takeV (n : Nat) : L (Array Nat) := do
  let s ← get
  let from_ := s.values.size - min n s.values.size
  set { s with values := s.values.extract 0 from_ }
  return s.values.extract from_ s.values.size

def takeNode (node : Nat) : L (Array Nat) := do takeV (← childrenE node).size

def kindStep (k : Nat) : Nat :=
  if k == 1 || k == 7 then 4
  else if k == 2 || k == 3 || k == 4 then 1
  else if k == 5 then 2
  else if k == 9 || k == 10 then 21
  else if k == 11 then 23
  else if k == 21 then 19
  else if k == 27 then 26
  else if k == 28 then 30
  else if k == 30 then 36
  else if k == 31 then 39
  else if k == 32 then 33
  else if k == 0 || k == 6 || k == 8 || k == 25 || k == 26 || k == 33 then 0
  else 3

def exitStep (k : Nat) : Nat :=
  match k with
  | 9 => 9 | 12 => 12 | 13 => 6 | 14 => 5 | 15 => 7 | 16 => 10 | 17 => 11 | 18 => 8 | 19 => 8
  | 20 => 18 | 22 => 13 | 23 => 15 | 24 => 14 | 29 => 25
  | _ => 0

def spawn (node : Nat) : L Task := do return { step := kindStep (← kindE node), node := node }

def schedule (tasks : List Task) : L Unit := modify fun s => { s with stack := tasks ++ s.stack }

/-- `produce`: the node's device type, a fresh id, the instruction; a refusal when the type has no form. -/
def produce (node op : Nat) (operands : List Nat) : L Nat := do
  let t ← deviceTy node
  let id ← newId
  match t with
  | some tt => emitF op ([tt, id] ++ operands)
  | none => refuse "a value whose type has no device representation"
  return id

/-! ## Literals and operator tables -/

def literalDepth : Nat := 8

def wraps (e : KExpr) : Bool := (e.kind == 13 && e.aux == 0) || (e.kind == 15 && e.aux == 0)

/-- The chain of negations and value conversions from `node` down, at most `limit` long. -/
def wrapChain (node limit : Nat) : L (List Nat) := do
  let b ← body
  let mut chain : List Nat := [node]
  let mut cur := node
  for _ in [1:limit] do
    match b.exprs[cur]? with
    | some e =>
      if wraps e then
        match (← childAt cur 0) with
        | some c => chain := chain ++ [c]; cur := c
        | none => break
      else break
    | none => break
  return chain

def representable (v : Int) (cls : Nat) : Option Nat :=
  let low : Int := if cls == cSigned then -2147483648 else 0
  let high : Int := if cls == cSigned then 2147483647 else 4294967295
  if v ≥ low && v ≤ high then some (lo32 v) else none

def literalBits (node : Nat) : L (Option Nat) := do
  let chain ← wrapChain node literalDepth
  let mut integer := true
  let mut negations := 0
  for at_ in chain do
    let c ← classOf at_
    if !(c == cSigned || c == cUnsigned) then integer := false
    if (← kindE at_) == 13 && (← auxE at_) == 0 then negations := negations + 1
  let leaf := chain.getLast?
  match leaf with
  | none => return none
  | some l =>
    let isInt := (← kindE l) == 2
    let imm ← immE l
    let lit : Option Int := if isInt then some imm else none
    let cls ← classOf l
    match lit with
    | some v =>
      if !integer then return none
      match representable v cls with
      | none => return none
      | some bits =>
        let mut b := bits
        for _ in [0:negations] do b := (4294967296 - b) % 4294967296
        return some b
    | none => return none

def maskedBound (amount width : Nat) : L (Option Nat) := do
  let masks := (← kindE amount) == 14 && (← auxE amount) == 5
  let c ← classOf amount
  let integer := c == cSigned || c == cUnsigned
  let mut found : Option Nat := none
  for side in [0, 1] do
    if found.isNone then
      match (← childAt amount side) with
      | some s =>
        match (← literalBits s) with
        | some bits => if bits < width then found := some bits
        | none => pure ()
      | none => pure ()
  return if masks && integer then found else none

/-- The shift operation a proved-in-range amount allows, or `none`. -/
def shiftOp (cls code : Nat) (bits : Option Nat) (width : Nat) : Option Nat :=
  let op : Option Nat :=
    if cls == cSigned then (if code == 8 then some Op.shiftLeftLogical else if code == 9 then some Op.shiftRightArithmetic else none)
    else if cls == cUnsigned then (if code == 8 then some Op.shiftLeftLogical else if code == 9 then some Op.shiftRightLogical else none)
    else none
  match bits with
  | some b => if b < max width 32 then op else none
  | none => none

def binaryOp (cls code : Nat) : Option Nat :=
  if cls == cFloat then
    match code with
    | 0 => some Op.fAdd | 1 => some Op.fSub | 2 => some Op.fMul | 3 => some Op.fDiv
    | 10 => some Op.fOrdEqual | 11 => some Op.fUnordNotEqual | 12 => some Op.fOrdLessThan
    | 13 => some Op.fOrdLessThanEqual | 14 => some Op.fOrdGreaterThan | 15 => some Op.fOrdGreaterThanEqual
    | _ => none
  else if cls == cSigned || cls == cUnsigned then
    let signed := cls == cSigned
    match code with
    | 0 => some Op.iAdd | 1 => some Op.iSub | 2 => some Op.iMul
    | 5 => some Op.bitwiseAnd | 6 => some Op.bitwiseOr | 7 => some Op.bitwiseXor
    | 10 => some Op.iEqual | 11 => some Op.iNotEqual
    | 12 => some (if signed then Op.sLessThan else Op.uLessThan)
    | 13 => some (if signed then Op.sLessThanEqual else Op.uLessThanEqual)
    | 14 => some (if signed then Op.sGreaterThan else Op.uGreaterThan)
    | 15 => some (if signed then Op.sGreaterThanEqual else Op.uGreaterThanEqual)
    | _ => none
  else if cls == cMask then
    match code with
    | 5 => some Op.logicalAnd | 6 => some Op.logicalOr | 7 => some Op.logicalNotEqual
    | 10 => some Op.logicalEqual | 11 => some Op.logicalNotEqual
    | _ => none
  else none

def divisionOp (cls code : Nat) : Option Nat :=
  if cls == cSigned && (code == 3 || code == 4) then some Op.sDiv
  else if cls == cUnsigned && code == 3 then some Op.uDiv
  else if cls == cUnsigned && code == 4 then some Op.uMod
  else none

/-- A nonzero integer literal divisor (not -1 for a signed type), through value conversions that keep its type. -/
def literalDivisor (at_ cls : Nat) : L (Option Int) := do
  let integer := cls == cSigned || cls == cUnsigned
  let a ← arenaOf
  let primOf (n : Nat) : L (Option Nat) := do
    match (← tyOfE n) with | some t => return primitiveOf a t | none => return none
  let own ← primOf at_
  let path ← wrapChainConv at_
  let mut identity := true
  for n in path do
    if (← primOf n) != own then identity := false
  match path.getLast? with
  | none => return none
  | some leaf =>
    let negated := (← kindE leaf) == 13 && (← auxE leaf) == 0
    let target ← if negated then childAt leaf 0 else pure (some leaf)
    match target with
    | none => return none
    | some tg =>
      if (← kindE tg) != 2 then return none
      let v0 ← immE tg
      let v := if negated then -v0 else v0
      let ok := integer && identity && v != 0 && ((cls == cUnsigned && v > 0) || (cls == cSigned && v != -1))
      return if ok then some v else none
where
  wrapChainConv (node : Nat) : L (List Nat) := do
    let mut chain : List Nat := [node]
    let mut cur := node
    for _ in [1:4] do
      if (← kindE cur) == 15 && (← auxE cur) == 0 then
        match (← childAt cur 0) with
        | some c => chain := chain ++ [c]; cur := c
        | none => break
      else break
    return chain

def arithmetic (typed cls code lhs rhs : Nat) (divisor : Option Nat) : L Nat := do
  let literal ← match divisor with | some d => literalDivisor d cls | none => pure none
  let divided := if literal.isSome then divisionOp cls code else none
  let a ← arenaOf
  let width := match (← tyOfE typed) with | some t => integerWidth a t | none => 32
  let amount ← match divisor with
    | some d =>
      match (← literalBits d) with
      | some b => pure (some b)
      | none => maskedBound d width
    | none => pure none
  let shifted := shiftOp cls code amount width
  let op := match divided with
    | some o => some o
    | none => match shifted with
      | some o => some o
      | none => binaryOp cls code
  if op.isNone then refuse "an operator with no device operation on this type"
  if op == some Op.fDiv then refuseIfClaimed "÷"
  let composed := divided.isSome && cls == cSigned && code == 4
  let id ← if composed then do
      let int := (← deviceTy typed).getD 0
      let quotient ← instruction Op.sDiv int [lhs, rhs]
      let product ← instruction Op.iMul int [quotient, rhs]
      produce typed Op.iSub [lhs, product]
    else produce typed (op.getD 0) [lhs, rhs]
  let contracted := cls == cFloat && code ≤ 3 && !(← get).contract
  if contracted then emitSec secAnnotations Op.decorate [id, Enum.decNoContraction]
  return id

/-! ## Steps -/

def refuseStep (_ : Task) : L Unit := do
  refuse "a form the device back end does not lower"
  pushV 0

def nothingStep (_ : Task) : L Unit := pushV 0

def constantStep (task : Task) : L Unit := do
  let e ← ex task.node
  let t ← deviceTy task.node
  let bits := lo32 e.imm
  let isMask := e.kind == 4
  let op := if isMask then (if bits != 0 then Op.constantTrue else Op.constantFalse) else Op.constant
  let a ← arenaOf
  let wide := match (← tyOfE task.node) with
    | some ty => (primitiveOf a ty == some pU64) || (primitiveOf a ty == some pI64)
    | none => false
  let high := hi32 e.imm
  let value ← match t with
    | some tt =>
      let operands := [tt] ++ (if !isMask then [bits] else []) ++ (if wide then [high] else [])
      pure (some (← declare op 1 operands))
    | none => pure none
  if value.isNone then refuse "a literal whose type has no device representation"
  let denormal := e.kind == 3 && (← classOf task.node) == cFloat && (bits / 8388608) % 256 == 0 && bits % 8388608 != 0
  if denormal then refuse "an f32 literal that is a denormal"
  pushV (value.getD 0)

def localStep (task : Task) : L Unit := do
  let s ← get
  let l := (← localOf task.node)
  let home := match l with | some i => (s.homes[i]?).getD 0 | none => 0
  let vr := match l with | some i => (s.variables[i]?).bind (fun x => x) | none => none
  match vr with
  | some v => pushV (← produce task.node Op.load [v])
  | none => pushV home

def enterStep (task : Task) : L Unit := do
  let k ← kindE task.node
  let exit := exitStep k
  let cs ← childrenE task.node
  let mut tasks : List Task := []
  for c in cs do tasks := tasks ++ [← spawn c]
  schedule (tasks ++ [{ step := exit, node := task.node }])

def binaryExit (task : Task) : L Unit := do
  let args ← takeNode task.node
  let cs ← childrenE task.node
  let operand := cs[0]?.getD task.node
  let cls ← classOf operand
  let code ← auxE task.node
  let id ← arithmetic task.node cls code (args[0]?.getD 0) (args[1]?.getD 0) cs[1]?
  pushV id

def unaryExit (task : Task) : L Unit := do
  let args ← takeNode task.node
  let cls ← classOf task.node
  let code ← auxE task.node
  let negate := code == 0
  let integer := cls == cSigned || cls == cUnsigned
  let op : Option Nat :=
    if negate && cls == cFloat then some Op.fNegate
    else if negate && integer then some Op.sNegate
    else if code == 1 && cls == cMask then some Op.logicalNot else none
  if op.isNone then refuse "a unary operator with no device operation on this type"
  pushV (← produce task.node (op.getD 0) [args[0]?.getD 0])

def bitScalar (a : Arena) (t : Nat) : Bool :=
  let p := primitiveOf a t
  p == some pF32 || p == some pI32 || p == some pU32

def convertOp (from_ to : Nat) : Option Nat :=
  if from_ == cFloat then (if to == cSigned then some Op.convertFToS else if to == cUnsigned then some Op.convertFToU else none)
  else if from_ == cSigned then (if to == cFloat then some Op.convertSToF else if to == cUnsigned then some Op.bitcast else none)
  else if from_ == cUnsigned then (if to == cFloat then some Op.convertUToF else if to == cSigned then some Op.bitcast else none)
  else none

def resize (node value from_ to width : Nat) : L Nat := do
  let signed := from_ == cSigned
  let rt ← declare Op.typeInt 0 [width, if signed then 1 else 0]
  let r ← instruction (if signed then Op.sConvert else Op.uConvert) rt [value]
  if from_ == to then return r else produce node Op.bitcast [r]

def saturate (node value cls convert : Nat) : L Nat := do
  let (low, limit, below, above) : Nat × Nat × Nat × Nat :=
    if cls == cSigned then (0xcf000000, 0x4f000000, 0x80000000, 0x7fffffff)
    else if cls == cUnsigned then (0, 0x4f800000, 0, 0xffffffff) else (0, 0, 0, 0)
  let int := (← deviceTy node).getD 0
  let float ← floatTy
  let boolean ← boolTy
  let lowC ← constant float low
  let limitC ← constant float limit
  let zeroF ← constant float 0
  let belowC ← constant int below
  let aboveC ← constant int above
  let none_ ← constant int 0
  let fromLow ← instruction Op.fOrdGreaterThanEqual boolean [value, lowC]
  let underLimit ← instruction Op.fOrdLessThan boolean [value, limitC]
  let inside ← instruction Op.logicalAnd boolean [fromLow, underLimit]
  let safe ← instruction Op.select float [inside, value, zeroF]
  let exact ← instruction convert int [safe]
  let over ← instruction Op.fOrdGreaterThanEqual boolean [value, limitC]
  let under ← instruction Op.fOrdLessThan boolean [value, lowC]
  let floor ← instruction Op.select int [under, belowC, none_]
  let clamped ← instruction Op.select int [over, aboveC, floor]
  instruction Op.select int [inside, exact, clamped]

def convertExit (task : Task) : L Unit := do
  let args ← takeNode task.node
  let value := args[0]?.getD 0
  let cs ← childrenE task.node
  let source := cs[0]?.getD task.node
  let from_ ← classOf source
  let to ← classOf task.node
  let aux ← auxE task.node
  let a ← arenaOf
  let valueKind := aux == 0
  let typed (n : Nat) : L Bool := do
    match (← tyOfE n) with | some t => return bitScalar a t | none => return false
  let reinterpreted := aux == 1 && (← typed source) && (← typed task.node)
  let width (n : Nat) : L Nat := do
    match (← tyOfE n) with | some t => return integerWidth a t | none => return 0
  let w0 ← width source
  let w1 ← width task.node
  let resized := valueKind && w0 != 0 && w1 != 0 && w0 != w1
  let identity := (valueKind || reinterpreted) && from_ == to && from_ != cOther && !resized
  let op : Option Nat := if valueKind && !resized then convertOp from_ to else if reinterpreted then some Op.bitcast else none
  let saturating := op == some Op.convertFToS || op == some Op.convertFToU
  if op.isNone && !identity && !resized then refuse "a conversion with no device representation"
  let converted ←
    if identity then pure value
    else if resized then resize task.node value from_ to w1
    else if saturating then saturate task.node value to (op.getD 0)
    else produce task.node (op.getD 0) [value]
  pushV converted

/-! ### Member trees -/

structure MemberNode where
  ty : Nat
  parent : Nat
  index : Nat
  deriving Inhabited

def memberParts (a : Arena) (t : Nat) : List (Nat × Nat) :=
  let length := (a[t]?).map (·.length) |>.getD 0
  let elem := (indexedParts a t).map (·.1) |>.take 1
  let repeated := elem.map (fun e => (List.range length).map fun k => (e, k)) |>.flatten
  if kindOf a t == kArray then repeated else indexedParts a t

def memberTree (a : Arena) (t : Nat) : Array MemberNode := Id.run do
  let mut tree : Array MemberNode := #[{ ty := underlying a t, parent := 0, index := 0 }]
  let mut frontierLo := 0
  let mut frontierHi := 1
  for _ in [0:nestLimit] do
    let start := tree.size
    for nd in [frontierLo:frontierHi] do
      let p := (tree[nd]?.getD default)
      let parts := if isComposite a p.ty then memberParts a p.ty else []
      for (m, i) in parts do
        tree := tree.push { ty := m, parent := nd, index := i }
    frontierLo := start
    frontierHi := tree.size
  return tree

def chooseRecord (t condition when otherwise : Nat) : L Nat := do
  let a ← arenaOf
  let tree := memberTree a t
  let mut types : Array Nat := #[]
  for n in tree do types := types.push ((← ty n.ty).getD 0)
  let mut lefts : Array Nat := #[when]
  let mut rights : Array Nat := #[otherwise]
  for k in [1:tree.size] do
    let n := (tree[k]?.getD default)
    let tt := (types[k]?.getD default)
    let l ← instruction Op.compositeExtract tt [(lefts[n.parent]?.getD default), n.index]
    lefts := lefts.push l
    let r ← instruction Op.compositeExtract tt [(rights[n.parent]?.getD default), n.index]
    rights := rights.push r
  let records := tree.map fun n => isComposite a n.ty
  let mut chosen : Array Nat := #[]
  for k in [0:tree.size] do
    if !(records[k]?.getD default) then chosen := chosen.push (← instruction Op.select (types[k]?.getD default) [condition, (lefts[k]?.getD default), (rights[k]?.getD default)])
    else chosen := chosen.push 0
  for j in [0:tree.size] do
    let k := tree.size - 1 - j
    if (records[k]?.getD default) then
      let mut members : List Nat := []
      for c in [1:tree.size] do
        if (tree[c]?.getD default).parent == k then members := members ++ [(chosen[c]?.getD default)]
      let built ← instruction Op.compositeConstruct (types[k]?.getD default) members
      chosen := chosen.setIfInBounds k built
  return (chosen[0]?.getD default)

def selectExit (task : Task) : L Unit := do
  let args ← takeNode task.node
  let a ← arenaOf
  let t := ← tyOfE task.node
  if (match t with | some x => isHandle a x | none => false) then refuse "a select between two resources"
  let merging := (← kindE task.node) == 19
  let order : List Nat := if merging then [2, 1, 0] else [0, 1, 2]
  let words := order.map fun i => args[i]?.getD 0
  let record := match t with | some x => if isRecord a (underlying a x) then some x else none | none => none
  match record with
  | none => pushV (← produce task.node Op.select words)
  | some x =>
    let typed ← deviceTy task.node
    if typed.isNone then refuse "a select over a record with no device representation"
    match typed with
    | none => pushV 0
    | some _ => pushV (← chooseRecord x (words[0]?.getD 0) (words[1]?.getD 0) (words[2]?.getD 0))

def fieldExit (task : Task) : L Unit := do
  let args ← takeNode task.node
  let index := lo32 (← immE task.node)
  pushV (← produce task.node Op.compositeExtract [args[0]?.getD 0, index])

def aggregateExit (task : Task) : L Unit := do
  let cs ← childrenE task.node
  let mut spreads := (← auxE task.node) == 1
  for c in cs do
    let x ← auxE c
    if x == 2 || x == 3 then spreads := true
  if spreads then refuse "a spread initializer"
  let args ← takeNode task.node
  let mut placed : List (Nat × Nat) := []
  for (c, v) in cs.toList.zip args.toList do
    placed := placed ++ [(lo32 (← immE c), v)]
  let sorted := placed.mergeSort (fun x y => x.1 ≤ y.1)
  pushV (← produce task.node Op.compositeConstruct (sorted.map (·.2)))

def passExit (task : Task) : L Unit := do
  let args ← takeNode task.node
  pushV (args.back?.getD 0)

def loadExit (task : Task) : L Unit := do
  let p ← popV
  pushV (← produce task.node Op.load [p])

def referenceStep (task : Task) : L Unit := do
  let a ← arenaOf
  let node := task.node
  let operand ← childAt node 0
  let typed ← match operand with | some o => tyOfE o | none => pure none
  let referent := match typed with | some t => referenceOf a (underlying a t) | none => none
  let shared := match referent with | some (_, s) => s | none => false
  let exclusive := match referent with | some (_, s) => !s | none => false
  match operand with
  | some c =>
    if shared then schedule [← spawn c, { step := 11, node := node }]
    else if exclusive then schedule [← spawn c, { step := 24, node := node }]
    else
      refuse "a pointer dereference"
      pushV 0
  | none =>
    refuse "a pointer dereference"
    pushV 0

def letExit (task : Task) : L Unit := do
  let args ← takeNode task.node
  let slot ← localOf task.node
  let value := args[0]?
  if value.isNone then refuse "a binding with no initialiser"
  let a ← arenaOf
  let b ← body
  match slot with
  | some sl =>
    if (match b.locals[sl]? with | some lc => isResource a lc.ty | none => false) then refuse "a resource bound to a local"
    let s ← get
    let vr := (s.variables[sl]?).bind (fun x => x)
    match vr, value with
    | some v, some x => emitF Op.store [v, x]
    | _, _ => pure ()
    match value with
    | some x => modify fun s => { s with homes := s.homes.setIfInBounds sl x }
    | none => pure ()
  | none => pure ()
  pushV 0

def blockExit (task : Task) : L Unit := do
  let args ← takeNode task.node
  let produces ← hasFlag task.node 2
  pushV (if produces then args.back?.getD 0 else 0)

def discardExit (task : Task) : L Unit := do
  let _ ← takeNode task.node
  pushV 0

/-! ### Functional update -/

def fieldSteps (entry : Nat) : L (List Nat) := do
  let mut out : List Nat := []
  let mut cur : Option Nat := some entry
  for _ in [0:64] do
    match cur with
    | some c =>
      if (← kindE c) == 17 then
        out := out ++ [c]
        cur := ← childAt c 0
      else cur := none
    | none => break
  return out

def setFieldPath (whole root : Nat) (steps : List Nat) (value : Nat) : L Nat := do
  let mut indices : List Nat := []
  let mut members : List Nat := []
  for st in steps do indices := indices ++ [lo32 (← immE st)]
  for st in steps do members := members ++ [(← deviceTy st).getD 0]
  let owners := root :: members
  let mut parts : List Nat := [whole]
  for (idx, mem) in (indices.zip members).take (steps.length - 1) do
    let cur := (parts.getLast?.getD 0)
    let p ← instruction Op.compositeExtract mem [cur, idx]
    parts := parts ++ [p]
  let triples := (indices.zip owners).zip parts
  let mut inner := value
  for ((idx, owner), part) in triples.reverse do
    inner ← instruction Op.compositeInsert owner [inner, part, idx]
  return inner

def updateExit (task : Task) : L Unit := do
  let node := task.node
  let args ← takeNode node
  let cs ← childrenE node
  let entries := cs.toList.drop 1
  let mut paths : List (List Nat) := []
  for en in entries do paths := paths ++ [← fieldSteps en]
  let shaped := paths.all fun p => !p.isEmpty
  if !shaped then refuse "a functional update along a path that is not a field path"
  let root := (← deviceTy node).getD 0
  match args[0]? with
  | some whole =>
    if shaped then
      let mut w := whole
      for (p, v) in paths.zip (args.toList.drop 1) do
        w ← setFieldPath w root p v
      pushV w
    else pushV 0
  | none => pushV 0

/-! ### Total operations (division, floats) -/

def integerTotal (node : Nat) (signed remainder : Bool) (lhs rhs : Nat) : L Nat := do
  let t := (← deviceTy node).getD 0
  let boolean ← boolTy
  let zeroC ← constant t 0
  let one ← constant t 1
  let empty ← instruction Op.iEqual boolean [rhs, zeroC]
  let fault ←
    if !signed then pure empty
    else do
      let minimum ← constant t 0x80000000
      let minusOne ← constant t 0xffffffff
      let atMin ← instruction Op.iEqual boolean [lhs, minimum]
      let atM1 ← instruction Op.iEqual boolean [rhs, minusOne]
      let overflow ← instruction Op.logicalAnd boolean [atMin, atM1]
      instruction Op.logicalOr boolean [empty, overflow]
  let safe ← instruction Op.select t [fault, one, rhs]
  let answer ←
    if signed && !remainder then instruction Op.sDiv t [lhs, safe]
    else if !signed && !remainder then instruction Op.uDiv t [lhs, safe]
    else if !signed && remainder then instruction Op.uMod t [lhs, safe]
    else do
      let q ← instruction Op.sDiv t [lhs, safe]
      let p ← instruction Op.iMul t [q, safe]
      instruction Op.iSub t [lhs, p]
  instruction Op.select t [fault, zeroC, answer]

def glslOp (node num : Nat) (args : List Nat) : L Nat := do
  let g ← glslId
  produce node Op.extInst ([g, num] ++ args)

def totalLowering (named node : Nat) (args : Array Nat) : L (Option Nat) := do
  let a0 := args[0]?.getD 0
  let a1 := args[1]?.getD 0
  match named with
  | 0 => -- abs
    let uint ← uintTy
    let magnitude ← constant uint 0x7fffffff
    let bits ← instruction Op.bitcast uint [a0]
    let cleared ← instruction Op.bitwiseAnd uint [bits, magnitude]
    return some (← produce node Op.bitcast [cleared])
  | 16 => return some (← glslOp node 14 [a0])
  | 22 => return some (← glslOp node 27 [a0])
  | 23 => return some (← glslOp node 8 [a0])
  | 25 => return some (← glslOp node 10 [a0])
  | 39 => return some (← glslOp node 28 [a0])
  | 42 | 44 =>
    let boolean ← boolTy
    let first ← instruction (if named == 44 then Op.fOrdLessThan else Op.fOrdGreaterThan) boolean [a0, a1]
    return some (← produce node Op.select [first, a0, a1])
  | 50 => return some (← glslOp node 26 [a0, a1])
  | 60 => return some (← glslOp node 13 [a0])
  | 63 => return some (← glslOp node 31 [a0])
  | 19 =>
    let id ← produce node Op.fDiv [a0, a1]
    if !(← get).contract then emitSec secAnnotations Op.decorate [id, Enum.decNoContraction]
    return some id
  | _ => return none

def totalArity (named : Nat) : Nat :=
  match named with
  | 42 | 44 | 50 | 19 => 2
  | _ => 1

def totalExit (task : Task) : L Unit := do
  let args ← takeNode task.node
  let named ← auxE task.node
  let cls ← classOf task.node
  let integer := cls == cSigned || cls == cUnsigned
  let a ← arenaOf
  let narrow := match (← tyOfE task.node) with | some t => integerWidth a t == 32 | none => false
  let integral := (named == 19 || named == 53) && integer && args.size == 2 && narrow
  if integral then
    pushV (← integerTotal task.node (cls == cSigned) (named == 53) (args[0]?.getD 0) (args[1]?.getD 0))
    return
  let lowered := [0, 16, 22, 23, 25, 39, 42, 44, 50, 60, 63, 19].contains named
  let arity := args.size == totalArity named
  if !lowered || cls != cFloat || !arity then refuse "a total operation the device does not lower"
  if named == 63 then refuseIfClaimed "sqrt"
  if named == 19 then refuseIfClaimed "÷"
  if lowered && cls == cFloat && arity then
    pushV ((← totalLowering named task.node args).getD 0)
  else pushV 0

end Spv
end NynPlugin
