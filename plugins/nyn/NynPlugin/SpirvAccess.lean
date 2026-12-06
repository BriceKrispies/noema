import NynPlugin.SpirvControl
/-!
# `NynPlugin.SpirvAccess`: resource reads and domain operations (WG-6399)

`spv_uniform.rs` (reads of a `uniform(T)` or `push(T)` block through `.value.<member>` chains),
`spv_access.rs` (whole-element reads and writes of storage), `spv_domain.rs` (`repeat`, `reduce`,
`reduce_with`, `sum` as structured loops) as Noema definitions.
-/
namespace NynPlugin
namespace Spv
open Codegen.Spirv

/-! ## Storage element access (`spv_access`) -/

def pathTo (tree : Array MemberNode) (nd : Nat) : List Nat := Id.run do
  let mut path : List Nat := []
  let mut cur := nd
  for _ in [0:tree.size] do
    if cur == 0 then break
    path := (tree[cur]?.getD default).index :: path
    cur := (tree[cur]?.getD default).parent
  return path

def leafPointer (pointer : Nat) (path : List Nat) (leaf cls : Nat) : L Nat := do
  let pt ← declare Op.typePointer 0 [cls, leaf]
  let uint ← uintTy
  let mut idx : List Nat := []
  for k in path do idx := idx ++ [← constant uint k]
  if path.isEmpty then return pointer else instruction Op.accessChain pt (pointer :: idx)

def readElement (pointer : Nat) (t : Option Nat) (cls : Nat) : L Nat := do
  let a ← arenaOf
  let tree := match t with | some x => memberTree a x | none => #[]
  let mut types : Array Nat := #[]
  for n in tree do types := types.push ((← ty n.ty).getD 0)
  let records := tree.map fun n => isComposite a n.ty
  let mut values : Array Nat := #[]
  for k in [0:tree.size] do
    if !(records[k]?.getD default) then
      let path := pathTo tree k
      let leaf ← leafPointer pointer path (types[k]?.getD default) cls
      values := values.push (← instruction Op.load (types[k]?.getD default) [leaf])
    else values := values.push 0
  for j in [0:tree.size] do
    let k := tree.size - 1 - j
    if (records[k]?.getD default) then
      let mut members : List Nat := []
      for c in [1:tree.size] do
        if (tree[c]?.getD default).parent == k then members := members ++ [(values[c]?.getD default)]
      let built ← instruction Op.compositeConstruct (types[k]?.getD default) members
      values := values.setIfInBounds k built
  return values[0]?.getD 0

def writeElement (pointer : Nat) (t : Option Nat) (cls value : Nat) : L Unit := do
  let a ← arenaOf
  let tree := match t with | some x => memberTree a x | none => #[]
  let mut types : Array Nat := #[]
  for n in tree do types := types.push ((← ty n.ty).getD 0)
  let records := tree.map fun n => isComposite a n.ty
  let mut values : Array Nat := #[value]
  for k in [1:tree.size] do
    let n := (tree[k]?.getD default)
    values := values.push (← instruction Op.compositeExtract (types[k]?.getD default) [(values[n.parent]?.getD default), n.index])
  for k in [0:tree.size] do
    if !(records[k]?.getD default) then
      let path := pathTo tree k
      let leaf ← leafPointer pointer path (types[k]?.getD default) cls
      emitF Op.store [leaf, (values[k]?.getD default)]

/-! ## Resource blocks (`spv_uniform`) -/

structure Link where
  constant : Option Nat := none
  masked : Option Nat := none
  untotal : Bool := false

def integerMax (a : Arena) (t : Nat) : Option Nat :=
  match primitiveOf a t with
  | some 1 => some 127 | some 2 => some 32767 | some 3 => some 2147483647
  | some 4 => some 9223372036854775807 | some 5 => some 18446744073709551615
  | some 6 => some 9223372036854775807 | some 7 => some 255 | some 8 => some 65535
  | some 9 => some 4294967295 | some 10 => some 18446744073709551615
  | some 11 => some 18446744073709551615 | some 12 => some 18446744073709551615
  | some 16 => some 255
  | _ => none

