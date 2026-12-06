import NynPlugin.SpirvEmit
/-!
# `NynPlugin.SpirvControl`: structured control flow (WG-6399)

`spv_control.rs` as Noema definitions: the loop and guard shapes domain and device operations use, the
selection and loop frames of `if`, `&&`/`||`, `match`, `loop` and `recur`, and the uniformity judgements
(`uniform_loop`, `uniform_condition`) that decide whether a body is reached under data-dependent control.
-/
namespace NynPlugin
namespace Spv
open Codegen.Spirv

def lastFrame : L Frame := do return (← get).frames.back?.getD default

def updateLast (f : Frame → Frame) : L Unit :=
  modify fun s => match s.frames.back? with
    | some fr => { s with frames := s.frames.pop.push (f fr) }
    | none => s

def pushFrame (fr : Frame) : L Unit := modify fun s => { s with frames := s.frames.push fr }

def closeFrame : L Frame := do
  let s ← get
  match s.frames.back? with
  | some fr => set { s with frames := s.frames.pop }; return fr
  | none => return default

def curBlock : L Nat := do return (← get).block

def setTerminated (b : Bool) : L Unit := modify fun s => { s with terminated := b }

/-! ## Loop shapes -/

structure Counted where
  inhabited : Nat
  last : Nat
  initial : Nat
  accumulator : Nat

def countedLoop (plan : Counted) (body : Nat → Nat → L Nat) : L Nat := do
  let uint ← uintTy
  let boolean ← boolTy
  let zeroC ← constant uint 0
  let one ← constant uint 1
  let pre ← curBlock
  let header ← newId
  let entry ← newId
  let latch ← newId
  let merge ← newId
  let counter ← newId
  let active ← newId
  let acc ← newId
  let carried ← newId
  let nextActive ← newId
  let nextCounter ← newId
  emitF Op.branch [header]
  label header
  emitF Op.phi [uint, counter, zeroC, pre, nextCounter, latch]
  emitF Op.phi [boolean, active, plan.inhabited, pre, nextActive, latch]
  emitF Op.phi [plan.accumulator, acc, plan.initial, pre, carried, latch]
  emitF Op.loopMerge [merge, latch, 0]
  emitF Op.branchConditional [active, entry, merge]
  label entry
  let stepped ← body counter acc
  emitF Op.branch [latch]
  label latch
  emitF Op.copyObject [plan.accumulator, carried, stepped]
  emitF Op.iNotEqual [boolean, nextActive, counter, plan.last]
  emitF Op.iAdd [uint, nextCounter, counter, one]
  emitF Op.branch [header]
  label merge
  return acc

def atMostOnce (plan : Counted) (body : Nat → Nat → L Nat) : L Nat := do
  let uint ← uintTy
  let first ← constant uint 0
  let pre ← curBlock
  let entry ← newId
  let merge ← newId
  let acc ← newId
  emitF Op.selectionMerge [merge, 0]
  emitF Op.branchConditional [plan.inhabited, entry, merge]
  label entry
  let stepped ← body first plan.initial
  let ran ← curBlock
  emitF Op.branch [merge]
  label merge
  emitF Op.phi [plan.accumulator, acc, plan.initial, pre, stepped, ran]
  return acc

def guarded (condition : Nat) (t : Option Nat) (fallback : Nat) (body : L Nat) : L Nat := do
  let entry ← curBlock
  let then_ ← newId
  let merge ← newId
  emitF Op.selectionMerge [merge, 0]
  emitF Op.branchConditional [condition, then_, merge]
  label then_
  let value ← body
  let ended ← curBlock
  emitF Op.branch [merge]
  label merge
  match t with
  | some tt => instruction Op.phi tt [value, ended, fallback, entry]
  | none => return 0

def discardWhen (condition : Nat) : L Unit := do
  let kill ← newId
  let merge ← newId
  emitF Op.selectionMerge [merge, 0]
  emitF Op.branchConditional [condition, kill, merge]
  label kill
  emitF Op.kill []
  label merge

structure Marched where
  initial : Nat
  count : Nat
  accumulator : Nat

