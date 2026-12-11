import GhidraPlugin.TranslateBase
import Noema.Core.Machine
/-!
# Control-flow operations of the P-code translation (WG-6658)

The `flow` rule family of the dialect `ghidra-pcode` (`RETURN`, `BRANCH`, `CBRANCH`, `CALL`,
`BRANCHIND`, `CALLIND`, `CALLOTHER`), moved here from `Translate.lean`. Each handler runs the
operation and continues through the `lower` the dispatch in `Translate.lean` supplies (the
translation of the instruction's operations from an index, in an environment), so the handlers hold
the whole operations and the dispatch only matches the operation shape and supplies `lower`. The
shared jump targets (`jumpTo`, `fallthrough`) stay with the shared state in
`GhidraPlugin.TranslateBase`.

A switch-table `BRANCHIND` (WG-6660) is recognised here from meaning only: `switchDispatch` scans a
function's instructions in order tracking abstract register values (a constant, a scaled index, a table
pointer, a loaded table entry, an extended entry and a switch target), and `translateFn` puts the targets
it enumerates from the carried `GPX2` section bytes into `Ctx.switchTargets`. The scan is over the
function's instruction list, not its control-flow graph, so it is the pattern in that list that counts;
the dispatch itself compares the runtime target value, so it lands exactly on an enumerated target or
fails with `dynamic-branch-target` and never on a guessed one.
-/
namespace GhidraPlugin.Translate.Flow

open Noema GhidraPlugin.Export

/-- The target of a p-code relative branch inside the instruction: the signed operation offset. -/
def relTarget (i : Nat) (t : Vn) : Int :=
  (i : Int) + (if t.off ≥ 2 ^ (8 * t.size - 1) then (t.off : Int) - 2 ^ (8 * t.size) else t.off)

/-- A `RETURN`: the result is the state. -/
def returnOp (env : Env) : R Tr := do
  .ok (← stateVar env, [], ["flow"])

/-- A `BRANCH` to varnode `t` at operation index `i`. -/
def branchOp (ctx : Ctx) (env : Env) (i : Nat) (t : Vn) (lower : Nat → Env → R Tr) : R Tr := do
  if t.space == .ram then do
    let (e, cs, rs) ← jumpTo ctx env t.off
    .ok (e, cs, "flow" :: rs)
  else if t.space == .const then do
    let target := relTarget i t
    if target ≤ (i : Int) then .error "intra-instruction-backward-branch"
    else lower target.toNat env
  else .error "branch-target-space"

/-- A `CBRANCH` to varnode `t` on condition varnode `c` at operation index `i`. -/
def cbranchOp (ctx : Ctx) (env : Env) (i : Nat) (t c : Vn) (lower : Nat → Env → R Tr) : R Tr := do
  let cond ← readVn env c
  let (thenE, c1, _) ←
    if t.space == .ram then jumpTo ctx env t.off
    else if t.space == .const then do
      let target := relTarget i t
      if target ≤ (i : Int) then throw "intra-instruction-backward-branch"
      let (e, cs, _) ← lower target.toNat env
      pure (e, cs, [])
    else throw "branch-target-space"
  let (elseE, c2, r2) ← lower (i + 1) env
  let w ← wOf c.size
  .ok (.ite (cmp .ne w cond (lit w 0)) thenE elseE, c1 ++ c2, "flow" :: r2)

/-- A `CALL` to varnode `t` at operation index `i`. -/
def callOp (ctx : Ctx) (env : Env) (i : Nat) (t : Vn) (lower : Nat → Env → R Tr) : R Tr := do
  if t.space != .ram then .error "call-target-space"
  else do
    let s ← stateVar env
    let (rest, cs, rs) ← lower (i + 1) ("S" :: env)
    if ctx.callable.contains t.off then
      .ok (.letE (.app (.ref (fnId t.off) []) s) rest, t.off :: cs, "flow" :: rs)
    else
      .ok (.letE (effectCall s (lit .u64 t.off)) rest, cs, "flow" :: ("effect:" ++ hex t.off) :: rs)

