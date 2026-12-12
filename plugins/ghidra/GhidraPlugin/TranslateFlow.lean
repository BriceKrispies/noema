import GhidraPlugin.TranslateBase
import GhidraPlugin.TranslateSimd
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
fails with `dynamic-branch-target` and never on a guessed one. A `BRANCHIND` with no switch dispatch and a
non-constant target dispatches over this function's own instruction addresses (`ownDispatch`); a value outside
them fails with `indirect jump outside function`.

A backward branch inside one instruction (a `REP` prefix, for example) is a loop (WG-6587): each loop header
gets its own definition (`loopId`) that re-enters the instruction's operations there, taking the temporaries
live at the header (`liveUnique`) as arguments, and the backward branch applies it.
-/
namespace GhidraPlugin.Translate.Flow

open Noema GhidraPlugin.Export

/-- The target of a p-code relative branch inside the instruction: the signed operation offset. -/
def relTarget (i : Nat) (t : Vn) : Int :=
  (i : Int) + (if t.off ≥ 2 ^ (8 * t.size - 1) then (t.off : Int) - 2 ^ (8 * t.size) else t.off)

/-- The op indices some intra-instruction branch of this instruction jumps back to (loop headers). -/
def loopHeaders (ops : Array Op) : List Nat := Id.run do
  let hs := (List.range ops.size).filterMap fun idx =>
    match ops[idx]? with
    | some op =>
      if op.name == "BRANCH" || op.name == "CBRANCH" then
        match op.ins[0]? with
        | some t =>
          if t.space == .const then
            let tg := relTarget idx t
            if 0 ≤ tg && tg ≤ (idx : Int) then some tg.toNat else none
          else none
        | none => none
      else none
    | none => none
  pure hs.eraseDups

/-- The definition holding the translation from a loop header: the instruction's own ops from there,
rebound to the initial environment (temporaries are redefined by the body each iteration). -/
def loopId (a h : Nat) : DefId := insnId a ++ ".loop" ++ toString h

/-- The temporary varnodes written before op `h` that the ops from `h` on read before rewriting: the
values a loop definition must take as parameters (a backward branch passes their current bindings). -/
def liveUnique (ops : Array Op) (h : Nat) : List Vn := Id.run do
  let mut pre : List Vn := []
  for idx in (List.range h).reverse do
    match ops[idx]? with
    | some op =>
      match op.out with
      | some v =>
        if v.space == .uniq && !(pre.any (fun p => uname p == uname v)) then pre := v :: pre
        else pure ()
      | none => pure ()
    | none => pure ()
  let overlap (a b : Vn) : Bool := a.off < b.off + b.size && b.off < a.off + a.size
  let mut killed : List Vn := []
  let mut live : List Vn := []
  for idx in [h:ops.size] do
    match ops[idx]? with
    | some op =>
      for v in op.ins.toList do
        if v.space == .uniq then
          match pre.find? (overlap · v) with
          | some p =>
            if !(killed.any (overlap · v)) && !(live.any (fun u => uname u == uname p)) then
              live := live ++ [p]
            else pure ()
          | none => pure ()
        else pure ()
      match op.out with
      | some v => if v.space == .uniq then killed := v :: killed else pure ()
      | none => pure ()
    | none => pure ()
  pure live

/-- The result type of a loop definition after its state argument: one arrow per captured temporary,
each carrying the translation's effects (the body may perform `ghidra.call`). -/
def loopTy : List Ty → Ty
  | [] => .bytes
  | t :: rest => .arrow t fx (loopTy rest)

/-- Wrap a loop body in the function layers binding the captured temporaries (innermost last). -/
def fnWrap : List Ty → Expr → Expr
  | [], inner => inner
  | t :: rest, inner => .fn t fx (loopTy rest) (fnWrap rest inner)

/-- A backward branch to op index `h`: the loop definition applied to the state and the current bindings of
its captured temporaries, or the refusal when `h` is not a loop header of this instruction. -/
def loopBack (ctx : Ctx) (env : Env) (h : Nat) : R Expr := do
  match ctx.loops[h]? with
  | some (d, live) =>
    let s ← stateVar env
    let args ← live.mapM fun v => do
      let ix ← lookup env (uname v)
      pure (Expr.var ix)
    .ok (args.foldl (fun acc a => .app acc a) (.app (.ref d []) s))
  | none => .error "intra-instruction-backward-branch"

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
    if target ≤ (i : Int) then .ok (← loopBack ctx env target.toNat, [], ["flow"])
    else lower target.toNat env
  else .error "branch-target-space"

/-- A `CBRANCH` to varnode `t` on condition varnode `c` at operation index `i`. -/
def cbranchOp (ctx : Ctx) (env : Env) (i : Nat) (t c : Vn) (lower : Nat → Env → R Tr) : R Tr := do
  let cond ← readVn env c
  let (thenE, c1, _) ←
    if t.space == .ram then jumpTo ctx env t.off
    else if t.space == .const then do
      let target := relTarget i t
      if target ≤ (i : Int) then pure (← loopBack ctx env target.toNat, [], [])
      else do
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
carried (a `GPX1` document carries none, so the prefix is empty), the computed target is a landable instruction
of this context (`Ctx.hasInsn`: an instruction of the function, or a successfully translated orphan-block
instruction when the context carries them, WG-6664), and the entry fuel lasts. The fuel bounds the read at the
total carried entry bytes, so the recursion is structural; enumeration stops at the first entry that fails any
of the three. -/
def enumGo (ctx : Ctx) (tbase esz addbase : Nat) (signed : Bool) : Nat → Nat → List Nat
  | 0, _ => []
  | fuel + 1, i =>
    match ctx.entryAt (tbase + i * esz) esz with
    | none => []
    | some v =>
      let tgt := entryTarget addbase signed esz v
      if ctx.hasInsn tgt then tgt :: enumGo ctx tbase esz addbase signed fuel (i + 1)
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

