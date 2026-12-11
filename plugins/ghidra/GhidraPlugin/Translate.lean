import GhidraPlugin.TranslateBase
import GhidraPlugin.TranslateInt
import GhidraPlugin.TranslateFloat
import GhidraPlugin.TranslateMemory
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
base the scan proved, while the computed target is an instruction of this function and carried bytes last
(fuel: the total carried entry bytes); it stops at the first entry failing either, and a runtime target past
the prefix fails as `dynamic-branch-target` rather than landing anywhere guessed. A dispatch is kept only
when its prefix is non-empty, so a switch whose first entry is no instruction of the function (the case bodies
Ghidra did not group into it) stays refused. A `GPX1` document carries no section bytes, finds no entry, and
every dispatch list is empty, so its translation is exactly as before. Pointer-slot contents are not read.

**Definitions.** One definition per instruction, `ghidra.insn:<address>`: it runs the instruction's operations and
continues with the next instruction (`app (ref ghidra.insn:<next>) S`), a branch target, or ends with `S` at a
`RETURN`. `CALL` applies the callee's definition `ghidra.fn:<entry>` to the state and continues; the return address
pushed and popped by the instruction's own P-code. An unconditional `BRANCH` to the entry of another function in
the export is a tail call: it applies that function's definition to the state and returns the result as this
function's result, with no continuation; in the second pass a target whose function was not translated is the
effect `ghidra.call` in tail position, named `effect:<target>` like a `CALL`. A branch to any other address
outside this function is refused (`branch-out-of-function:<target>`). A function `ghidra.fn:<entry>` is its first
instruction.

**Rules** (`ghidra-pcode.<rule>`): `copy`, `int`, `bool`, `compare`, `shift`, `carry`, `convert` (zext, sext, piece,
subpiece), `popcount`, `float`, `memory` (load, store), `flow` (branch, cbranch, call, return, a `BRANCHIND`
whose target varnode is a constant, and a switch-table `BRANCHIND` dispatched over its enumerated targets,
above), `lock` (a `LOCK`/`UNLOCK` `CALLOTHER` dropped as a sequential no-op, above).

**Split (WG-6658).** This module is the assembly: it matches each operation, supplies the continuation or the
`lower` recursion to the family handler, and builds the per-instruction and per-function definitions and the
program. The handlers live one family per module, each moved verbatim: the integer value operations in
`GhidraPlugin.TranslateInt`, the float value operations in `GhidraPlugin.TranslateFloat`, `LOAD`/`STORE` in
`GhidraPlugin.TranslateMemory`, and the control-flow operations in `GhidraPlugin.TranslateFlow`. The definitions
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
      | "CALLOTHER" => Flow.callOtherOp ctx env i ins[0]? fun k env' => lowerFrom ctx ops fuel k env'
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

/-- The definition of one instruction. -/
def insnDecl (ctx : Ctx) (i : Insn) : R (DefDecl × List Nat × List String) := do
  let env0 : Env := ["S", "self"]
  let (body, calls, rules) ← lowerFrom ctx i.ops (i.ops.size + 2) 0 env0
  .ok ({ params := 0, ty := fnTy, body := .fn .bytes fx .bytes body }, calls, rules)

/-- The translation of one function: its definitions and the call targets, or a refusal reason. `sections` and
`sectionBytes` are the image's section metadata and carried (`GPX2`) section bytes, threaded into every
instruction's `Ctx`; the switch scan (`Flow.switchDispatch`) reads jump-table entries from them here, where the
whole function's instruction list is in hand, and each instruction's `Ctx.switchTargets` carries its dispatch
(see the module header). -/
def translateFn (entries callable : Std.HashSet Nat) (userops : Array (Nat × String))
    (sections : Array Section) (sectionBytes : Array String) (f : Func) :
    R (List (DefId × DefDecl) × List Nat × List String) := do
  let insns : Std.HashSet Nat := f.insns.foldl (fun s i => s.insert i.addr) {}
  if f.insns.isEmpty then throw "empty-function"
  let ctx0 : Ctx := { next := none, insns := insns, entries := entries, callable := callable, userops := userops, sections := sections, sectionBytes := sectionBytes, switchTargets := [] }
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
      let (d, cs, rs) ← insnDecl ctx i
      defs := (insnId i.addr, d) :: defs
      calls := cs ++ calls
      rules := rs ++ rules
  let entryDecl : DefDecl := { params := 0, ty := fnTy, body := .ref (insnId f.entry) [] }
  unless insns.contains f.entry do throw "entry-is-not-an-instruction"
  .ok ((fnId f.entry, entryDecl) :: defs.reverse, calls.eraseDups, rules.eraseDups)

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