/-- The conversions above a literal or mask, and its leaf (`unwrapped`). -/
def unwrapped (index : Nat) : L (List Nat × Option Nat) := do
  let mut path : List Nat := [index]
  let mut cur := index
  for _ in [1:4] do
    if (← kindE cur) == 15 && (← auxE cur) == 0 then
      match (← childAt cur 0) with
      | some c => path := path ++ [c]; cur := c
      | none => break
    else break
  return (path.dropLast, path.getLast?)

def keeps (conversions : List Nat) (bound : Nat) : L Bool := do
  let a ← arenaOf
  let mut ok := true
  for c in conversions do
    let m := match (← tyOfE c) with | some t => integerMax a t | none => none
    match m with
    | some mx => if mx < bound then ok := false
    | none => ok := false
  return ok

def literalOf (at_ : Nat) : L (Option Nat) := do
  if (← kindE at_) != 2 then return none
  let v ← immE at_
  return if v ≥ 0 && v < 4294967296 then some v.toNat else none

def literalSpelled (index : Nat) : L (Option (Nat × Bool)) := do
  let (convs, leaf) ← unwrapped index
  match leaf with
  | none => return none
  | some l =>
    match (← literalOf l) with
    | some n => return some (n, ← keeps convs n)
    | none => return none

def literalIndex (index : Nat) : L (Option Nat) := do
  match (← literalSpelled index) with
  | some (n, true) => return some n
  | _ => return none

def maskSpelled (index : Nat) : L (Option (Nat × Nat × Bool)) := do
  let (convs, leaf) ← unwrapped index
  match leaf with
  | none => return none
  | some l =>
    if (← kindE l) == 14 && (← auxE l) == 5 then
      let cs ← childrenE l
      let mut masks : List Nat := []
      for c in cs do
        match (← literalIndex c) with
        | some n => masks := masks ++ [n]
        | none => pure ()
      let mut integer := true
      for c in cs do
        let k ← classOf c
        if !(k == cSigned || k == cUnsigned) then integer := false
      match masks.head? with
      | some m => if integer && cs.size == 2 then return some (l, m, ← keeps convs m) else return none
      | none => return none
    else return none

def maskedIndex (index : Nat) : L (Option (Nat × Nat)) := do
  match (← maskSpelled index) with
  | some (at_, m, true) => return some (at_, m)
  | _ => return none

def indexForm (index length : Nat) : L Link := do
  let lit := match (← literalIndex index) with | some n => if n < length then some n else none | none => none
  match lit with
  | some n => return { constant := some n }
  | none =>
    match (← maskedIndex index) with
    | some (at_, m) => if m < length then return { masked := some at_ } else return { untotal := true }
    | none => return { untotal := true }

def chainOf (node : Nat) : L (List Nat × Option Nat) := do
  let mut nodes : List Nat := [node]
  let mut cur := node
  for _ in [0:12] do
    let k ← kindE cur
    if k == 9 || k == 10 then
      match (← childAt cur 0) with
      | some c => nodes := nodes ++ [c]; cur := c
      | none => break
    else break
  let root := nodes.getLast?.filter fun _ => true
  let rk ← match root with | some r => kindE r | none => pure 0
  return (nodes, if rk != 9 && rk != 10 then root else none)

def blockAt (idx : Option Nat) : L (Option Block) := do
  match idx with
  | some i => return ((← get).resources[i]?).bind fun x => x
  | none => return none

def rootIndex (chain : List Nat) : L (Option Nat) := do
  match chain.getLast? with
  | some r => resourceIndex r
  | none => return none