/-- Dispatch on a computed jump target: a balanced comparison tree over sorted instruction addresses, each
leaf continuing at that instruction's definition; any other value is the structured failure. -/
def dispatchGo (s tv : Expr) : Nat → List Nat → Expr
  | 0, _ => .fail .bytes "indirect jump outside function"
  | _ + 1, [] => .fail .bytes "indirect jump outside function"
  | _ + 1, [a] =>
    .ite (cmp .eq .u64 tv (lit .u64 a)) (.app (.ref (insnId a) []) s)
      (.fail .bytes "indirect jump outside function")
  | fuel + 1, l =>
    let (lo, hi) := l.splitAt (l.length / 2)
    match hi with
    | a :: _ => .ite (cmp .lt .u64 tv (lit .u64 a))
        (dispatchGo s tv fuel lo) (dispatchGo s tv fuel hi)
    | [] => dispatchGo s tv fuel lo

/-- The fallback dispatch of a `BRANCHIND`: over this function's own instruction addresses only (not
`Ctx.orphans`), so it adds no dependency on another unit's translation. -/
def ownDispatch (ctx : Ctx) (env : Env) (t : Vn) : R Tr := do
  let s ← stateVar env
  let w ← wOf t.size
  let tv := resize w .u64 (← readVn env t)
  let addrs := (ctx.insns.toArray.qsort (· < ·)).toList
  .ok (dispatchGo s tv (addrs.length + 1) addrs, [], ["flow"])

/-- A `BRANCHIND` (WG-6587, WG-6660): a constant target varnode is a direct branch to that address, translated
exactly as a ram `BRANCH` to it (`jumpTo`: an instruction of this function, a callable entry, an effect for an
untranslated entry, else the refusal `branch-out-of-function:<target>`). A size-8 register target carrying an
enumerated switch dispatch (`Ctx.switchTargets`, from `switchDispatch`) is the finite dispatch
`dispatchExpr` over those targets, under the `flow` rule. Every other target shape is the fallback
`ownDispatch` over this function's own instructions. -/
def branchIndOp (ctx : Ctx) (env : Env) (t : Vn) : R Tr :=
  if t.space == .const then do
    let (e, cs, rs) ← jumpTo ctx env t.off
    .ok (e, cs, "flow" :: rs)
  else if t.size == 8 && !ctx.switchTargets.isEmpty then do
    let tv ← readVn env t
    let s ← stateVar env
    .ok (dispatchExpr s tv ctx.switchTargets, [], ["flow"])
  else ownDispatch ctx env t

/-- A `CALLIND` through varnode `t` at operation index `i`. -/
def callIndOp (env : Env) (i : Nat) (t : Vn) (lower : Nat → Env → R Tr) : R Tr := do
  if t.size != 8 then throw "call-target-size"
  else do
    let s ← stateVar env
    let tv ← readVn env t
    let (rest, cs, rs) ← lower (i + 1) ("S" :: env)
    .ok (.letE (effectCall s tv) rest, cs, "flow" :: "effect:indirect" :: rs)

/-- The user operations that are sequential no-ops under the `lock` rule: the `LOCK`/`UNLOCK` bookends (WG-6662)
and the `XACQUIRE`/`XRELEASE` lock-elision hints. -/
def lockUserops : List String := ["LOCK", "UNLOCK", "XACQUIRE", "XRELEASE"]

/-- A `CALLOTHER`, named through the first input varnode. The `lockUserops` continue with the environment and
state unchanged and name the `lock` rule: they are sequential no-ops, the atomicity deviation recorded in
`GhidraPlugin.Translate`'s memory-model paragraph. `invalidInstructionException` and `swi` with a constant
number are traps, the structured failures `invalid instruction` and `software interrupt <n>`. The packed SSE
operations are `GhidraPlugin.Translate.Simd`. Every other user-operation is refused with its name. -/
def callOtherOp (ctx : Ctx) (env : Env) (i : Nat) (ins : Array Vn) (out : Option Vn)
    (lower : Nat → Env → R Tr) : R Tr := do
  let nm := match ins[0]? with
    | some v => (ctx.userops.find? (fun (p : Nat × String) => p.1 == v.off)).map (fun (p : Nat × String) => p.2) |>.getD ("#" ++ hex v.off)
    | none => "?"
  if lockUserops.contains nm then do
    let (e, cs, rs) ← lower (i + 1) env
    .ok (e, cs, "lock" :: rs)
  else if nm == "invalidInstructionException" then .ok (.fail .bytes "invalid instruction", [], ["flow"])
  else if nm == "swi" then
    match ins[1]? with
    | some c =>
      if c.space == .const then .ok (.fail .bytes s!"software interrupt {c.off}", [], ["flow"])
      else .error s!"callother:{nm}"
    | none => .error s!"callother:{nm}"
  else
    match Simd.simdOp env nm ins out (fun env' => lower (i + 1) env') with
    | some r => r
    | none => .error s!"callother:{nm}"

/-! ## Refusal explanations (WG-6665)

`explainRefusal` derives a structured explanation for one refused function from the function's
P-code, the carried section bytes (`sections`/`sectionBytes`, through the same `Ctx` the translation
builds in `translateFn`), the user-operation table, the exported function entries and the set of
all exported instruction addresses. It is analysis only: it changes no translation, refusal string
or definition. Symbol names and cross references are never read; facts about addresses are stated
as address facts (an address is, or is not, an exported instruction address).

