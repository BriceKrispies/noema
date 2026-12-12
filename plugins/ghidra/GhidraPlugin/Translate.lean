import GhidraPlugin.TranslateBase
import GhidraPlugin.TranslateInt
import GhidraPlugin.TranslateFloat
import GhidraPlugin.TranslateMemory
import GhidraPlugin.TranslateSimd
import GhidraPlugin.TranslateFlow
import Noema.Core.Check
import Noema.Core.Machine
import Std.Data.HashMap
import Std.Data.HashSet
/-!
# Raw P-code to kernel definitions (WG-6578)

The translation of the dialect `ghidra-pcode` to layer 3. Every rule is mechanical, per P-code operation; a shape
the rules do not cover is a named refusal for the whole function, never an approximation.

**State.** One kernel value: a `bytes` buffer `S`. It holds the register file at the offsets Ghidra's language gives
(`R<offset>.<size>` is bytes `[offset, offset+size)` of `S`, so a write to `EAX` changes the low half of `RAX`, as in
SLEIGH) followed by the memory regions of the `Layout`. Flags, registers and memory are explicit; a function is a
state transition `bytes -> bytes`. A `unique` varnode is an instruction-local temporary, a kernel `let`.

**Memory model.** `ghidra.off : u64 -> int` maps a virtual address to an offset in `S` through the layout's regions
(address, size, state offset); an address in no region is the structured failure `unmapped address`. A `LOAD` or
`STORE` accesses through the checked offset `addrOffC` (WG-6590), which probes `ghidra.off` at the first and the
last byte of the access: an unmapped first byte keeps the `unmapped address` failure, an access whose last byte
lies in a different region than its first (and so does not continue its state offset by `size - 1`) fails with the
structured failure `region-crossing` instead of reading or writing the neighbouring region's bytes, and a last
byte in no region fails as `unmapped address` through the second probe. Two limits remain, both from probing an
offset-only definition: regions adjacent in both address and state offset are indistinguishable from one merged
region, so a crossing between them is not detected; and direct `ram` varnode accesses through `readVn`/`writeVn`
outside `LOAD`/`STORE` keep the unchecked `ghidra.off`. A further deviation (WG-6662): `LOCK`/`UNLOCK` markers
are dropped, translated as sequential no-ops under the `lock` rule — atomicity against concurrent threads is not
modelled, and the claim for a function translated this way is sequential step-for-step equivalence, the same claim
level as every other translated function.

**Section bytes and switch dispatch (WG-6660).** A `GPX2` export's `SECTIONDATA` bytes are meaning, like the
instruction bytes and the raw P-code, and `translateFn` threads them (with the section metadata that locates
them) through every call site into the instruction tail context `Ctx` (`sections`, `sectionBytes`, looked up by
virtual address with `Ctx.bytesAt` and `Ctx.entryAt`). The switch-table dispatch of
`GhidraPlugin.Translate.Flow` reads jump-table entries from them: `translateFn` scans the function's
instruction list once (`Flow.switchDispatch`, the recognition this module must host because the per-instruction
lowering otherwise sees no cross-instruction register values) and carries each `BRANCHIND` instruction's
enumerated targets in `Ctx.switchTargets`. Enumeration is the sequential prefix of entries, from the table
base the scan proved, while the computed target is a landable instruction of the context (`Ctx.hasInsn`) and
carried bytes last (fuel: the total carried entry bytes); it stops at the first entry failing either, and a
runtime target past the prefix fails as `dynamic-branch-target` rather than landing anywhere guessed. A
dispatch is kept only when its prefix is non-empty. A `GPX1` document carries no section bytes, finds no entry,
and every dispatch list is empty, so its translation is exactly as before. Pointer-slot contents are not read.

**Orphan landings (WG-6664).** `translateFn` also threads a set of landable instruction addresses outside the
unit (`orphans` into `Ctx`, accepted by `jumpTo` and by the switch enumeration exactly as the unit's own
instructions are). For a function the callers supply the orphan-block instructions whose blocks translated
successfully, so a switch dispatch or a branch lands on an orphan instruction only when that instruction's
definition is in the program the caller builds; a switch whose first entry is an orphan instruction of a
refused block stays refused, as a switch into a gap was refused before. For an orphan block translated as a
pseudo-function (`orphanFunc`, claiming no entry) the callers supply the successfully translated instructions
outside the block, orphan and function alike, so a case body that branches back to its switch function's
epilogue translates exactly when that function does. Which units succeed is computed jointly by `jointSucc`
below: functions and orphan blocks are translated against the candidate landable sets, units that refuse are
removed with their instructions, dependents of removed units are retranslated, and the survivors are a
fixpoint - every survivor translated against landable sets made only of survivors' instructions, so every
definition a survivor references is in the assembled program. The census and agreement then retranslate the
survivors with the final callable set (translated function entries) and the final landable sets; success is
preserved because shrinking the callable set from all entries to the translated ones only turns an
`app (ref ghidra.fn:...)` into the `ghidra.call` effect at the same sites, both of which translate.