/-- `links`: the judged access path, the layout node it ends on and the reason it was refused. -/
def links (chain : List Nat) : L (List Link × Option Nat × Option String) := do
  let blk ← blockAt (← rootIndex chain)
  let layout := blk.map (·.layout)
  let inward := (chain.reverse.drop 2)
  let mut out : List Link := []
  let mut at_ : Option Nat := layout.map (·.root)
  let mut refused : Option String := none
  for node in inward do
    let isIndex := (← kindE node) == 10
    let isArray := match at_, layout with | some n, some l => l.kind n == lArray | _, _ => false
    let length := match at_, layout with | some n, some l => (l.length? n).getD 0 | _, _ => 0
    let member := lo32 (← immE node)
    let idx ← childAt node 1
    let link ← if isIndex then (match idx with | some i => indexForm i length | none => pure { untotal := true }) else pure { constant := some member }
    let mismatched := isIndex != isArray
    let why : Option String :=
      match refused with
      | some r => some r
      | none => if mismatched then some "a chain that indexes a record or reads a member of an array"
                else if link.untotal then some "an index the CPU could trap on or read differently" else none
    let next := match at_, layout with
      | some n, some l => if isArray then l.element n else l.member n member
      | _, _ => none
    out := out ++ [link]
    at_ := if why.isNone then next else none
    refused := why
  return (out, at_, refused)

def accessEnter (task : Task) : L Unit := do
  let node := task.node
  let (chain, root) ← chainOf node
  let rooted ← match root with | some r => do pure ((← resourceIndex r).isSome) | none => pure false
  let isIndex := (← kindE node) == 10
  let a ← arenaOf
  let plainIndex := !rooted && isIndex
  if plainIndex then
    refuse "an array index outside a resource"
    pushV 0
  let handleBase ← do
    if isIndex then pure false
    else match (← childAt node 0) with
      | some c => pure (match (← tyOfE c) with | some t => isHandle a t | none => false)
      | none => pure false
  if handleBase then
    refuse "a handle's value"
    pushV 0
  if !rooted && !isIndex && !handleBase then enterStep task
  if rooted then
    let (judged, _, why) ← links chain
    let blocked := (← blockAt (← rootIndex chain)).isSome
    if blocked then (match why with | some w => refuse w | none => pure ())
    let masked := judged.filterMap (·.masked)
    let mut tasks : List Task := []
    for m in masked do tasks := tasks ++ [← spawn m]
    schedule (tasks ++ [{ step := 22, node := node }])

def loadLeaf (blk : Option Block) (leaf : Nat) (indices : List Nat) (member : Option Nat) : L (Option Nat) := do
  let vr := blk.map (·.var)
  let cls := match blk with | some b => b.cls | none => Enum.scUniform
  let leafTy := blk.bind fun b => b.layout.typeOf leaf
  let scalar ← match leafTy with | some t => ty t | none => pure none
  let uint ← uintTy
  match vr, scalar with
  | some v, some sc =>
    let pointer ← declare Op.typePointer 0 [cls, sc]
    let tail ← match member with | some m => do pure [← constant uint m] | none => pure []
    let address ← instruction Op.accessChain pointer ([v] ++ indices ++ tail)
    return some (← instruction Op.load sc [address])
  | _, _ => return none

def readBlock (node : Nat) (blk : Option Block) (leaf : Nat) (indices : List Nat) (single : Bool) (members : Nat) : L (Option Nat) := do
  let one ← if single then loadLeaf blk leaf indices none else pure none
  let composed ← if !single then do
      let mut loaded : List (Option Nat) := []
      for i in [0:members] do
        let m := blk.bind fun b => b.layout.member leaf i
        match m with
        | some mm => loaded := loaded ++ [← loadLeaf blk mm indices (some i)]
        | none => loaded := loaded ++ [none]
      let complete := loaded.all Option.isSome
      let words := loaded.filterMap (fun x => x)
      let t ← deviceTy node
      if !complete || t.isNone then refuse "a record read from a resource whose value type has no device representation"
      match t with
      | some tt => if complete then pure (some (← instruction Op.compositeConstruct tt words)) else pure none
      | none => pure none
    else pure none
  return match one with | some x => some x | none => composed