**TSV format.** The census appends this string as one new trailing column `explanation` after the
existing five columns, which are byte-identical to before; a translated row carries `-` there.
The explanation is one line with no tab or newline: fields joined by `;`, each field `key=value`
split at the first `=`. Field order is fixed: `class`, `site`, the class-specific evidence fields,
`missing`, `closes-with`. `closes-with` repeats the `missing` value: the pointer to the closing
capability is the capability id itself, so there is one machine-checkable vocabulary, not two.
Numbers: addresses and offsets are canonical lowercase hex (`hexStr`, `0` for zero), counts,
sizes and indices are decimal, a signed target index is decimal with `-` when negative, and
booleans are `yes`/`no`. Absent values are `-`. `class` is the existing reason head: the part of
the refusal detail before the first `:` (the whole detail when there is none), exactly the key
the census counts reasons by. `site` is the hex address of the site instruction.

**Scan order (all classes).** Instructions are scanned in the function's instruction list order
and, within an instruction, operations in index order (`List.zipIdx` order). Varnode searches
consider an operation's inputs in order, then its output. This is a syntactic first-match scan
over the listed P-code, not an intra-instruction reachability simulation: an operation after a
terminator, or skipped by a forward intra-instruction jump in the same instruction, is scanned
like any other (see the WG-6665 capability limitations).

**`indirect-jump`.** The site is the first `BRANCHIND` record, in `scanSwitch` order (the scan in
this module: register abstracts persist across instructions in list order, `uniq` abstracts are
cleared at each instruction, a write drops every overlapping abstract, a `STORE` drops every
non-constant abstract), whose target refuses: the target space is not `const`, and it is not a
size-8 target in an instruction `switchDispatch` (recomputed here from the same `Ctx`) carries a
non-empty dispatch for. The record's abstract value gives `abs` and, by kind, `abs-value` (`cst`,
hex), `abs-scale` (`mult`, decimal), `abs-base`+`abs-scale` (`tablePtr`), `abs-base`+`abs-size`
(`rawEntry`), `abs-base`+`abs-size`+`abs-signed` (`entryRel`), or `abs-base`+`abs-size`+
`abs-signed`+`abs-addbase` (`sw`; hashes are hex, sizes decimal). Then `target-space`
(`const`/`reg`/`uniq`/`ram`/`other`, with `target-space-name` after it exactly for `other`),
`target-size` (decimal) and `prov`. `target-addr` (hex) follows exactly when the target space is
`ram`: the slot address in the target varnode. `prov` comes from `scanProv`, a second list-order
scan defined below (register provenances persist, `uniq` provenances are cleared at each
instruction, a write drops overlapping provenances, a `STORE` drops nothing because it defines
no register or temporary): a varnode's provenance is `const` (const space), `ram` (ram space),
`other` (other space), the provenance stored by its last exact-varnode defining write, or
`incoming` when there is none; a `LOAD` output is `loaded`, a `COPY` output is `copy-` plus its
input's provenance (a `copy-` provenance is kept as is, so copy chains collapse), and every other
output is `computed`. At a `BRANCHIND` the recorded `prov` maps the target space first:
`ram` gives `ram-slot`, `const` gives `const-space`, `other` gives `other-space`, and a register
or temporary gives its provenance as just defined. `scanSwitch` and `scanProv` record the same
`BRANCHIND` operations in the same order (each records an operation whose first input exists), so
the `n`-th record of one aligns with the `n`-th of the other. For an `sw` abstract the shape
checks pass in the order space (`reg`), size (8), entry size (`0 < esz ≤ 8`): the first failing
check, if any, is `invalid` (`space`/`size`/`entry-size`) and the switch fields are
`prefix=-;fail-index=-;fail-target=-;fail-reason=shape;fail-target-exported=-`. When the shape
is valid, `prefix` is the length of `enumGo ctx tbase esz addbase signed (enumFuel ctx esz) 0`
(the WG-6660 enumeration over the carried bytes, landing only on landable instructions: this function's own
and the successfully translated orphan instructions the context carries, WG-6664), `fail-index` is that length,
and the entry at `fail-index` is read directly:
`Ctx.entryAt (tbase + fail-index * esz) esz` is `none` gives `fail-target=-`,
`fail-reason=no-bytes`, `fail-target-exported=-`; a value `v` gives
`fail-target = entryTarget addbase signed esz v` (hex, modulo `2 ^ 64` as in `entryTarget`),
`fail-target-exported` is whether that address is in the set of all exported instruction
addresses (function and orphan-block instructions alike), and `fail-reason` is `fuel` when the computed target
is landable in the context (the enumeration stopped on fuel alone) and `not-in-this-insns` otherwise. The missing
capability is decided in this order: an `sw` abstract decides by its shape and failure
(`invalid` gives `switch-target-shape`; a valid shape gives `switch-table-bytes` for
`no-bytes`, `switch-enumeration-bound` for `fuel`, `exporter-completeness` when
`fail-target-exported=no`, and `instruction-boundary-branch` when it is `yes`); then a ram
target gives `host-effect-branch`; then `prov` `loaded`/`copy-loaded` or `abs=rawEntry` gives
`host-effect-branch`; then `abs=cst` or `prov=copy-const` gives `const-register-branch`; every
other `BRANCHIND` gives `dynamic-branch-target`. With no refusing record the evidence is
`abs=none;target-space=-;target-size=-;prov=-` and the capability is `dynamic-branch-target`.

**`callother:<name>`.** The name at an operation is derived exactly as in `callOtherOp`: the
first `userops` entry whose index equals the first input varnode's offset, else `#` plus that
offset in hex; with no first input the name is `?` and `userop-index` is `-`. The site is the
first `CALLOTHER` operation whose derived name equals the detail suffix after `callother:` and
is not in `lockUserops` (falling back to the first such `CALLOTHER` outside `lockUserops`, then
to no site with the suffix itself as `userop`, `userop-index=-` and missing `unknown-refusal`).
Evidence is `userop=<name>;userop-index=<decimal
offset or ->`. The missing capability compares the ASCII-lowercased name (`String.toLower`):
`cpuid` gives `cpuid-input`, a name in {`swi`, `invalidinstructionexception`} gives
`trap-shape`, and any other name `n` gives `userop:<n>` with `n` as derived (case preserved).