/-- An abstract value tracked by the switch scan (WG-6660): enough of a register's or temporary's meaning to
recognise a jump-table dispatch and nothing else. `cst` a known constant, `mult` an index times a scale,
`tablePtr` a pointer `base + index * scale`, `rawEntry` a table entry as loaded (its extension not yet applied),
`entryRel` the sign- or zero-extended entry, and `sw` a switch target `addbase + extended entry`. -/
inductive Abs where
  | cst (v : Nat)
  | mult (scale : Nat)
  | tablePtr (base scale : Nat)
  | rawEntry (base esz : Nat)
  | entryRel (base esz : Nat) (signed : Bool)
  | sw (tbase esz : Nat) (signed : Bool) (addbase : Nat)
  deriving BEq

/-- The abstract values of one kind of varnode in the scan: register abstracts persist across the function's
instructions, `uniq` abstracts are cleared at each instruction (a temporary is instruction-local), and a
`BRANCHIND` record is kept per site. -/
structure ScanSt where
  regs : List (Vn × Abs)
  uniqs : List (Vn × Abs)
  records : List (Nat × Vn × Option Abs)

/-- Whether an abstract value is a plain constant (the only kind a `STORE` leaves in the scan). -/
def Abs.isConst : Abs → Bool
  | .cst _ => true
  | _ => false

/-- The abstract value of a varnode under the scan's lists, a constant varnode being its own value. -/
def getAbs (regs uniqs : List (Vn × Abs)) (v : Vn) : Option Abs :=
  match v.space with
  | .const => some (.cst v.off)
  | .reg => (regs.find? (fun p => p.1 == v)).map Prod.snd
  | .uniq => (uniqs.find? (fun p => p.1 == v)).map Prod.snd
  | _ => none

/-- The list with every entry overlapping `v` (in byte range) dropped: a write to `v` leaves no abstract value
for a register or temporary it partly overwrites. -/
def dropOverlap (l : List (Vn × Abs)) (v : Vn) : List (Vn × Abs) :=
  l.filter (fun p => !(p.1.off < v.off + v.size && v.off < p.1.off + p.1.size))

/-- The abstract value an operation's output has under the scan, by the modelled shapes only: a `COPY` of a
tracked value, `INT_MULT` by a constant scale, `INT_ADD` of a constant base with a scaled index (a table
pointer) or of an extended entry with a constant addend (a switch target), `LOAD` from a table pointer at the
entry's own size, and `INT_SEXT`/`INT_ZEXT` of a loaded entry. Every other operation models to `none`. -/
def modelledAbs (regs uniqs : List (Vn × Abs)) (op : Op) : Option Abs :=
  match op.name with
  | "COPY" =>
    match op.ins[0]? with
    | some v => getAbs regs uniqs v
    | none => none
  | "INT_MULT" =>
    match op.ins[0]?, op.ins[1]?, op.ins[2]? with
    | some a, some b, none =>
      if b.space == .const then some (.mult b.off)
      else if a.space == .const then some (.mult a.off)
      else none
    | _, _, _ => none
  | "INT_ADD" =>
    match op.ins[0]?, op.ins[1]?, op.ins[2]? with
    | some a, some b, none =>
      match getAbs regs uniqs a, getAbs regs uniqs b with
      | some (.cst v), some (.mult s) => some (.tablePtr v s)
      | some (.mult s), some (.cst v) => some (.tablePtr v s)
      | some (.entryRel tb es sgn), some (.cst v) => some (.sw tb es sgn v)
      | some (.cst v), some (.entryRel tb es sgn) => some (.sw tb es sgn v)
      | _, _ => none
    | _, _, _ => none
  | "LOAD" =>
    match op.out, op.ins[1]?, op.ins[2]? with
    | some o, some p, none =>
      match getAbs regs uniqs p with
      | some (.tablePtr base scale) =>
        if scale == o.size then some (.rawEntry base o.size) else none
      | _ => none
    | _, _, _ => none
  | "INT_SEXT" =>
    match op.ins[0]? with
    | some v =>
      match getAbs regs uniqs v with
      | some (.rawEntry base es) => some (.entryRel base es true)
      | _ => none
    | none => none
  | "INT_ZEXT" =>
    match op.ins[0]? with
    | some v =>
      match getAbs regs uniqs v with
      | some (.rawEntry base es) => some (.entryRel base es false)
      | _ => none
    | none => none
  | _ => none