def uniformExit (task : Task) : L Unit := do
  let node := task.node
  let (chain, _) ← chainOf node
  let (judged, leaf, why) ← links chain
  let maskedCount := (judged.filter fun l => l.masked.isSome).length
  let evaluated ← takeV maskedCount
  let uint ← uintTy
  let mut dynamic := evaluated.toList
  let mut indices : List Nat := []
  for lk in judged do
    let c ← match lk.constant with | some i => do pure (some (← constant uint i)) | none => pure none
    match c with
    | some x => indices := indices ++ [x]
    | none =>
      match lk.masked with
      | some _ => indices := indices ++ [dynamic.headD 0]; dynamic := dynamic.drop 1
      | none => indices := indices ++ [0]
  let whole := chain.length ≤ 2
  let bi ← rootIndex chain
  let blk ← blockAt bi
  let leafKind := match leaf, blk with | some l, some b => some (b.layout.kind l) | _, _ => none
  let leafScalar := leafKind == some lScalar
  let leafVector := leafKind == some lVector || leafKind == some lMatrix
  let leafRecord := leafKind == some lRecord
  let memberCount := match leaf, blk with | some l, some b => (b.layout.count l).getD 0 | _, _ => 0
  let membersLoadable := match leaf, blk with
    | some l, some b => (List.range memberCount).all fun i =>
        match b.layout.member l i with
        | some m => let k := b.layout.kind m; k == lScalar || k == lVector || k == lMatrix
        | none => false
    | _, _ => false
  let single := leafScalar || leafVector
  let readable := single || (leafRecord && membersLoadable && !whole)
  let unread := why.isNone && !readable && blk.isSome
  if unread then refuse "a resource read that is not a scalar, a vector or a record of those"
  let value ← if readable then readBlock node blk (leaf.getD 0) indices single memberCount else pure none
  pushV (value.getD 0)

/-! ## Domain operations (`spv_domain`) -/

def shapeOfSlot (slot : Nat) : Nat :=
  if slot == 54 then 1 else if slot == 51 then 2 else if slot == 52 then 3 else if slot == 73 then 4 else 0

def ranged (shape : Nat) : Bool := shape == 2 || shape == 3 || shape == 4

def initialAt (shape : Nat) : Option Nat :=
  match shape with | 1 => some 0 | 2 => some 2 | 3 => some 3 | _ => none

def callablePosition (slot : Nat) : Option Nat :=
  if slot == 54 || slot == 51 then some 1 else if slot == 52 then some 2 else none

def domainArity (slot : Nat) : Nat :=
  if slot == 54 || slot == 51 then 3 else if slot == 52 then 4 else if slot == 73 then 1 else 0

def subjectRange (node : Nat) : L (Option Nat) := do
  match (← childAt node 0) with
  | some c => return if (← kindE c) == 25 then some c else none
  | none => return none

def domainOperands (node shape : Nat) : L (List Nat) := do
  let named ← auxE node
  let callable := callablePosition named
  let counted : Option Nat := if shape == 1 then some 2 else none
  let range ← if ranged shape then subjectRange node else pure none
  let endpoints ← match range with | some r => do pure (← childrenE r).toList | none => pure []
  let skip := if range.isSome then 1 else 0
  let kids := (← childrenE node).toList
  let rest := (kids.zipIdx.filter fun (_, at_) => at_ ≥ skip && some at_ != callable && some at_ != counted).map (·.1)
  return endpoints ++ rest

def domainEnter (task : Task) : L Unit := do
  let node := task.node
  let named ← auxE node
  let shape := shapeOfSlot named
  let refused := shape == 0
  let unranged := ranged shape && (← subjectRange node).isNone
  if refused then refuse "a domain operation the device back end does not lower"
  if !refused && unranged then refuse "a domain operation over a collection that is not a range"
  let lowered := !refused && !unranged
  if lowered then
    let ops ← domainOperands node shape
    let mut tasks : List Task := []
    for c in ops do tasks := tasks ++ [← spawn c]
    schedule (tasks ++ [{ step := 20, node := node }])
  else pushV 0