**`intra-instruction-backward-branch`.** The site is the first `BRANCH`/`CBRANCH` operation
whose first input is a const varnode with `relTarget index input ≤ index`, with `relTarget` as
defined at the top of this module. Evidence: `op=<name>;op-index=<decimal>;target-index=<signed
decimal computed target>`. Missing capability `intra-instruction-loop`.

**`varnode-size:<n>`.** `size` is the detail suffix. The site and varnode are the first varnode
(inputs then output, in scan order) whose size equals the decimal `n` (when the suffix does not
parse as decimal, the first varnode whose size is outside {1,2,4,8,16}). Evidence: `size=<suffix>`
then the varnode fields below. Missing capability `varnode-width:<suffix>`.

**`branch-out-of-function:<hex>`.** The target is the detail suffix parsed with `parseHex`. The
site is the first `BRANCH`/`CBRANCH` with a ram first input at the target, or `BRANCHIND` with a
const first input at the target. Evidence: `target=<hex>;target-exported=<whether the target is
an exported instruction address>;op=<site operation name or ->` (an unparseable suffix gives
`target=<suffix>;target-exported=-;op=-` and no site). Missing capability
`instruction-boundary-branch` when exported, else `exporter-completeness`.

**Varnode fields** (used above and below): `var-space`, then `var-space-name` exactly for an
`other` space, then `var-off` (hex) and `var-size` (decimal); with no varnode found all three
are `-` (four fields with the name field absent).

**Other classes** (none occurs in the pinned round-5 census; each is still given an explanation
by the first syntactic match named here, with `site=-`/`op=-` when there is none):
`empty-function` — `insn-count=<decimal f.insns.size>`, the site is `-`, missing
`exporter-completeness`. `entry-is-not-an-instruction` — site and `entry` are `f.entry`,
`entry-in-insns` says whether it is among this function's instruction addresses, missing
`exporter-completeness`. `arity:<op>`, `no-output:<op>` (output `none`), `unknown-op:<op>` and
`size-mismatch:<op>` — the first operation named `<op>`, evidence `op=<op>`; missing `arity:<op>`
for `arity`/`no-output`, `unknown-op:<op>` and `size-mismatch:<op>` for the others.
`float-size:<suffix>` — the first varnode whose size is outside {4,8}; evidence
`float-size=<suffix>` plus the varnode fields; missing `float-width:<suffix>`.
`shift-amount-size` (operations `INT_LEFT`/`INT_RIGHT`/`INT_SRIGHT`), `popcount-size`
(`POPCOUNT`), `int2float-size` (`INT2FLOAT`), `trunc-size` (`TRUNC`) and
`subpiece-offset-not-constant` (`SUBPIECE`) — the first operation in the named set, evidence
`op=<name or ->`; missing is the class head itself. `unbound:<name>` — the first `uniq` varnode
whose `uname` equals the suffix, else the first `uniq` varnode; evidence `varnode=<suffix>` plus
the varnode fields; missing `unbound-temp`. `partial-unique-overlap` — the first `uniq`
varnode; evidence `op=<its operation>` plus the varnode fields; missing `partial-unique-overlap`.
`space:<name>` — the first varnode in the named other space; evidence `space-name=<name>` plus
the varnode fields; missing `address-space:<name>`. `write-to-const` — the first operation with
a const output; evidence `op=<name>`; missing `write-to-const`. `call-target-space` — the
first `CALL` whose first input is not ram; evidence `op=<name>`; missing `call-target-shape`.
`call-target-size` — the first `CALLIND` whose first input's size is not 8; evidence
`op=<name>;target-size=<decimal or ->`; missing `call-target-shape`. `branch-target-space` —
the first `BRANCH`/`CBRANCH` whose first input is neither ram nor const; evidence
`op=<name>;target-space=<space or ->`; missing `branch-target-shape`.
`intra-instruction-loop` — the first `BRANCH`/`CBRANCH` with a const first input; evidence
`op=<name>;op-index=<decimal or ->`; missing `intra-instruction-loop`. Any other head — no
evidence fields beyond `class`/`site=-`, missing `unknown-refusal`. -/

/-- The class head of a refusal detail: the part before the first `:` (the whole detail when
there is none), the same key the census counts reasons by. -/
def explHead (detail : String) : String := (detail.splitOn ":").headD detail

/-- The detail suffix after a fixed prefix, or the whole detail when the prefix is absent. -/
def explSuffix (detail pfx : String) : String :=
  if detail.startsWith pfx then (detail.drop pfx.length).toString else detail

/-- A varnode space as an explanation word. -/
def explSpaceName : Space → String
  | .const => "const" | .reg => "reg" | .uniq => "uniq" | .ram => "ram" | .other _ => "other"

/-- A boolean as an explanation word. -/
def explYesNo (b : Bool) : String := if b then "yes" else "no"

/-- The provenance of a varnode under the explanation scan's lists: a const, ram or other space
is its own provenance, a register or temporary is its stored provenance or `incoming`. -/
def provOfVar (regs uniqs : List (Vn × String)) (v : Vn) : String :=
  match v.space with
  | .const => "const"
  | .ram => "ram"
  | .reg => ((regs.find? fun p => p.1 == v).map Prod.snd).getD "incoming"
  | .uniq => ((uniqs.find? fun p => p.1 == v).map Prod.snd).getD "incoming"
  | .other _ => "other"

