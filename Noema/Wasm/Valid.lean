import Noema.Wasm.Syntax
/-!
# Validation of Wasm modules (backend subset)

`validate m : List Diag` returns every diagnostic found (empty = valid).  It follows
the validation algorithm of the WebAssembly specification (appendix "Validation
Algorithm"): an operand stack of possibly-unknown value types and a stack of
control frames, with the stack-polymorphic rule after `unreachable`, `br` and
`return`.  The flat instruction representation is checked for proper nesting of
`block`/`loop`/`if`/`else`/`end` at the same time.

Module-level checks: type indices of imports and functions, at most one result per
function type, export indices and unique export names, element segments (table
present, function indices valid, segment inside the initial table size), data
segments (memory present, segment inside the initial memory size), global
initialisers of the declared type, and limits with `min ≤ max`.

Checked by `#guard` on every generated module (`Noema.Wasm.Diff`); no soundness
theorem connects validation to the interpreter (the interpreter is total and traps
on any ill-formed situation instead).
-/
namespace Noema.Wasm

/-- A diagnostic: `func` is the index of the defined function (not counting imports)
when the problem is in a function body, `pc` the instruction position. -/
structure Diag where
  func : Option Nat
  pc : Nat
  msg : String
  deriving DecidableEq, Repr, Inhabited

namespace Valid

structure Ctrl where
  isLoop : Bool
  isIf : Bool
  sawElse : Bool
  results : List ValType
  height : Nat
  unreachable : Bool
  deriving Inhabited

structure VSt where
  opds : List (Option ValType)
  ctrls : List Ctrl
  deriving Inhabited

abbrev VM := StateT VSt (Except String)

def err {α : Type} (m : String) : VM α := throw m

def pushOpd (t : Option ValType) : VM Unit := modify fun s => { s with opds := t :: s.opds }

def pushVals (ts : List ValType) : VM Unit := ts.forM fun t => pushOpd (some t)

def popOpd : VM (Option ValType) := do
  let s ← get
  match s.ctrls with
  | [] => err "no control frame"
  | c :: _ =>
    if s.opds.length = c.height then
      if c.unreachable then pure none else err "operand stack underflow"
    else
      match s.opds with
      | [] => err "operand stack underflow"
      | t :: rest => do set { s with opds := rest }; pure t

def popExpect (t : ValType) : VM Unit := do
  let a ← popOpd
  match a with
  | none => pure ()
  | some a' => if a' = t then pure () else err s!"type mismatch: expected {repr t}, found {repr a'}"

/-- Pop the types `ts` (the last one is on top). -/
def popVals (ts : List ValType) : VM Unit := ts.reverse.forM popExpect

def pushCtrl (isLoop isIf sawElse : Bool) (results : List ValType) : VM Unit :=
  modify fun s => { s with ctrls := ⟨isLoop, isIf, sawElse, results, s.opds.length, false⟩ :: s.ctrls }

def popCtrl : VM Ctrl := do
  let s ← get
  match s.ctrls with
  | [] => err "control stack underflow"
  | c :: _ =>
    popVals c.results
    let s' ← get
    if s'.opds.length = c.height then do
      set { s' with ctrls := s'.ctrls.drop 1 }
      pure c
    else err "values remaining on the stack at the end of a block"

def Ctrl.labelTypes (c : Ctrl) : List ValType := if c.isLoop then [] else c.results

def markUnreachable : VM Unit := modify fun s =>
  match s.ctrls with
  | [] => s
  | c :: cs => { opds := s.opds.drop (s.opds.length - c.height), ctrls := { c with unreachable := true } :: cs }

def labelAt (l : Nat) : VM Ctrl := do
  let s ← get
  match s.ctrls[l]? with
  | some c => pure c
  | none => err s!"branch depth {l} out of range"

/-- Static context of a function body. -/
structure Ctx where
  m : Module
  locals : List ValType
  results : List ValType

def needMem (c : Ctx) : VM Unit := if c.m.mem.isSome then pure () else err "no memory"

def load (c : Ctx) (t : ValType) : VM Unit := do needMem c; popExpect .i32; pushOpd (some t)
def store (c : Ctx) (t : ValType) : VM Unit := do needMem c; popExpect t; popExpect .i32

def checkInstr (c : Ctx) : Instr → VM Unit
  | .unreachable => markUnreachable
  | .nop => pure ()
  | .block bt => pushCtrl false false false bt.results
  | .loop bt => pushCtrl true false false bt.results
  | .if_ bt => do popExpect .i32; pushCtrl false true false bt.results
  | .else_ => do
    let f ← popCtrl
    if f.isIf && !f.sawElse then pushCtrl false true true f.results
    else err "else without matching if"
  | .end_ => do
    let s ← get
    if s.ctrls.length < 2 then err "unmatched end"
    else do
      let f ← popCtrl
      if f.isIf && !f.sawElse && !f.results.isEmpty then err "if without else must not produce a value"
      else pushVals f.results
  | .br l => do
    let f ← labelAt l
    popVals f.labelTypes
    markUnreachable
  | .brIf l => do
    popExpect .i32
    let f ← labelAt l
    popVals f.labelTypes
    pushVals f.labelTypes
  | .return_ => do popVals c.results; markUnreachable
  | .call f =>
    match c.m.funcType? f with
    | some ft => do popVals ft.params; pushVals ft.results
    | none => err s!"unknown function {f}"
  | .callIndirect ty =>
    if c.m.table.isNone then err "call_indirect without a table"
    else match c.m.types[ty]? with
      | some ft => do popExpect .i32; popVals ft.params; pushVals ft.results
      | none => err s!"unknown type {ty}"
  | .drop => do let _ ← popOpd; pure ()
  | .select => do
    popExpect .i32
    let t1 ← popOpd
    let t2 ← popOpd
    match t1, t2 with
    | some a, some b => if a = b then pushOpd (some a) else err "select operands differ"
    | some a, none => pushOpd (some a)
    | none, b => pushOpd b
  | .localGet i =>
    match c.locals[i]? with
    | some t => pushOpd (some t)
    | none => err s!"unknown local {i}"
  | .localSet i =>
    match c.locals[i]? with
    | some t => popExpect t
    | none => err s!"unknown local {i}"
  | .localTee i =>
    match c.locals[i]? with
    | some t => do popExpect t; pushOpd (some t)
    | none => err s!"unknown local {i}"
  | .globalGet i =>
    match c.m.globals[i]? with
    | some g => pushOpd (some g.ty)
    | none => err s!"unknown global {i}"
  | .globalSet i =>
    match c.m.globals[i]? with
    | some g => if g.mutable then popExpect g.ty else err s!"global {i} is immutable"
    | none => err s!"unknown global {i}"
  | .i32Load _ => load c .i32
  | .i64Load _ => load c .i64
  | .i32Load8u _ => load c .i32
  | .i32Load16u _ => load c .i32
  | .i32Store _ => store c .i32
  | .i64Store _ => store c .i64
  | .i32Store8 _ => store c .i32
  | .i32Store16 _ => store c .i32
  | .memorySize => do needMem c; pushOpd (some .i32)
  | .memoryGrow => do needMem c; popExpect .i32; pushOpd (some .i32)
  | .i32Const _ => pushOpd (some .i32)
  | .i64Const _ => pushOpd (some .i64)
  | .i32Eqz => do popExpect .i32; pushOpd (some .i32)
  | .i64Eqz => do popExpect .i64; pushOpd (some .i32)
  | .i32Rel _ => do popExpect .i32; popExpect .i32; pushOpd (some .i32)
  | .i64Rel _ => do popExpect .i64; popExpect .i64; pushOpd (some .i32)
  | .i32Bin _ => do popExpect .i32; popExpect .i32; pushOpd (some .i32)
  | .i64Bin _ => do popExpect .i64; popExpect .i64; pushOpd (some .i64)
  | .i32WrapI64 => do popExpect .i64; pushOpd (some .i32)
  | .i64ExtendI32s => do popExpect .i32; pushOpd (some .i64)
  | .i64ExtendI32u => do popExpect .i32; pushOpd (some .i64)
  | .f32Const _ => pushOpd (some .f32)
  | .f64Const _ => pushOpd (some .f64)
  | .f32Rel _ => do popExpect .f32; popExpect .f32; pushOpd (some .i32)
  | .f64Rel _ => do popExpect .f64; popExpect .f64; pushOpd (some .i32)
  | .f32Un _ => do popExpect .f32; pushOpd (some .f32)
  | .f64Un _ => do popExpect .f64; pushOpd (some .f64)
  | .f32Bin _ => do popExpect .f32; popExpect .f32; pushOpd (some .f32)
  | .f64Bin _ => do popExpect .f64; popExpect .f64; pushOpd (some .f64)
  | .f32ConvertI64s => do popExpect .i64; pushOpd (some .f32)
  | .f64ConvertI64s => do popExpect .i64; pushOpd (some .f64)
  | .f32DemoteF64 => do popExpect .f64; pushOpd (some .f32)
  | .f64PromoteF32 => do popExpect .f32; pushOpd (some .f64)
  | .i32ReinterpretF32 => do popExpect .f32; pushOpd (some .i32)
  | .i64ReinterpretF64 => do popExpect .f64; pushOpd (some .i64)
  | .f32ReinterpretI32 => do popExpect .i32; pushOpd (some .f32)
  | .f64ReinterpretI64 => do popExpect .i64; pushOpd (some .f64)
  | .i32TruncSatF64 _ => do popExpect .f64; pushOpd (some .i32)
  | .i64TruncSatF64 _ => do popExpect .f64; pushOpd (some .i64)

/-- Check a body; on the first error return its position and message. -/
def checkBody (c : Ctx) : List Instr → Nat → VSt → Option (Nat × String)
  | [], pc, s =>
    match (do
      let _ ← popCtrl
      let s' ← get
      if s'.ctrls.isEmpty then pure () else err "unclosed block at the end of the body" : VM Unit).run s with
    | .ok _ => none
    | .error m => some (pc, m)
  | i :: is, pc, s =>
    match (checkInstr c i).run s with
    | .ok ((), s') => checkBody c is (pc + 1) s'
    | .error m => some (pc, m)

def checkFunc (m : Module) (idx : Nat) (f : Func) : List Diag :=
  match m.types[f.typeIdx]? with
  | none => [⟨some idx, 0, s!"unknown type {f.typeIdx}"⟩]
  | some ft =>
    let c : Ctx := ⟨m, ft.params ++ f.locals, ft.results⟩
    match checkBody c f.body 0 ⟨[], [⟨false, false, false, ft.results, 0, false⟩]⟩ with
    | none => []
    | some (pc, msg) => [⟨some idx, pc, msg⟩]

def modDiag (msg : String) : Diag := ⟨none, 0, msg⟩

def checkLimits (what : String) (l : Limits) : List Diag :=
  match l.max with
  | some mx => if l.min ≤ mx then [] else [modDiag s!"{what}: min exceeds max"]
  | none => []

def dupNames : List String → List String
  | [] => []
  | n :: ns => (if n ∈ ns then [n] else []) ++ dupNames ns

def enumFrom {α : Type} : Nat → List α → List (Nat × α)
  | _, [] => []
  | i, x :: xs => (i, x) :: enumFrom (i + 1) xs

end Valid

open Valid in
/-- All diagnostics of a module; `[]` means the module is valid. -/
def validate (m : Module) : List Diag :=
  let typeDiags := (enumFrom 0 m.types).flatMap fun (i, t) =>
    if t.results.length ≤ 1 then [] else [modDiag s!"type {i}: more than one result"]
  let importDiags := m.imports.flatMap fun i =>
    if i.typeIdx < m.types.length then [] else [modDiag s!"import {i.fullName}: unknown type"]
  let funcDiags := (enumFrom 0 m.funcs).flatMap fun (i, f) => checkFunc m i f
  let limitDiags := (m.table.toList.flatMap (checkLimits "table")) ++ (m.mem.toList.flatMap (checkLimits "memory"))
  let globalDiags := (enumFrom 0 m.globals).flatMap fun (i, g) =>
    if g.init.type = g.ty then [] else [modDiag s!"global {i}: initialiser type mismatch"]
  let exportDiags := (m.exports.flatMap fun e =>
    let ok : Bool := match e.kind with
      | .func => decide (e.idx < m.numFuncs)
      | .table => e.idx == 0 && m.table.isSome
      | .mem => e.idx == 0 && m.mem.isSome
      | .global => decide (e.idx < m.globals.length)
    if ok then [] else [modDiag s!"export {e.name}: index out of range"]) ++
    (dupNames (m.exports.map Export.name)).map fun n => modDiag s!"duplicate export {n}"
  let elemDiags := m.elems.flatMap fun e =>
    match m.table with
    | none => [modDiag "element segment without a table"]
    | some t =>
      (if e.offset + e.funcs.length ≤ t.min then [] else [modDiag "element segment out of table bounds"]) ++
      (if e.funcs.all (· < m.numFuncs) then [] else [modDiag "element segment: unknown function"])
  let dataDiags := m.datas.flatMap fun d =>
    match m.mem with
    | none => [modDiag "data segment without a memory"]
    | some l => if d.offset + d.bytes.length ≤ l.min * pageSize then [] else [modDiag "data segment out of memory bounds"]
  typeDiags ++ importDiags ++ funcDiags ++ limitDiags ++ globalDiags ++ exportDiags ++ elemDiags ++ dataDiags

/-! ## Checks -/

private def okMod : Module where
  types := [⟨[.i32], [.i32]⟩]
  funcs := [⟨0, [.i64], [.localGet 0, .block (.val .i32), .i32Const 1, .end_, .i32Bin .add,
    .localGet 0, .if_ (.val .i32), .i32Const 2, .else_, .i32Const 3, .end_, .i32Bin .mul,
    .loop .empty, .br 0, .end_]⟩]
  exports := [⟨"f", .func, 0⟩]

#guard validate okMod = []
#guard (validate { okMod with funcs := [⟨0, [], [.i64Const 1]⟩] }).length = 1
#guard (validate { okMod with funcs := [⟨0, [], [.block .empty, .i32Const 1]⟩] }).length = 1
#guard (validate { okMod with funcs := [⟨0, [], [.i32Const 1, .end_]⟩] }).length = 1
#guard validate { okMod with funcs := [⟨0, [], [.unreachable, .i64Bin .add, .drop]⟩] } = []
#guard (validate { okMod with funcs := [⟨0, [], [.localGet 0, .call 5]⟩] }).length = 1
#guard (validate { okMod with exports := [⟨"f", .func, 3⟩] }).length = 1
#guard validate { okMod with funcs := [⟨0, [.f32, .f64], [.localGet 0, .f32ReinterpretI32, .f32Const 0, .f32Bin .add,
  .f32Un .sqrt, .i32ReinterpretF32, .localGet 2, .f64Un .abs, .f64Const 1, .f64Rel .lt, .i32Bin .add,
  .f32Const 2, .f64PromoteF32, .i64TruncSatF64 true, .i32WrapI64, .i32Bin .add]⟩] } = []
#guard (validate { okMod with funcs := [⟨0, [], [.localGet 0, .f64ReinterpretI64]⟩] }).length = 1
#guard (validate { okMod with funcs := [⟨0, [], [.f32Const 0, .f64Const 0, .f32Bin .add, .i32ReinterpretF32]⟩] }).length = 1

end Noema.Wasm