**Definitions.** One definition per instruction, `ghidra.insn:<address>`: it runs the instruction's operations and
continues with the next instruction (`app (ref ghidra.insn:<next>) S`), a branch target, or ends with `S` at a
`RETURN`. `CALL` applies the callee's definition `ghidra.fn:<entry>` to the state and continues; the return address
pushed and popped by the instruction's own P-code. An unconditional `BRANCH` to the entry of another function in
the export is a tail call: it applies that function's definition to the state and returns the result as this
function's result, with no continuation; in the second pass a target whose function was not translated is the
effect `ghidra.call` in tail position, named `effect:<target>` like a `CALL`. A branch to a landable orphan
instruction outside this function continues at its definition exactly as a branch inside the function does
(above); a branch to any other address outside this function is refused (`branch-out-of-function:<target>`).
A function `ghidra.fn:<entry>` is its first
instruction.

**Rules** (`ghidra-pcode.<rule>`): `copy`, `int`, `bool`, `compare`, `shift`, `carry`, `convert` (zext, sext, piece,
subpiece), `popcount`, `float`, `memory` (load, store), `flow` (branch, cbranch, call, return, a `BRANCHIND`
whose target varnode is a constant, and a switch-table `BRANCHIND` dispatched over its enumerated targets,
above, and otherwise a dispatch over the function's own instruction addresses), `lock` (a `LOCK`/`UNLOCK`/
`XACQUIRE`/`XRELEASE` `CALLOTHER` dropped as a sequential no-op, above), `simd` (the packed SSE user operations,
`GhidraPlugin.TranslateSimd`). A backward branch inside one instruction is a loop definition
`ghidra.insn:<address>.loop<index>` (`Flow.loopHeaders`). A 10-byte varnode (an x87 tbyte) is a `u128` read and
written as 8 + 2 bytes; integer arithmetic on one is refused (`varnode-size:10`).

**Split (WG-6658).** This module is the assembly: it matches each operation, supplies the continuation or the
`lower` recursion to the family handler, and builds the per-instruction and per-function definitions and the
program. The handlers live one family per module, each moved verbatim: the integer value operations in
`GhidraPlugin.TranslateInt`, the float value operations in `GhidraPlugin.TranslateFloat`, `LOAD`/`STORE` in
`GhidraPlugin.TranslateMemory`, the control-flow operations in `GhidraPlugin.TranslateFlow`, and the packed SSE
user operations in `GhidraPlugin.TranslateSimd`. The definitions
shared by all families (the layout and `ghidra.off`, the widths and expression helpers, the environment and the
varnode read/write helpers, the instruction tail context with `jumpTo`/`fallthrough`) are in
`GhidraPlugin.TranslateBase`, imported here and by the family modules; they keep the namespace
`GhidraPlugin.Translate` and their names, so the public API of this module is unchanged. No expression, rule
label, refusal string, call list or definition id changes with the split.
-/
namespace GhidraPlugin.Translate

open Noema GhidraPlugin.Export

/-- The kernel expression of a pure value operation on already-read inputs (`es`, `vs` the input varnodes), for an
output of `osize` bytes: the integer family first, then the float family, else the one refusal. -/
def valueOp (name : String) (vs : Array Vn) (es : Array Expr) (osize : Nat) : R (Expr × String) := do
  match ← Int.intOp name vs es osize with
  | some r => .ok r
  | none =>
    match ← Float.floatOp name vs es osize with
    | some r => .ok r
    | none => .error s!"unknown-op:{name}"