structure Walk where
  inhabited : Nat
  last : Nat
  start : Nat
  element : Nat
  signed : Bool

def rangeInclusive (range : Nat) : L Bool := do
  let a ← arenaOf
  match (← tyOfE range) with
  | some t => return (a[underlying a t]?).any fun x => x.isInclusive
  | none => return false

def asUint (v : Nat) (signed : Bool) : L Nat := do
  let uint ← uintTy
  if signed then instruction Op.bitcast uint [v] else pure v

def walkRange (range start end_ : Nat) : L (Option Walk) := do
  let a ← arenaOf
  let t := (← tyOfE range).map (underlying a)
  let isRange := match t with | some x => kindOf a x == kRange | none => false
  let elementTy := if isRange then (t.bind fun x => a[x]?).bind (·.target) else none
  let inclusive ← rangeInclusive range
  let cls ← match elementTy with | some e => classOfTy e | none => pure 0
  let signed := cls == cSigned
  let admitted := signed || cls == cUnsigned
  if !admitted then refuse "a range whose element is not i32 or u32"
  let mt ← match elementTy with | some e => (if admitted then ty e else pure none) | none => pure none
  match mt with
  | none => return none
  | some element =>
    let uint ← uintTy
    let boolean ← boolTy
    let compare := if signed then (if inclusive then Op.sLessThanEqual else Op.sLessThan)
      else (if inclusive then Op.uLessThanEqual else Op.uLessThan)
    let inhabited ← instruction compare boolean [start, end_]
    let s ← asUint start signed
    let e ← asUint end_ signed
    let spanOf ← instruction Op.iSub uint [e, s]
    let bump ← constant uint (if inclusive then 0 else 1)
    let last ← instruction Op.iSub uint [spanOf, bump]
    return some { inhabited := inhabited, last := last, start := s, element := element, signed := signed }

def laneOf (w : Walk) (counter : Nat) : L Nat := do
  let uint ← uintTy
  let offset ← instruction Op.iAdd uint [w.start, counter]
  if w.signed then instruction Op.bitcast w.element [offset] else pure offset

def literalCount (node : Nat) : L (Option Nat) := do
  let written ← childAt node 2
  match written with
  | none => return none
  | some w =>
    let mut cur := w
    for _ in [1:4] do
      if (← kindE cur) == 15 && (← auxE cur) == 0 then
        match (← childAt cur 0) with
        | some c => cur := c
        | none => break
      else break
    if (← kindE cur) != 2 then return none
    let v ← immE cur
    return if v ≥ 0 && v < 4294967296 then some v.toNat else none

def literalValue (at_ : Nat) : L (Option Int) := do
  if (← kindE at_) == 2 then return some (← immE at_)
  if (← kindE at_) == 13 && (← auxE at_) == 0 then
    match (← childAt at_ 0) with
    | some c => if (← kindE c) == 2 then return some (-(← immE c)) else return none
    | none => return none
  return none

def isIntegerNode (n : Option Nat) : L Bool := do
  match n with
  | some x => do let c ← classOf x; pure (c == cSigned || c == cUnsigned)
  | none => pure false

def withinOf (n : Nat) : L (List Nat) := do
  let k ← kindE n
  if k == 18 then
    match (← childAt n 1), (← childAt n 2) with
    | some a, some b => return [a, b]
    | _, _ => return []
  else if k == 15 && (← auxE n) == 0 && (← isIntegerNode (some n)) && (← isIntegerNode (← childAt n 0)) then
    match (← childAt n 0) with
    | some c => return [c]
    | none => return []
  else return []