def marchedLoop (plan : Marched) (step : Nat → L Nat) (active : Nat → L Nat) : L Nat := do
  let uint ← uintTy
  let boolean ← boolTy
  let zeroC ← constant uint 0
  let one ← constant uint 1
  let pre ← curBlock
  let header ← newId
  let entry ← newId
  let latch ← newId
  let merge ← newId
  let counter ← newId
  let acc ← newId
  let carried ← newId
  let nextCounter ← newId
  emitF Op.branch [header]
  label header
  emitF Op.phi [uint, counter, zeroC, pre, nextCounter, latch]
  emitF Op.phi [plan.accumulator, acc, plan.initial, pre, carried, latch]
  let within ← instruction Op.uLessThan boolean [counter, plan.count]
  let open_ ← active acc
  let go ← instruction Op.logicalAnd boolean [within, open_]
  emitF Op.loopMerge [merge, latch, 0]
  emitF Op.branchConditional [go, entry, merge]
  label entry
  let stepped ← step acc
  emitF Op.branch [latch]
  label latch
  emitF Op.copyObject [plan.accumulator, carried, stepped]
  emitF Op.iAdd [uint, nextCounter, counter, one]
  emitF Op.branch [header]
  label merge
  return acc

/-! ## Uniformity -/

def bchildren (b : KBody) (i : Nat) : Array Nat :=
  match b.exprs[i]? with
  | some e => b.children.extract e.cstart (e.cstart + e.ccount)
  | none => #[]

def bkind (b : KBody) (i : Nat) : Nat := match b.exprs[i]? with | some e => e.kind | none => 0

def blocalOf (b : KBody) (i : Nat) : Option Nat := (b.exprs[i]?).bind (·.loc)

def uniformWithin (b : KBody) (vars : List Nat) : Nat → Nat → Nat → Bool
  | 0, _, _ => false
  | fuel + 1, id, depth =>
    let kind := bkind b id
    let leaf := kind == 2 || kind == 4
    let local_ := if kind == 5 then blocalOf b id else none
    let isVar := match local_ with | some l => vars.contains l | none => false
    let bound := depth > 0 && match local_ with
      | some l =>
        let fixed := match b.locals[l]? with | some lc => lc.flags % 2 == 0 | none => false
        let declared := (List.range b.exprs.size).filter fun h => bkind b h == 22 && blocalOf b h == some l
        let init := match declared with
          | [d] => (bchildren b d)[0]?
          | _ => none
        fixed && (match init with | some i => uniformWithin b vars fuel i (depth - 1) | none => false)
      | none => false
    let operator := kind == 14 || kind == 13 || kind == 15 || kind == 20 || kind == 18
    leaf || isVar || bound || (operator && (bchildren b id).toList.all fun c => uniformWithin b vars fuel c depth)

def uniformExpr (b : KBody) (id : Nat) (vars : List Nat) : Bool := uniformWithin b vars 4096 id b.exprs.size

def uniformLoop (b : KBody) (node : Nat) (outer : List Nat) : Option (List Nat) := Id.run do
  let parts := (bchildren b node).toList
  let lets := parts.filter fun p => bkind b p == 22
  let locals := lets.filterMap fun l => blocalOf b l
  let inits := lets.all fun l => (bchildren b l).toList.all fun c => uniformExpr b c outer
  let known := outer ++ locals
  let mut pending := parts.filter fun p => !lets.contains p
  let mut steps := true
  for _ in [0:b.exprs.size + 1] do
    match pending.getLast? with
    | none => break
    | some a =>
      pending := pending.dropLast
      if bkind b a == 31 then
        steps := steps && (bchildren b a).toList.all fun c => uniformExpr b c known
      if bkind b a != 30 then pending := pending ++ (bchildren b a).toList
  return if inits && steps then some locals else none

def uniformCondition (b : KBody) (node : Nat) (vars : List Nat) : Bool :=
  !vars.isEmpty && match (bchildren b node)[0]? with | some c => uniformExpr b c vars | none => false

def underControl : L Bool := do return (← get).frames.any fun f => !f.uniform