/-- Translate `ops` from index `i`; `fuel` bounds the intra-instruction branches. -/
def lowerFrom (ctx : Ctx) (ops : Array Op) : Nat → Nat → Env → R Tr
  | 0, _, _ => .error "intra-instruction-loop"
  | fuel + 1, i, env =>
    match ops[i]? with
    | none => do
      let (e, cs, _) ← fallthrough ctx env
      .ok (e, cs, [])
    | some op => do
      let ins := op.ins
      match op.name with
      | "RETURN" => Flow.returnOp env
      | "BRANCH" =>
        match ins[0]? with
        | some t => Flow.branchOp ctx env i t fun k env' => lowerFrom ctx ops fuel k env'
        | none => .error "arity:BRANCH"
      | "CBRANCH" =>
        match ins[0]?, ins[1]? with
        | some t, some c => Flow.cbranchOp ctx env i t c fun k env' => lowerFrom ctx ops fuel k env'
        | _, _ => .error "arity:CBRANCH"
      | "CALL" =>
        match ins[0]? with
        | some t => Flow.callOp ctx env i t fun k env' => lowerFrom ctx ops fuel k env'
        | none => .error "arity:CALL"
      | "BRANCHIND" =>
        match ins[0]? with
        | some t => Flow.branchIndOp ctx env t
        | none => .error "arity:BRANCHIND"
      | "CALLIND" =>
        match ins[0]? with
        | some t => Flow.callIndOp env i t fun k env' => lowerFrom ctx ops fuel k env'
        | none => .error "arity:CALLIND"
      | "CALLOTHER" => Flow.callOtherOp ctx env i ins op.out fun k env' => lowerFrom ctx ops fuel k env'
      | "LOAD" =>
        match op.out, ins[1]? with
        | some o, some p => Memory.loadOp env o p fun env' => lowerFrom ctx ops fuel (i + 1) env'
        | _, _ => .error "arity:LOAD"
      | "STORE" =>
        match ins[1]?, ins[2]? with
        | some p, some v => Memory.storeOp env p v fun env' => lowerFrom ctx ops fuel (i + 1) env'
        | _, _ => .error "arity:STORE"
      | name => do
        match op.out with
        | none => .error s!"no-output:{name}"
        | some o =>
          let es ← ins.mapM (readVn env)
          let (val, rule) ← valueOp name ins es o.size
          let (e, cs, rs) ← writeVn env o val fun env' => lowerFrom ctx ops fuel (i + 1) env'
          .ok (e, cs, rule :: rs)