def literalSpan (at_ : Nat) (element : Int × Int) : L (Option (Int × Int)) := do
  let mut leaves : List (Nat × Bool) := []
  let mut frontier : List (Nat × Bool) := [(at_, false)]
  for _ in [0:8] do
    let mut next : List (Nat × Bool) := []
    for (n, crossed) in frontier do
      let w ← withinOf n
      if w.isEmpty then leaves := leaves ++ [(n, crossed)]
      else
        let converts := (← kindE n) == 15
        for c in w do next := next ++ [(c, crossed || converts)]
    frontier := next
  let mut values : List Int := []
  let mut ok := true
  for (n, crossed) in leaves do
    let (low, high) := if crossed then ((0 : Int), (2147483647 : Int)) else element
    match (← literalValue n) with
    | some v => if v ≥ low && v ≤ high then values := values ++ [v] else ok := false
    | none => ok := false
  if !ok || !frontier.isEmpty || values.isEmpty then return none
  let mn := values.foldl (fun a b => if b < a then b else a) (values.head?.getD 0)
  let mx := values.foldl (fun a b => if b > a then b else a) (values.head?.getD 0)
  return some (mn, mx)

def sameExpression (a b : Nat) : L Bool := do
  let bd ← body
  let mut same := true
  let mut pending : List (Nat × Nat) := [(a, b)]
  for _ in [0:64] do
    match pending.getLast? with
    | none => break
    | some (p, q) =>
      pending := pending.dropLast
      let alike := match bd.exprs[p]?, bd.exprs[q]? with
        | some x, some y =>
          x.kind == y.kind && [5, 9, 2, 15, 13, 14].contains x.kind && x.aux == y.aux && x.imm == y.imm
            && x.loc == y.loc && x.name == y.name && x.ty == y.ty
        | _, _ => false
      let left := (bchildren bd p).toList
      let right := (bchildren bd q).toList
      let shaped := left.length == right.length
      pending := pending ++ left.zip right
      same := same && alike && shaped
  return same && pending.isEmpty

def rangeOfOne (range : Nat) (inclusive : Bool) : L Bool := do
  let start ← childAt range 0
  let end_ ← childAt range 1
  let extra : Int := if inclusive then 1 else 0
  let a ← arenaOf
  let elementTy := match (← tyOfE range) with
    | some t => ((a[underlying a t]?).bind (·.target))
    | none => none
  let signed ← match elementTy with | some e => do pure ((← classOfTy e) == cSigned) | none => pure false
  let element : Int × Int := if signed then (-2147483648, 2147483647) else (0, 4294967295)
  let ls ← match start with | some s => literalSpan s element | none => pure none
  let le ← match end_ with | some t => literalSpan t element | none => pure none
  let literal := match ls, le with
    | some (low, _), some (_, high) => high - low + extra ≤ 1
    | _, _ => false
  let sum ← match end_ with
    | some t => do pure (if (← kindE t) == 14 && (← auxE t) == 0 then some t else none)
    | none => pure none
  let (base, added) ← match sum with
    | some t => do pure (← childAt t 0, ← childAt t 1)
    | none => pure (none, none)
  let sameBase ← match start, base with | some s, some b => sameExpression s b | _, _ => pure false
  let addedSpan ← match added with | some ad => literalSpan ad element | none => pure none
  let offsetForm := sameBase && match addedSpan with | some (low, high) => low ≥ 0 && high + extra ≤ 1 | none => false
  return literal || offsetForm

def atMostOneLane (node shape : Nat) (count : Option Nat) (inclusive : Bool) : L Bool := do
  let repeated := shape == 1 && (match count with | some n => n ≤ 1 | none => false)
  let r ← if ranged shape then subjectRange node else pure none
  let rangedOne ← match r with | some rr => rangeOfOne rr inclusive | none => pure false
  return repeated || rangedOne

def calleeOfName (name : String) : L (Option Nat) := do
  let s ← get
  let b := (s.kernel.functions[s.cur]?.getD default)
  match b.calls.find? fun p => p.1 == name with
  | some (_, idx) => return s.ids[idx]?
  | none => return none