def outerUniformVars : L (List Nat) := do
  return (← get).frames.toList.map (fun f => f.uniformVars.toList) |>.flatten

/-! ## Selection steps -/

def valueType (node : Nat) : L (Option Nat) := do
  match (← tyOfE node) with
  | none => return none
  | some t =>
    let a ← arenaOf
    let code := primitiveOf a t
    let nothing := code == some pVoid || code == some pNever
    let made ← ty t
    let made := if nothing then none else made
    if made.isNone && !nothing then refuse "a value whose type has no device representation"
    return made

def spawnChild (node pos : Nat) : L (List Task) := do
  match (← childAt node pos) with
  | some c => return [← spawn c]
  | none => return []

def armEnds (merge value : Nat) : L (Option (Nat × Nat)) := do
  let live := !(← get).terminated
  let from_ ← curBlock
  if live then emitF Op.branch [merge]
  return if live then some (value, from_) else none

def mergedFrame (fr : Frame) : L Nat := do
  label fr.merge
  let reached := fr.direct || !fr.preds.isEmpty
  if !reached then
    emitF Op.unreachable []
    setTerminated true
  let flat := fr.preds.toList.map (fun p => [p.1, p.2]) |>.flatten
  match fr.ty with
  | some tt => if !fr.preds.isEmpty && !fr.direct then instruction Op.phi tt flat else return 0
  | none => return 0

def ifEnter (task : Task) : L Unit := do
  schedule ((← spawnChild task.node 0) ++ [{ step := 27, node := task.node }])