/-- The definitions of one instruction: its own, plus one per loop header (a backward branch inside the
instruction continues at the header's definition, which re-enters the ops from there). -/
def insnDecls (ctx0 : Ctx) (i : Insn) : R (List (DefId × DefDecl) × List Nat × List String) := do
  let env0 : Env := ["S", "self"]
  let headers := Flow.loopHeaders i.ops
  let loops : Std.HashMap Nat (DefId × List Vn) :=
    headers.foldl (fun m h => m.insert h (Flow.loopId i.addr h, Flow.liveUnique i.ops h)) {}
  let ctx := { ctx0 with loops := loops }
  let mk := fun (start : Nat) (env : Env) => lowerFrom ctx i.ops (i.ops.size + 2) start env
  let (body, calls0, rules0) ← mk 0 env0
  let mut defs : List (DefId × DefDecl) :=
    [(insnId i.addr, { params := 0, ty := fnTy, body := .fn .bytes fx .bytes body })]
  let mut calls := calls0
  let mut rules := rules0
  for h in headers do
    match loops[h]? with
    | some (d, live) =>
      let tys ← live.mapM fun v => do
        let w ← wOf v.size
        pure w.ty
      let envL := (live.reverse.flatMap fun v => [uname v, "self"]) ++ ["S", "self"]
      let (b, cs, rs) ← mk h envL
      let lty := Flow.loopTy tys
      defs := defs ++ [(d, { params := 0, ty := .arrow .bytes fx lty, body := .fn .bytes fx lty (Flow.fnWrap tys b) })]
      calls := cs ++ calls
      rules := rs ++ rules
    | none => pure ()
  .ok (defs, calls, rules)

/-- The translation of one function: its definitions and the call targets, or a refusal reason. `sections` and
`sectionBytes` are the image's section metadata and carried (`GPX2`) section bytes, threaded into every
instruction's `Ctx`; the switch scan (`Flow.switchDispatch`) reads jump-table entries from them here, where the
whole function's instruction list is in hand, and each instruction's `Ctx.switchTargets` carries its dispatch
(see the module header). `orphans` is the landable set outside this unit threaded into `Ctx.orphans` (for a
function, the successfully translated orphan-block instructions; for an orphan pseudo-function, the
successfully translated instructions outside the block): a branch or a switch dispatch landing on one of
those addresses continues at its definition, and no other outside address is landable. -/
def translateFn (entries callable : Std.HashSet Nat) (userops : Array (Nat × String))
    (sections : Array Section) (sectionBytes : Array String) (orphans : Std.HashSet Nat) (f : Func) :
    R (List (DefId × DefDecl) × List Nat × List String) := do
  let insns : Std.HashSet Nat := f.insns.foldl (fun s i => s.insert i.addr) {}
  if f.insns.isEmpty then throw "empty-function"
  let ctx0 : Ctx := { next := none, insns := insns, entries := entries, callable := callable, userops := userops, sections := sections, sectionBytes := sectionBytes, orphans := orphans, switchTargets := [] }
  let dispatch := Flow.switchDispatch ctx0 f
  let mut defs : List (DefId × DefDecl) := []
  let mut calls : List Nat := []
  let mut rules : List String := []
  for idx in [0:f.insns.size] do
    match f.insns[idx]? with
    | none => pure ()
    | some i =>
      let next := match f.insns[idx + 1]? with
        | some n => if n.addr == i.addr + i.len then some n.addr else none
        | none => none
      let ctx : Ctx := { ctx0 with next := next, switchTargets := (dispatch.find? (fun p => p.1 == i.addr)).map Prod.snd |>.getD [] }
      let (ds, cs, rs) ← insnDecls ctx i
      defs := ds.reverse ++ defs
      calls := cs ++ calls
      rules := rs ++ rules
  let entryDecl : DefDecl := { params := 0, ty := fnTy, body := .ref (insnId f.entry) [] }
  unless insns.contains f.entry do throw "entry-is-not-an-instruction"
  .ok ((fnId f.entry, entryDecl) :: defs.reverse, calls.eraseDups, rules.eraseDups)

/-- An orphan block as a `Func`-shaped record for `translateFn` (WG-6664): the pseudo-entry is the block's
first instruction, and callers drop the resulting `ghidra.fn:<start>` alias definition, because an orphan block
claims no function entry. Its instructions are translated exactly as a function's are. -/
def orphanFunc (b : OrphanBlock) : Func :=
  { entry := b.start, name := "orphan", thunk := false,
    body := b.insns.foldl (fun a i => a + i.len) 0, insns := b.insns }

/-- The instruction addresses of the listed functions whose entries are in `succ`. -/
def funcInsnAddrs (fs : List Func) (succ : Std.HashSet Nat) : Std.HashSet Nat :=
  fs.foldl (fun s f => if succ.contains f.entry then f.insns.foldl (fun s i => s.insert i.addr) s else s) {}

/-- The instruction addresses of the listed orphan blocks whose starts are in `succ`. -/
def orphanInsnAddrs (bs : List OrphanBlock) (succ : Std.HashSet Nat) : Std.HashSet Nat :=
  bs.foldl (fun s b => if succ.contains b.start then b.insns.foldl (fun s i => s.insert i.addr) s else s) {}

/-- The units a unit's translation outcome can depend on through the landable set (WG-6664): for every ram
`BRANCH`/`CBRANCH` target and const `BRANCHIND` target in the unit, and every target of its switch dispatches
enumerated under the all-candidate context `extra` (whose sequential prefix is a superset of the prefix under
any smaller landable set), the unit owning the target: `(start, true)` for an orphan block, `(entry, false)`
for a function. A target in no listed unit contributes nothing. This is an over-approximation by design
(reachability inside an instruction is not modelled): every way `translateFn`'s outcome can depend on the
landable set goes through `jumpTo` on such a target or through such an enumerated switch target - call targets
depend only on the callable set (fixed at all entries in `jointSucc`), fallthrough goes only to the unit's own
next instruction, and every other operation's refusal is independent of the landable set - so a unit depending
on no removed unit keeps the outcome of its last test when the landable sets shrink. -/
def unitDeps (orphanStartOf funcOwnerOf : Std.HashMap Nat Nat) (entries : Std.HashSet Nat)
    (userops : Array (Nat × String)) (sections : Array Section) (sectionBytes : Array String)
    (extra : Std.HashSet Nat) (f : Func) : List (Nat × Bool) :=
  let classify (t : Nat) : List (Nat × Bool) :=
    match orphanStartOf.get? t with
    | some st => [(st, true)]
    | none =>
      match funcOwnerOf.get? t with
      | some e => [(e, false)]
      | none => []
  let branchDeps : List (Nat × Bool) :=
    f.insns.foldl (fun acc i =>
      i.ops.foldl (fun acc op =>
        match op.name with
        | "BRANCH" | "CBRANCH" =>
          match op.ins[0]? with
          | some v => if v.space == .ram then classify v.off ++ acc else acc
          | none => acc
        | "BRANCHIND" =>
          match op.ins[0]? with
          | some v => if v.space == .const then classify v.off ++ acc else acc
          | none => acc
        | _ => acc) acc) []
  let own : Std.HashSet Nat := f.insns.foldl (fun s i => s.insert i.addr) {}
  let ctx : Ctx := { next := none, insns := own, entries := entries, callable := entries, userops := userops, sections := sections, sectionBytes := sectionBytes, orphans := extra, switchTargets := [] }
  let switchDeps : List (Nat × Bool) :=
    (Flow.switchDispatch ctx f).foldl (fun acc p => p.2.foldl (fun acc t => classify t ++ acc) acc) []
  branchDeps ++ switchDeps

/-- The surviving units depending on a failed unit (the dirty set of `jointLoop`). -/
def jointDependents (failF failO : Std.HashSet Nat)
    (funcUnits : List (Func × List (Nat × Bool))) (orphUnits : List (OrphanBlock × List (Nat × Bool)))
    (succF succO : Std.HashSet Nat) : Std.HashSet Nat × Std.HashSet Nat :=
  let hit (deps : List (Nat × Bool)) : Bool :=
    deps.any (fun d => if d.2 then failO.contains d.1 else failF.contains d.1)
  (funcUnits.foldl (fun s u => if succF.contains u.1.entry && hit u.2 then s.insert u.1.entry else s) {},
   orphUnits.foldl (fun s u => if succO.contains u.1.start && hit u.2 then s.insert u.1.start else s) {})

/-- The retranslating loop of `jointSucc`: `succF`/`succO` are the units surviving so far and `dirtyF`/`dirtyO`
the survivors depending on a unit removed at the last step. Each dirty unit is retranslated against the
landable sets of the survivors (`candO` for a function, `candO` plus the survivors' function instructions for
an orphan pseudo-function, both at the fixed callable set of all entries); failures are removed and their
surviving dependents become the next dirty set. A pass in which every dirty unit still translates ends the
loop, as does an empty dirty set. The fuel is the unit count plus one: every pass that recurses removes at
least one unit. -/
def jointLoop (entries : Std.HashSet Nat) (userops : Array (Nat × String))
    (sections : Array Section) (sectionBytes : Array String)
    (funcUnits : List (Func × List (Nat × Bool))) (orphUnits : List (OrphanBlock × List (Nat × Bool))) :
    Nat → Std.HashSet Nat → Std.HashSet Nat → Std.HashSet Nat → Std.HashSet Nat →
    Std.HashSet Nat × Std.HashSet Nat
  | 0, sF, sO, _, _ => (sF, sO)
  | fuel + 1, sF, sO, dF, dO =>
    if dF.isEmpty && dO.isEmpty then (sF, sO)
    else
      let candO := orphanInsnAddrs (orphUnits.map Prod.fst) sO
      let candAll := candO.union (funcInsnAddrs (funcUnits.map Prod.fst) sF)
      let failF : Std.HashSet Nat :=
        funcUnits.foldl (fun s u =>
          if dF.contains u.1.entry then
            match translateFn entries entries userops sections sectionBytes candO u.1 with
            | .ok _ => s
            | .error _ => s.insert u.1.entry
          else s) {}
      let failO : Std.HashSet Nat :=
        orphUnits.foldl (fun s u =>
          if dO.contains u.1.start then
            match translateFn entries entries userops sections sectionBytes candAll (orphanFunc u.1) with
            | .ok _ => s
            | .error _ => s.insert u.1.start
          else s) {}
      if failF.isEmpty && failO.isEmpty then (sF, sO)
      else
        let sF' : Std.HashSet Nat := failF.toList.foldl (fun s e => s.erase e) sF
        let sO' : Std.HashSet Nat := failO.toList.foldl (fun s e => s.erase e) sO
        let (dF', dO') := jointDependents failF failO funcUnits orphUnits sF' sO'
        jointLoop entries userops sections sectionBytes funcUnits orphUnits fuel sF' sO' dF' dO'

/-- The jointly successful functions and orphan blocks of a universe of units (WG-6664): the greatest fixpoint
of "translated against the survivors' instructions", computed dependency-pruned. The universe is the caller's
choice (the census passes the whole document; agreement passes the dependency closure of one case's root), and
`entries` is every exported function entry, used as the fixed callable set of every test translation. A
function's landable set outside itself is the surviving orphan instructions; an orphan pseudo-function's is
the surviving orphan and function instructions. Initially every unit is tested against all instructions of the
universe; a unit that refuses there refuses under every smaller landable set too (success is monotone in the
landable set at a fixed callable set: `jumpTo` acceptance and the switch prefix only grow with it), so it is
removed for good. Survivors depending on a removed unit (`unitDeps`) are retranslated against the shrunken
sets, repeatedly, until a dirty pass removes nothing. At that point every survivor translates against the
final landable sets: dirty survivors were tested in that last pass against exactly those sets, and every other
survivor was last tested against a superset of them and depends on no unit removed since that test (such a
dependency would have made it dirty), so by the completeness of `unitDeps` its outcome is unchanged. Hence a
dispatch or branch from a survivor lands only on an instruction of a survivor, whose definition the caller
assembles by retranslating the survivors (with the final callable set, which preserves success as the module
header states). Returns the surviving function entries and orphan block starts. -/
def jointSucc (entries : Std.HashSet Nat) (userops : Array (Nat × String))
    (sections : Array Section) (sectionBytes : Array String)
    (funcs : List Func) (orphans : List OrphanBlock) :
    Std.HashSet Nat × Std.HashSet Nat :=
  let orphanStartOf : Std.HashMap Nat Nat :=
    orphans.foldl (fun m b => b.insns.foldl (fun m i => m.insert i.addr b.start) m) {}
  let funcOwnerOf : Std.HashMap Nat Nat :=
    funcs.foldl (fun m f => f.insns.foldl (fun m i => m.insert i.addr f.entry) m) {}
  let allOrph : Std.HashSet Nat :=
    orphans.foldl (fun s b => b.insns.foldl (fun s i => s.insert i.addr) s) {}
  let allFuncIns : Std.HashSet Nat :=
    funcs.foldl (fun s f => f.insns.foldl (fun s i => s.insert i.addr) s) {}
  let allIns := allOrph.union allFuncIns
  let funcUnits := funcs.map (fun f =>
    (f, unitDeps orphanStartOf funcOwnerOf entries userops sections sectionBytes allOrph f))
  let orphUnits := orphans.map (fun b =>
    (b, unitDeps orphanStartOf funcOwnerOf entries userops sections sectionBytes allIns (orphanFunc b)))
  let succF : Std.HashSet Nat :=
    funcs.foldl (fun s f =>
      match translateFn entries entries userops sections sectionBytes allOrph f with
      | .ok _ => s.insert f.entry
      | .error _ => s) {}
  let succO : Std.HashSet Nat :=
    orphans.foldl (fun s b =>
      match translateFn entries entries userops sections sectionBytes allIns (orphanFunc b) with
      | .ok _ => s.insert b.start
      | .error _ => s) {}
  let failF0 : Std.HashSet Nat :=
    funcs.foldl (fun s f => if succF.contains f.entry then s else s.insert f.entry) {}
  let failO0 : Std.HashSet Nat :=
    orphans.foldl (fun s b => if succO.contains b.start then s else s.insert b.start) {}
  let (dF, dO) := jointDependents failF0 failO0 funcUnits orphUnits succF succO
  jointLoop entries userops sections sectionBytes funcUnits orphUnits
    (funcs.length + orphans.length + 1) succF succO dF dO

/-- A program over the given definitions and the layout. -/
def program (l : Layout) (defs : List (DefId × DefDecl)) : Program :=
  let m : Std.HashMap DefId DefDecl :=
    defs.foldl (fun (acc : Std.HashMap DefId DefDecl) p => acc.insert p.1 p.2) ({} : Std.HashMap DefId DefDecl) |>.insert offId (offDecl l)
  { type? := fun _ => none, eff? := fun e => if e == callEff then some callEffDecl else none, def? := fun d => m.get? d }

/-- Whether a definition's body has exactly its declared type under the program (the kernel's own checker). -/
def typeChecks (P : Program) (d : DefDecl) : Bool :=
  match Noema.Check.infer P [] [] d.body with
  | .ok τ => Ty.beq τ d.ty
  | .error _ => false

end GhidraPlugin.Translate