/-- The recorded provenance of a `BRANCHIND` target: the target space decides for ram, const and
other spaces, and a register or temporary takes its `provOfVar` provenance. -/
def provKindOf (regs uniqs : List (Vn × String)) (v : Vn) : String :=
  match v.space with
  | .ram => "ram-slot"
  | .const => "const-space"
  | .other _ => "other-space"
  | .reg => provOfVar regs uniqs v
  | .uniq => provOfVar regs uniqs v

/-- The provenance list with every entry overlapping `v` dropped, as in `dropOverlap`. -/
def dropOverlapP (l : List (Vn × String)) (v : Vn) : List (Vn × String) :=
  l.filter (fun p => !(p.1.off < v.off + v.size && v.off < p.1.off + p.1.size))

/-- The state of the provenance scan (`scanProv`): register and temporary provenances, and the
`BRANCHIND` records in reverse order. -/
structure ProvSt where
  regs : List (Vn × String)
  uniqs : List (Vn × String)
  records : List (Nat × Vn × String)

/-- One operation under the provenance scan: a `BRANCHIND` records its target's `provKindOf`
provenance; any other operation writes its output's provenance (`loaded` for a `LOAD`, `copy-`
plus the input provenance for a `COPY` with copy chains collapsed, `computed` otherwise) when
the output is a register or temporary, dropping every overlapping entry. -/
def provStepOp (addr : Nat) (st : ProvSt) (op : Op) : ProvSt :=
  if op.name == "BRANCHIND" then
    match op.ins[0]? with
    | some t => { st with records := (addr, t, provKindOf st.regs st.uniqs t) :: st.records }
    | none => st
  else
    let nk : String :=
      if op.name == "LOAD" then "loaded"
      else if op.name == "COPY" then
        match op.ins[0]? with
        | some v =>
          let s := provOfVar st.regs st.uniqs v
          if s.startsWith "copy-" then s else "copy-" ++ s
        | none => "computed"
      else "computed"
    match op.out with
    | some o =>
      match o.space with
      | .reg => { st with regs := (o, nk) :: dropOverlapP st.regs o }
      | .uniq => { st with uniqs := (o, nk) :: dropOverlapP st.uniqs o }
      | _ => st
    | none => st

/-- The provenance scan of a function: its `BRANCHIND` sites in instruction order, each with the
provenance kind of its target varnode. Register provenances start empty and persist across
instructions in list order; `uniq` provenances are cleared at each instruction. -/
def scanProv (f : Func) : List (Nat × Vn × String) :=
  let stepInsn (st : ProvSt) (insn : Insn) : ProvSt :=
    let st0 : ProvSt := { st with uniqs := [] }
    insn.ops.toList.foldl (provStepOp insn.addr) st0
  (f.insns.toList.foldl stepInsn { regs := [], uniqs := [], records := [] }).records.reverse

/-- The kind word of an abstract value under the explanation scans (`none` for no value). -/
def explAbsKind : Option Abs → String
  | none => "none"
  | some (.cst _) => "cst"
  | some (.mult _) => "mult"
  | some (.tablePtr _ _) => "tablePtr"
  | some (.rawEntry _ _) => "rawEntry"
  | some (.entryRel _ _ _) => "entryRel"
  | some (.sw _ _ _ _) => "sw"

/-- The parameter fields of an abstract value, by kind, in explanation field order. -/
def explAbsFields : Option Abs → List String
  | none => []
  | some (.cst v) => ["abs-value=" ++ hex v]
  | some (.mult s) => ["abs-scale=" ++ toString s]
  | some (.tablePtr b s) => ["abs-base=" ++ hex b, "abs-scale=" ++ toString s]
  | some (.rawEntry b e) => ["abs-base=" ++ hex b, "abs-size=" ++ toString e]
  | some (.entryRel b e s) => ["abs-base=" ++ hex b, "abs-size=" ++ toString e, "abs-signed=" ++ explYesNo s]
  | some (.sw b e s a) =>
    ["abs-base=" ++ hex b, "abs-size=" ++ toString e, "abs-signed=" ++ explYesNo s, "abs-addbase=" ++ hex a]

/-- Whether a `BRANCHIND` record at `addr` with target `t` refuses, given the function's switch
dispatch list: a const target never refuses here, and a size-8 target in a dispatched
instruction does not refuse. -/
def explIndirectRefuses (dispatch : List (Nat × List Nat)) (addr : Nat) (t : Vn) : Bool :=
  !(t.space == .const) && !(t.size == 8 && dispatch.any (fun d => d.1 == addr))

/-- The first operation in scan order satisfying `p`, as its instruction address, operation
index and operation. -/
def explFirstOp (f : Func) (p : Op → Bool) : Option (Nat × Nat × Op) :=
  (f.insns.toList.flatMap (fun insn =>
    insn.ops.toList.zipIdx.map (fun q => (insn.addr, q.2, q.1)))).find? (fun r => p r.2.2)