/-- One operation under the scan: a `BRANCHIND` records its target's abstract value; any other operation writes
its output's modelled abstract value (or none, dropping every overlapping entry). A `STORE` additionally drops
every non-constant abstract value, since a store may rewrite the table bytes a not-yet-consumed pointer or entry
refers to; a call's own register writes are the writes its instruction's operations make, which the scan does
process. -/
def stepOp (addr : Nat) (st : ScanSt) (op : Op) : ScanSt :=
  if op.name == "BRANCHIND" then
    match op.ins[0]? with
    | some t => { st with records := (addr, t, getAbs st.regs st.uniqs t) :: st.records }
    | none => st
  else
    let na := modelledAbs st.regs st.uniqs op
    let st1 : ScanSt := match op.out with
      | some o =>
        match o.space with
        | .reg =>
          let regs' := dropOverlap st.regs o
          { st with regs := match na with | some a => (o, a) :: regs' | none => regs' }
        | .uniq =>
          let uniqs' := dropOverlap st.uniqs o
          { st with uniqs := match na with | some a => (o, a) :: uniqs' | none => uniqs' }
        | _ => st
      | none => st
    if op.name == "STORE" then
      { st1 with
        regs := st1.regs.filter (fun p => p.2.isConst),
        uniqs := st1.uniqs.filter (fun p => p.2.isConst) }
    else st1

/-- The scan of a function: its `BRANCHIND` sites in instruction order, each with the abstract value of its
target varnode at that point. Register abstracts start empty and persist across instructions in list order;
`uniq` abstracts are cleared at each instruction. -/
def scanSwitch (f : Func) : List (Nat × Vn × Option Abs) :=
  let stepInsn (st : ScanSt) (insn : Insn) : ScanSt :=
    let st0 : ScanSt := { st with uniqs := [] }
    insn.ops.toList.foldl (stepOp insn.addr) st0
  (f.insns.toList.foldl stepInsn { regs := [], uniqs := [], records := [] }).records.reverse

/-- The target of one table entry: `addbase` plus the entry sign- or zero-extended from `esz` bytes, modulo
`2 ^ 64` as a 64-bit register holds it. -/
def entryTarget (addbase : Nat) (signed : Bool) (esz v : Nat) : Nat :=
  if signed && esz > 0 && 2 ^ (8 * esz - 1) ≤ v then
    (addbase + 2 ^ 64 - (2 ^ (8 * esz) - v)) % 2 ^ 64
  else
    (addbase + v) % 2 ^ 64

/-- The sequential prefix of a switch table's targets: entries from index `i` while the entry's bytes are
carried (a `GPX1` document carries none, so the prefix is empty), the computed target is an instruction of this
function, and the entry fuel lasts. The fuel bounds the read at the total carried entry bytes, so the recursion
is structural; enumeration stops at the first entry that fails any of the three. -/
def enumGo (ctx : Ctx) (tbase esz addbase : Nat) (signed : Bool) : Nat → Nat → List Nat
  | 0, _ => []
  | fuel + 1, i =>
    match ctx.entryAt (tbase + i * esz) esz with
    | none => []
    | some v =>
      let tgt := entryTarget addbase signed esz v
      if ctx.insns.contains tgt then tgt :: enumGo ctx tbase esz addbase signed fuel (i + 1)
      else []

/-- The enumeration fuel for entry size `esz`: every carried byte could be one entry's, and no more. -/
def enumFuel (ctx : Ctx) (esz : Nat) : Nat :=
  (ctx.sectionBytes.foldl (fun a b => a + b.length / 2) 0) / max esz 1