def stepFunction (node : Nat) : L Nat := do
  let named ← auxE node
  let name ← match callablePosition named with
    | some p => do
      match (← childAt node p) with
      | some c => pure (← ex c).name
      | none => pure none
    | none => pure none
  let callee ← match name with | some n => calleeOfName n | none => pure none
  if callee.isNone then refuse "a domain step this build cannot resolve to exactly one Nyn body"
  return callee.getD 0

/-- `call_target`: specialise the callee on handle arguments (a storage handle must be a module variable). -/
def callTarget (function : Nat) (args : List (Nat × Nat)) : L (Nat × List Nat) := do
  let s ← get
  for (v, how) in args do
    if how == 2 && !s.globals.contains v then refuse "a storage buffer handed to a function that is not one of the kernel's own"
  instanceOf function args

def domainExit (task : Task) : L Unit := do
  let node := task.node
  let named ← auxE node
  let shape := shapeOfSlot named
  let ops ← domainOperands node shape
  let values ← takeV ops.length
  let operand (i : Nat) : Nat := values[i]?.getD 0
  let range ← if ranged shape then subjectRange node else pure none
  let walked ← match range with | some r => walkRange r (operand 0) (operand 1) | none => pure none
  let accumulator ← deviceTy node
  if accumulator.isNone then refuse "a domain operation whose value has no device representation"
  let repeated ← if shape == 1 then (do pure (some (← literalCount node))) else pure none
  if repeated == some none then refuse "a repeat count that is not an integer literal"
  let zeroV ← match accumulator with
    | some t => if shape == 4 then constant t 0 else pure 0
    | none => pure 0
  let initial := match initialAt shape with | some i => operand i | none => zeroV
  let contextNode := if shape == 3 then ops[2]? else none
  let contextIsResource ← match contextNode with | some c => isResourceTyped c | none => pure false
  let contextHanding ← match contextNode with | some c => handing c | none => pure 0
  let context : Option (Nat × Nat) := if shape == 3 && !contextIsResource then some (operand 2, contextHanding) else none
  let callee ← if shape != 4 then (do pure (some (← stepFunction node))) else pure none
  let kids := (← childrenE node).toList
  let hidden := kids.length - min kids.length (domainArity named)
  let hiddenChildren := kids.drop (kids.length - hidden)
  let a ← arenaOf
  let mut environment : List (Nat × Nat) := []
  for (v, c) in (values.toList.drop (values.size - min hidden values.size)).zip hiddenChildren do
    let isRes := match (← tyOfE c) with | some t => isResource a t | none => false
    if !isRes then environment := environment ++ [(v, ← handing c)]
  let plan ← match repeated with
    | some (some n) => do
      let uint ← uintTy
      let boolean ← boolTy
      let inhabited ← declare (if n != 0 then Op.constantTrue else Op.constantFalse) 1 [boolean]
      let last ← constant uint ((n + 4294967295) % 4294967296)
      pure (some (inhabited, last))
    | _ => pure (walked.map fun w => (w.inhabited, w.last))
  let closed ← match range with | some r => rangeInclusive r | none => pure false
  let once ← atMostOneLane node shape (match repeated with | some x => x | none => none) closed
  match plan, accumulator with
  | some (inhabited, last), some tt =>
    let counted : Counted := { inhabited := inhabited, last := last, initial := initial, accumulator := tt }
    let body_ (counter acc : Nat) : L Nat := do
      let at_ ← match walked with | some w => do pure (some (← laneOf w counter)) | none => pure none
      let arguments : List (Nat × Nat) :=
        (match context with | some c => [c] | none => []) ++ [(acc, 0)]
          ++ (match at_ with | some v => [(v, 0)] | none => []) ++ environment
      match callee with
      | some f =>
        let (target, passed) ← callTarget f arguments
        instruction Op.functionCall tt (target :: passed)
      | none => instruction Op.iAdd tt [acc, at_.getD 0]
    let answer ← if once then atMostOnce counted body_ else countedLoop counted body_
    pushV answer
  | _, _ => pushV 0

end Spv
end NynPlugin