/-- The first varnode in scan order (an operation's inputs in order, then its output) satisfying
`p`, as its instruction address, operation index, operation and varnode. -/
def explFirstVn (f : Func) (p : Vn → Bool) : Option (Nat × Nat × Op × Vn) :=
  (f.insns.toList.flatMap (fun insn =>
    insn.ops.toList.zipIdx.flatMap (fun q =>
      (q.1.ins.toList ++ (match q.1.out with | some o => [o] | none => [])).map
        (fun v => (insn.addr, q.2, q.1, v))))).find? (fun r => p r.2.2.2)

/-- The varnode fields of an explanation evidence list (`var-space`, `var-space-name` exactly for
an `other` space, `var-off`, `var-size`; all `-` for no varnode). -/
def explVnFields : Option Vn → List String
  | none => ["var-space=-", "var-off=-", "var-size=-"]
  | some v =>
    ["var-space=" ++ explSpaceName v.space] ++
      (match v.space with | .other n => ["var-space-name=" ++ n] | _ => []) ++
      ["var-off=" ++ hex v.off, "var-size=" ++ toString v.size]

/-- The user-operation name and index at a `CALLOTHER` operation, exactly as in `callOtherOp`:
the first table entry at the first input's offset, else `#` plus the offset in hex, and `?`/`-`
with no first input. -/
def explUserop (userops : Array (Nat × String)) (op : Op) : String × String :=
  match op.ins[0]? with
  | none => ("?", "-")
  | some v =>
    (((userops.find? (fun (p : Nat × String) => p.1 == v.off)).map Prod.snd).getD ("#" ++ hex v.off),
     toString v.off)

/-- Whether an operation is a `BRANCH`/`CBRANCH` to ram target `tgt`, or a `BRANCHIND` to const
target `tgt` (the shapes that reach `jumpTo` and can refuse `branch-out-of-function`). -/
def explBranchOutOp (tgt : Nat) (op : Op) : Bool :=
  match op.ins[0]? with
  | none => false
  | some t =>
    ((op.name == "BRANCH" || op.name == "CBRANCH") && t.space == .ram && t.off == tgt) ||
    (op.name == "BRANCHIND" && t.space == .const && t.off == tgt)

/-- Whether an operation is a const `BRANCH`/`CBRANCH` whose computed target index at `idx` is
at most `idx` (the intra-instruction backward branch shape). -/
def explIntraOp (idx : Nat) (op : Op) : Bool :=
  match op.ins[0]? with
  | none => false
  | some t =>
    (op.name == "BRANCH" || op.name == "CBRANCH") && t.space == .const &&
      decide (relTarget idx t ≤ (idx : Int))

/-- Join evidence fields and append the `missing`/`closes-with` pair (the latter repeating the
former) as the explanation string. -/
def explFinish (evidence : List String) (missing : String) : String :=
  String.intercalate ";" (evidence ++ ["missing=" ++ missing, "closes-with=" ++ missing])

/-- The structured explanation of one refused function (WG-6665): the census `explanation`
column value for a refusal `detail` of function `f`, derived by analysis over `f`'s P-code and
the carried section bytes as specified in the section comment above. `entries` is the set of
exported function entries, `allInsns` the set of all exported instruction addresses (function and orphan-block
instructions alike), and `orphans` the successfully translated orphan instructions the translation threaded
(WG-6664): the recomputed switch dispatch uses the same landable set the translation used. -/
def explainRefusal (entries allInsns : Std.HashSet Nat) (userops : Array (Nat × String))
    (sections : Array Section) (sectionBytes : Array String) (orphans : Std.HashSet Nat) (f : Func)
    (detail : String) : String :=
  let head := explHead detail
  if head == "indirect-jump" then
    let thisInsns : Std.HashSet Nat := f.insns.foldl (fun s i => s.insert i.addr) {}
    let ctx0 : Ctx := { next := none, insns := thisInsns, entries := entries, callable := entries, userops := userops, sections := sections, sectionBytes := sectionBytes, orphans := orphans, switchTargets := [] }
    let dispatch := switchDispatch ctx0 f
    let absRecs := scanSwitch f
    let provRecs := scanProv f
    let found := (absRecs.zipIdx.find? (fun r => explIndirectRefuses dispatch r.1.1 r.1.2.1)).map
      (fun r =>
        let prov := (((provRecs.drop r.2).head?).map (fun pr => pr.2.2)).getD (provKindOf [] [] r.1.2.1)
        (r.1.1, r.1.2.1, r.1.2.2, prov))
    match found with
    | none =>
      explFinish ["class=indirect-jump", "site=-", "abs=none", "target-space=-", "target-size=-", "prov=-"]
        "dynamic-branch-target"
    | some (addr, t, a, prov) =>
      let base := ["class=indirect-jump", "site=" ++ hex addr, "abs=" ++ explAbsKind a] ++
        explAbsFields a ++ ["target-space=" ++ explSpaceName t.space] ++
        (match t.space with | .other n => ["target-space-name=" ++ n] | _ => []) ++
        ["target-size=" ++ toString t.size, "prov=" ++ prov] ++
        (if t.space == .ram then ["target-addr=" ++ hex t.off] else [])
      match a with
      | some (.sw tb esz sgn addb) =>
        if !(t.space == .reg) then
          explFinish (base ++ ["invalid=space", "prefix=-", "fail-index=-", "fail-target=-",
            "fail-reason=shape", "fail-target-exported=-"]) "switch-target-shape"
        else if !(t.size == 8) then
          explFinish (base ++ ["invalid=size", "prefix=-", "fail-index=-", "fail-target=-",
            "fail-reason=shape", "fail-target-exported=-"]) "switch-target-shape"
        else if !(0 < esz && esz ≤ 8) then
          explFinish (base ++ ["invalid=entry-size", "prefix=-", "fail-index=-", "fail-target=-",
            "fail-reason=shape", "fail-target-exported=-"]) "switch-target-shape"
        else
          let pre := (enumGo ctx0 tb esz addb sgn (enumFuel ctx0 esz) 0).length
          match ctx0.entryAt (tb + pre * esz) esz with
          | none =>
            explFinish (base ++ ["prefix=" ++ toString pre, "fail-index=" ++ toString pre,
              "fail-target=-", "fail-reason=no-bytes", "fail-target-exported=-"]) "switch-table-bytes"
          | some v =>
            let tgt := entryTarget addb sgn esz v
            let exported := allInsns.contains tgt
            if ctx0.hasInsn tgt then
              explFinish (base ++ ["prefix=" ++ toString pre, "fail-index=" ++ toString pre,
                "fail-target=" ++ hex tgt, "fail-reason=fuel",
                "fail-target-exported=" ++ explYesNo exported]) "switch-enumeration-bound"
            else if exported then
              explFinish (base ++ ["prefix=" ++ toString pre, "fail-index=" ++ toString pre,
                "fail-target=" ++ hex tgt, "fail-reason=not-in-this-insns",
                "fail-target-exported=yes"]) "instruction-boundary-branch"
            else
              explFinish (base ++ ["prefix=" ++ toString pre, "fail-index=" ++ toString pre,
                "fail-target=" ++ hex tgt, "fail-reason=not-in-this-insns",
                "fail-target-exported=no"]) "exporter-completeness"
      | _ =>
        let missing :=
          if t.space == .ram then "host-effect-branch"
          else if prov == "loaded" || prov == "copy-loaded" || explAbsKind a == "rawEntry" then
            "host-effect-branch"
          else if explAbsKind a == "cst" || prov == "copy-const" then "const-register-branch"
          else "dynamic-branch-target"
        explFinish base missing
  else if head == "callother" then
    let suf := explSuffix detail "callother:"
    let named := fun op => op.name == "CALLOTHER" && (explUserop userops op).1 == suf &&
      !lockUserops.contains (explUserop userops op).1
    let anyRefusing := fun op => op.name == "CALLOTHER" && !lockUserops.contains (explUserop userops op).1
    match explFirstOp f named with
    | some (addr, _, op) =>
      let (nm, ix) := explUserop userops op
      let low := nm.toLower
      let missing := if low == "cpuid" then "cpuid-input"
        else if low == "swi" || low == "invalidinstructionexception" then "trap-shape"
        else "userop:" ++ nm
      explFinish ["class=callother", "site=" ++ hex addr, "userop=" ++ nm, "userop-index=" ++ ix] missing
    | none =>
      match explFirstOp f anyRefusing with
      | some (addr, _, op) =>
        let (nm, ix) := explUserop userops op
        let low := nm.toLower
        let missing := if low == "cpuid" then "cpuid-input"
          else if low == "swi" || low == "invalidinstructionexception" then "trap-shape"
          else "userop:" ++ nm
        explFinish ["class=callother", "site=" ++ hex addr, "userop=" ++ nm, "userop-index=" ++ ix] missing
      | none =>
        explFinish ["class=callother", "site=-", "userop=" ++ suf, "userop-index=-"] "unknown-refusal"
  else if head == "intra-instruction-backward-branch" then
    match (f.insns.toList.flatMap (fun insn =>
        insn.ops.toList.zipIdx.map (fun q => (insn.addr, q.2, q.1)))).find?
        (fun r => explIntraOp r.2.1 r.2.2) with
    | some (addr, idx, op) =>
      let t := (op.ins[0]?).getD { space := .const, off := 0, size := 1 }
      explFinish ["class=intra-instruction-backward-branch", "site=" ++ hex addr,
        "op=" ++ op.name, "op-index=" ++ toString idx,
        "target-index=" ++ toString (relTarget idx t)] "intra-instruction-loop"
    | none =>
      explFinish ["class=intra-instruction-backward-branch", "site=-", "op=-", "op-index=-",
        "target-index=-"] "intra-instruction-loop"
  else if head == "varnode-size" then
    let suf := explSuffix detail "varnode-size:"
    let found := match parseDec suf with
      | some n => explFirstVn f (fun v => v.size == n)
      | none => explFirstVn f (fun v => !(v.size == 1 || v.size == 2 || v.size == 4 || v.size == 8 || v.size == 16))
    let site := (found.map (fun r => r.1)).getD 0
    let siteStr := match found with | some _ => hex site | none => "-"
    explFinish (["class=varnode-size", "site=" ++ siteStr, "size=" ++ suf] ++
      explVnFields (found.map (fun r => r.2.2.2))) ("varnode-width:" ++ suf)
  else if head == "branch-out-of-function" then
    let suf := explSuffix detail "branch-out-of-function:"
    match parseHex suf with
    | none =>
      explFinish ["class=branch-out-of-function", "site=-", "target=" ++ suf,
        "target-exported=-", "op=-"] "exporter-completeness"
    | some tgt =>
      let found := explFirstOp f (explBranchOutOp tgt)
      let siteStr := match found with | some r => hex r.1 | none => "-"
      let opStr := (found.map (fun r => r.2.2.name)).getD "-"
      let exported := allInsns.contains tgt
      let missing := if exported then "instruction-boundary-branch" else "exporter-completeness"
      explFinish ["class=branch-out-of-function", "site=" ++ siteStr, "target=" ++ hex tgt,
        "target-exported=" ++ explYesNo exported, "op=" ++ opStr] missing
  else if head == "empty-function" then
    explFinish ["class=empty-function", "site=-", "insn-count=" ++ toString f.insns.size]
      "exporter-completeness"
  else if head == "entry-is-not-an-instruction" then
    let thisInsns : Std.HashSet Nat := f.insns.foldl (fun s i => s.insert i.addr) {}
    explFinish ["class=entry-is-not-an-instruction", "site=" ++ hex f.entry, "entry=" ++ hex f.entry,
      "entry-in-insns=" ++ explYesNo (thisInsns.contains f.entry)] "exporter-completeness"
  else if head == "arity" || head == "no-output" || head == "unknown-op" || head == "size-mismatch" then
    let suf := explSuffix detail (head ++ ":")
    let p := if head == "no-output" then (fun op => op.name == suf && op.out.isNone)
      else (fun op => op.name == suf)
    let found := explFirstOp f p
    let siteStr := match found with | some r => hex r.1 | none => "-"
    let missing := if head == "unknown-op" then "unknown-op:" ++ suf
      else if head == "size-mismatch" then "size-mismatch:" ++ suf
      else "arity:" ++ suf
    explFinish ["class=" ++ head, "site=" ++ siteStr, "op=" ++ suf] missing
  else if head == "float-size" then
    let suf := explSuffix detail "float-size:"
    let found := explFirstVn f (fun v => !(v.size == 4 || v.size == 8))
    let siteStr := match found with | some r => hex r.1 | none => "-"
    explFinish (["class=float-size", "site=" ++ siteStr, "float-size=" ++ suf] ++
      explVnFields (found.map (fun r => r.2.2.2))) ("float-width:" ++ suf)
  else if head == "shift-amount-size" || head == "popcount-size" || head == "int2float-size" ||
      head == "trunc-size" || head == "subpiece-offset-not-constant" then
    let names : List String :=
      if head == "shift-amount-size" then ["INT_LEFT", "INT_RIGHT", "INT_SRIGHT"]
      else if head == "popcount-size" then ["POPCOUNT"]
      else if head == "int2float-size" then ["INT2FLOAT"]
      else if head == "trunc-size" then ["TRUNC"]
      else ["SUBPIECE"]
    let found := explFirstOp f (fun op => names.contains op.name)
    let siteStr := match found with | some r => hex r.1 | none => "-"
    let opStr := (found.map (fun r => r.2.2.name)).getD "-"
    explFinish ["class=" ++ head, "site=" ++ siteStr, "op=" ++ opStr] head
  else if head == "unbound" then
    let suf := explSuffix detail "unbound:"
    let named := explFirstVn f (fun v => v.space == .uniq && uname v == suf)
    let found := match named with
      | some r => some r
      | none => explFirstVn f (fun v => v.space == Space.uniq)
    let siteStr := match found with | some r => hex r.1 | none => "-"
    explFinish (["class=unbound", "site=" ++ siteStr, "varnode=" ++ suf] ++
      explVnFields (found.map (fun r => r.2.2.2))) "unbound-temp"
  else if head == "partial-unique-overlap" then
    let found := explFirstVn f (fun v => v.space == Space.uniq)
    let siteStr := match found with | some r => hex r.1 | none => "-"
    let opStr := (found.map (fun r => r.2.2.1.name)).getD "-"
    explFinish (["class=partial-unique-overlap", "site=" ++ siteStr, "op=" ++ opStr] ++
      explVnFields (found.map (fun r => r.2.2.2))) "partial-unique-overlap"
  else if head == "space" then
    let suf := explSuffix detail "space:"
    let found := explFirstVn f (fun v => match v.space with | .other n => n == suf | _ => false)
    let siteStr := match found with | some r => hex r.1 | none => "-"
    explFinish (["class=space", "site=" ++ siteStr, "space-name=" ++ suf] ++
      explVnFields (found.map (fun r => r.2.2.2))) ("address-space:" ++ suf)
  else if head == "write-to-const" then
    let found := explFirstOp f (fun op => match op.out with | some o => o.space == .const | none => false)
    let siteStr := match found with | some r => hex r.1 | none => "-"
    let opStr := (found.map (fun r => r.2.2.name)).getD "-"
    explFinish ["class=write-to-const", "site=" ++ siteStr, "op=" ++ opStr] "write-to-const"
  else if head == "call-target-space" then
    let found := explFirstOp f (fun op => op.name == "CALL" &&
      (match op.ins[0]? with | some t => !(t.space == .ram) | none => false))
    let siteStr := match found with | some r => hex r.1 | none => "-"
    let opStr := (found.map (fun r => r.2.2.name)).getD "-"
    explFinish ["class=call-target-space", "site=" ++ siteStr, "op=" ++ opStr] "call-target-shape"
  else if head == "call-target-size" then
    let found := explFirstOp f (fun op => op.name == "CALLIND" &&
      (match op.ins[0]? with | some t => !(t.size == 8) | none => false))
    let siteStr := match found with | some r => hex r.1 | none => "-"
    let opStr := (found.map (fun r => r.2.2.name)).getD "-"
    let szStr := match found with
      | some r => (match r.2.2.ins[0]? with | some t => toString t.size | none => "-")
      | none => "-"
    explFinish ["class=call-target-size", "site=" ++ siteStr, "op=" ++ opStr,
      "target-size=" ++ szStr] "call-target-shape"
  else if head == "branch-target-space" then
    let found := explFirstOp f (fun op => (op.name == "BRANCH" || op.name == "CBRANCH") &&
      (match op.ins[0]? with | some t => !(t.space == .ram || t.space == .const) | none => false))
    let siteStr := match found with | some r => hex r.1 | none => "-"
    let opStr := (found.map (fun r => r.2.2.name)).getD "-"
    let spStr := match found with
      | some r => (match r.2.2.ins[0]? with | some t => explSpaceName t.space | none => "-")
      | none => "-"
    explFinish ["class=branch-target-space", "site=" ++ siteStr, "op=" ++ opStr,
      "target-space=" ++ spStr] "branch-target-shape"
  else if head == "intra-instruction-loop" then
    let found := explFirstOp f (fun op => (op.name == "BRANCH" || op.name == "CBRANCH") &&
      (match op.ins[0]? with | some t => t.space == .const | none => false))
    let siteStr := match found with | some r => hex r.1 | none => "-"
    let opStr := (found.map (fun r => r.2.2.name)).getD "-"
    let ixStr := match found with | some r => toString r.2.1 | none => "-"
    explFinish ["class=intra-instruction-loop", "site=" ++ siteStr, "op=" ++ opStr,
      "op-index=" ++ ixStr] "intra-instruction-loop"
  else
    explFinish ["class=" ++ head, "site=-"] "unknown-refusal"

end GhidraPlugin.Translate.Flow