/-- The switch dispatches of a function (WG-6660): for the first `BRANCHIND` of each instruction whose target
register (size 8) scanned as a switch target, the enumerated prefix of its table (see `enumGo`), kept only when
that prefix is non-empty. Computed by `translateFn`, which carries the result into each instruction's
`Ctx.switchTargets`; this module holds the recognition because the abstract scan is a property of the function's
whole instruction list, which the per-instruction lowering in `Translate.lean` does not otherwise see. -/
def switchDispatch (ctx : Ctx) (f : Func) : List (Nat × List Nat) := Id.run do
  let mut out : List (Nat × List Nat) := []
  let mut seen : List Nat := []
  for (addr, t, abs) in scanSwitch f do
    if seen.contains addr then pure ()
    else
      seen := addr :: seen
      match abs with
      | some (.sw tb esz sgn addb) =>
        if t.space == .reg && t.size == 8 && 0 < esz && esz ≤ 8 then
          let tgts := enumGo ctx tb esz addb sgn (enumFuel ctx esz) 0
          if tgts.isEmpty then pure () else out := out ++ [(addr, tgts)]
        else pure ()
      | _ => pure ()
  return out

/-- The finite dispatch over enumerated switch targets: the first target equal to the runtime target value
continues at that target's instruction definition with the state; no match is the structured failure
`dynamic-branch-target`. The value is compared, never used as an index, so a match lands exactly where the
native branch lands for that value. -/
def dispatchExpr (s tv : Expr) : List Nat → Expr
  | [] => .fail .bytes "dynamic-branch-target"
  | a :: rest =>
    .ite (cmp .ne .u64 tv (lit .u64 a)) (dispatchExpr s tv rest) (.app (.ref (insnId a) []) s)

/-- A `BRANCHIND` (WG-6587, WG-6660): a constant target varnode is a direct branch to that address, translated
exactly as a ram `BRANCH` to it (`jumpTo`: an instruction of this function, a callable entry, an effect for an
untranslated entry, else the refusal `branch-out-of-function:<target>`). A size-8 register target carrying an
enumerated switch dispatch (`Ctx.switchTargets`, from `switchDispatch`) is the finite dispatch
`dispatchExpr` over those targets, under the `flow` rule. Every other target shape (a register, a temporary, a
ram slot whose contents are the target, a directly loaded absolute entry with no extension and addend, and any
switch whose enumerated prefix is empty) is refused as `indirect-jump`, as before. On `GPX1` input the dispatch list is
always empty, so the refusal is exactly as before. -/
def branchIndOp (ctx : Ctx) (env : Env) (t : Vn) : R Tr :=
  if t.space == .const then do
    let (e, cs, rs) ← jumpTo ctx env t.off
    .ok (e, cs, "flow" :: rs)
  else if t.size == 8 && !ctx.switchTargets.isEmpty then do
    let tv ← readVn env t
    let s ← stateVar env
    .ok (dispatchExpr s tv ctx.switchTargets, [], ["flow"])
  else .error "indirect-jump"

/-- A `CALLIND` through varnode `t` at operation index `i`. -/
def callIndOp (env : Env) (i : Nat) (t : Vn) (lower : Nat → Env → R Tr) : R Tr := do
  if t.size != 8 then throw "call-target-size"
  else do
    let s ← stateVar env
    let tv ← readVn env t
    let (rest, cs, rs) ← lower (i + 1) ("S" :: env)
    .ok (.letE (effectCall s tv) rest, cs, "flow" :: "effect:indirect" :: rs)

/-- A `CALLOTHER`, named through the first input varnode. The user-operation names `LOCK` and `UNLOCK` (WG-6662)
continue with the environment and state unchanged and name the `lock` rule: they are sequential no-ops, the
atomicity deviation recorded in `GhidraPlugin.Translate`'s memory-model paragraph. Every other user-operation is
refused with its user-operation name, as before. -/
def callOtherOp (ctx : Ctx) (env : Env) (i : Nat) (first : Option Vn) (lower : Nat → Env → R Tr) : R Tr := do
  let nm := match first with
    | some v => (ctx.userops.find? (fun (p : Nat × String) => p.1 == v.off)).map (fun (p : Nat × String) => p.2) |>.getD ("#" ++ hex v.off)
    | none => "?"
  if nm == "LOCK" || nm == "UNLOCK" then do
    let (e, cs, rs) ← lower (i + 1) env
    .ok (e, cs, "lock" :: rs)
  else .error s!"callother:{nm}"

end GhidraPlugin.Translate.Flow