def ifBranch (task : Task) : L Unit := do
  let condition ← popV
  let alternative ← hasFlag task.node 3
  let vt ← valueType task.node
  let t := if alternative then vt else none
  let then_ ← newId
  let merge ← newId
  let other ← if alternative then newId else pure merge
  emitF Op.selectionMerge [merge, 0]
  emitF Op.branchConditional [condition, then_, other]
  let vars ← outerUniformVars
  let b ← body
  let uniform := uniformCondition b task.node vars
  pushFrame { merge := merge, ty := t, direct := !alternative, labels := #[other], uniform := uniform }
  label then_
  let kids ← spawnChild task.node 1
  schedule (kids ++ [{ step := if alternative then 28 else 29, node := task.node }])

def ifThen (task : Task) : L Unit := do
  let value ← popV
  let fr ← lastFrame
  let other := fr.labels[0]?.getD 0
  let passed ← armEnds fr.merge value
  updateLast fun f => { f with preds := match passed with | some p => f.preds.push p | none => f.preds }
  label other
  let kids ← spawnChild task.node 2
  schedule (kids ++ [{ step := 29, node := task.node }])

def ifElse (task : Task) : L Unit := do
  let value ← popV
  let fr ← lastFrame
  let alternative ← hasFlag task.node 3
  let passed ← armEnds fr.merge value
  if alternative then
    updateLast fun f => { f with preds := match passed with | some p => f.preds.push p | none => f.preds }
  let closed ← closeFrame
  pushV (← mergedFrame closed)

def shortEnter (task : Task) : L Unit := do
  schedule ((← spawnChild task.node 0) ++ [{ step := 31, node := task.node }])

def shortBranch (task : Task) : L Unit := do
  let left ← popV
  let conjunction := (← auxE task.node) == 0
  let boolean ← boolTy
  let rhs ← newId
  let merge ← newId
  let entry ← curBlock
  let (whenTrue, whenFalse) := if conjunction then (rhs, merge) else (merge, rhs)
  emitF Op.selectionMerge [merge, 0]
  emitF Op.branchConditional [left, whenTrue, whenFalse]
  pushFrame { merge := merge, ty := some boolean, preds := #[(left, entry)] }
  label rhs
  let kids ← spawnChild task.node 1
  schedule (kids ++ [{ step := 32, node := task.node }])

def shortEnd (_ : Task) : L Unit := do
  let value ← popV
  let fr ← lastFrame
  let passed ← armEnds fr.merge value
  updateLast fun f => { f with preds := match passed with | some p => f.preds.push p | none => f.preds }
  let closed ← closeFrame
  pushV (← mergedFrame closed)

def matchEnter (task : Task) : L Unit := do
  schedule ((← spawnChild task.node 0) ++ [{ step := 34, node := task.node }])

def matchBranch (task : Task) : L Unit := do
  let subject ← popV
  let scrutinee ← childAt task.node 0
  let cls ← match scrutinee with | some s => classOf s | none => pure cOther
  let a ← arenaOf
  let code ← match scrutinee with
    | some s => do pure (match (← tyOfE s) with | some t => primitiveOf a t | none => none)
    | none => pure none
  let wide := code == some pI64 || code == some pU64
  let selectable := (cls == cMask || cls == cSigned || cls == cUnsigned) && !wide
  if !selectable then refuse "a match on a value that is not a mask, an i32 or a u32"
  let uint ← uintTy
  let selector ← if cls == cMask then do
      let zeroC ← constant uint 0
      let one ← constant uint 1
      instruction Op.select uint [subject, one, zeroC]
    else pure subject
  let arms := (← childrenE task.node).toList.drop 1
  let mut bound := false
  for arm in arms do
    if (← childrenE arm).size > 1 then bound := true
  if bound then refuse "a match arm that binds a payload"
  let mut labels : List Nat := []
  for _ in arms do labels := labels ++ [← newId]
  let merge ← newId
  let vt ← valueType task.node
  let mut keyed : List (Nat × Nat) := []
  for (arm, lb) in arms.zip labels do
    if (← auxE arm) == 1 then keyed := keyed ++ [(lo32 (← immE arm), lb)]
  let unique := (keyed.zipIdx.filter (fun ((key, _), at_) => keyed.findIdx? (fun p => p.1 == key) == some at_)).map (·.1)
  let mut wildcard : Option Nat := none
  for (arm, lb) in arms.zip labels do
    if wildcard.isNone && (← auxE arm) == 0 then wildcard := some lb
  let default := match wildcard with | some w => w | none => labels.getLast?.getD merge
  let cases := unique.map (fun (k, l) => [k, l]) |>.flatten
  emitF Op.selectionMerge [merge, 0]
  emitF Op.switchOp ([selector, default] ++ cases)
  let mut bodies : List Nat := []
  for arm in arms do
    match (← childrenE arm).back? with
    | some b => bodies := bodies ++ [b]
    | none => pure ()
  pushFrame { merge := merge, ty := vt, direct := bodies.isEmpty, labels := labels.toArray, bodies := bodies.toArray }
  match bodies.head?, labels.head? with
  | some b, some lb =>
    label lb
    schedule [← spawn b, { step := 35, node := task.node }]
  | _, _ =>
    let closed ← closeFrame
    pushV (← mergedFrame closed)

def matchArm (task : Task) : L Unit := do
  let value ← popV
  let fr ← lastFrame
  let passed ← armEnds fr.merge value
  let next := fr.next + 1
  let upcoming := match fr.bodies[next]?, fr.labels[next]? with
    | some b, some l => some (b, l)
    | _, _ => none
  updateLast fun f => { f with preds := match passed with | some p => f.preds.push p | none => f.preds, next := next }
  match upcoming with
  | some (b, l) =>
    label l
    schedule [← spawn b, { step := 35, node := task.node }]
  | none =>
    let closed ← closeFrame
    pushV (← mergedFrame closed)

def loopVariables (node : Nat) : L (List Nat) := do
  let mut out : List Nat := []
  for p in (← childrenE node) do
    if (← kindE p) == 22 then out := out ++ [p]
  return out

def recurs (node : Nat) : L Bool := do
  let mut pending : List Nat := []
  for p in (← childrenE node) do
    if (← kindE p) != 22 then pending := pending ++ [p]
  let mut found := false
  for _ in [0:(← bodyLen) + 1] do
    match pending.getLast? with
    | none => break
    | some a =>
      pending := pending.dropLast
      let k ← kindE a
      if k == 31 then found := true
      if k != 30 then pending := pending ++ (← childrenE a).toList
  return found

def loopEnter (task : Task) : L Unit := do
  let vars ← loopVariables task.node
  let mut tasks : List Task := []
  for v in vars do tasks := tasks ++ [← spawn v]
  schedule (tasks ++ [{ step := 37, node := task.node }])

def loopHead (task : Task) : L Unit := do
  let node := task.node
  let variables ← loopVariables node
  modify fun s => { s with values := s.values.extract 0 (s.values.size - min variables.length s.values.size) }
  let lastChild := (← childrenE node).back?
  let body_ ← match lastChild with
    | some c => do pure (if (← kindE c) != 22 then some c else none)
    | none => pure none
  let mut locals : List Nat := []
  for v in variables do
    match (← localOf v) with
    | some l => locals := locals ++ [l]
    | none => pure ()
  let b ← body
  let mutable := locals.any fun l => match b.locals[l]? with | some lc => lc.flags % 2 == 1 | none => false
  if mutable then refuse "a mutable loop variable"
  let s ← get
  let initials := locals.map fun l => s.homes[l]?.getD 0
  let repeats ← recurs node
  if !repeats then
    match body_ with
    | some bd => schedule [← spawn bd]
    | none => pure ()
  else
    let vt ← valueType node
    let pre ← curBlock
    let header ← newId
    let entry ← newId
    let latch ← newId
    let merge ← newId
    let mut types : List Nat := []
    for l in locals do
      let declared := (b.locals[l]?).map (·.ty)
      match declared with
      | some dt => types := types ++ [(← ty dt).getD 0]
      | none => types := types ++ [0]
    let mut carried : List (Nat × Nat) := []
    for t in types do carried := carried ++ [(← newId, t)]
    let mut current : List Nat := []
    for _ in types do current := current ++ [← newId]
    emitF Op.branch [header]
    label header
    for (((now, t), initial), (next, _)) in ((current.zip types).zip initials).zip carried do
      emitF Op.phi [t, now, initial, pre, next, latch]
    emitF Op.loopMerge [merge, latch, 0]
    emitF Op.branch [entry]
    label entry
    for (l, now) in locals.zip current do
      modify fun s => { s with homes := s.homes.setIfInBounds l now }
    let outer ← outerUniformVars
    let counted := uniformLoop b node outer
    pushFrame { isLoop := true, merge := merge, ty := vt, latch := latch, header := header,
                variables := carried.toArray, uniform := counted.isSome, uniformVars := (counted.getD []).toArray }
    let kids ← match body_ with | some bd => do pure [← spawn bd] | none => pure []
    schedule (kids ++ [{ step := 38, node := node }])

def loopEnd (_ : Task) : L Unit := do
  let value ← popV
  let fr ← lastFrame
  let passed ← armEnds fr.merge value
  updateLast fun f => { f with preds := match passed with | some p => f.preds.push p | none => f.preds }
  let frame ← closeFrame
  if frame.recurs.isEmpty then refuse "a recur the walk did not reach"
  label frame.latch
  let mut at_ := 0
  for (next, t) in frame.variables do
    let joined := frame.recurs.toList.map (fun (vals, blk) => [vals[at_]?.getD 0, blk]) |>.flatten
    emitF Op.phi ([t, next] ++ joined)
    at_ := at_ + 1
  emitF Op.branch [frame.header]
  pushV (← mergedFrame frame)

def recurEnter (task : Task) : L Unit := do
  let mut tasks : List Task := []
  for p in (← childrenE task.node) do tasks := tasks ++ [← spawn p]
  schedule (tasks ++ [{ step := 40, node := task.node }])

def recurExit (task : Task) : L Unit := do
  let count := (← childrenE task.node).size
  let values ← takeV count
  let block ← curBlock
  let s ← get
  let owner := (List.range s.frames.size).reverse.find? fun i => (s.frames[i]?.getD default).isLoop
  if owner.isNone then refuse "a recur outside a loop that repeats"
  let latch := match owner with | some i => (s.frames[i]?.getD default).latch | none => 0
  match owner with
  | some i => modify fun s => { s with frames := s.frames.modify i fun f => { f with recurs := f.recurs.push (values, block) } }
  | none => pure ()
  emitF Op.branch [latch]
  setTerminated true
  pushV 0

end Spv
end NynPlugin
