import Noema.Wasm.Valid
import Noema.Core.Num
/-!
# A fueled, total interpreter for the Wasm subset, with default-deny imports

* `instantiate m env : Except InstErr Inst` — **default deny**: `env` is the list of
  granted import names (`module.name`); if the module imports anything not in `env`,
  instantiation fails closed with `InstErr.ungrantedImport name` *before* anything
  else is looked at (`instantiate_ungranted`).  Then the module is validated
  (`Noema.Wasm.validate`), block structure is precomputed, memory is allocated with
  its data segments, the table is filled from its element segments.
* `invoke inst fname args fuel : Outcome` runs an exported function for at most
  `fuel` instructions.  Outcomes: `value` (results and the final instance, whose
  memory holds any boxed data the results point to), `trap msg` (with the instance
  at the trap), `hostCall name args k` (the program called the imported function
  `name`; `resume k results fuel` continues it), `exhausted k` (resumable with
  `resume k [] fuel`).

**Host calls are only possible through granted imports.**  A call (direct or
indirect) of a function index below the number of imports is the only way the
machine yields `hostCall`; the step function returns the import as an index of type
`Fin imports.size`, so the reported name is always one of the instance's imports
(`run_hostCall`), and those are all granted (`instantiate_granted`).  Hence
`invoke_hostCall_granted`, and with the empty environment no host call ever happens
(`invoke_no_hostCall_empty`, `resume_no_hostCall_empty`), in particular for every
module without imports (`invoke_no_hostCall_of_no_imports`).

Resource limits: memory grows at most to the module's declared maximum and never
beyond `maxPagesLimit` pages; call depth is bounded only by fuel.
-/
namespace Noema.Wasm

/-! ## Static instance data -/

structure FuncInfo where
  typeIdx : Nat
  nParams : Nat
  arity : Nat
  localsInit : Array Val
  code : Array Instr
  /-- For an opener (`block`/`loop`/`if_`) and for `else_`: position of the matching `end_`. -/
  ends : Array Nat
  /-- For an `if_`: position of its `else_`, if any. -/
  elses : Array (Option Nat)
  deriving Inhabited

structure ImportInfo where
  name : String
  typeIdx : Nat
  nParams : Nat
  deriving Inhabited

structure Static where
  types : Array FuncType
  imports : Array ImportInfo
  funcs : Array FuncInfo
  table : Array (Option Nat)
  exports : List Export
  maxPages : Nat
  deriving Inhabited

structure Store where
  mem : ByteArray
  globals : Array Val
  deriving Inhabited

structure Inst where
  static : Static
  store : Store
  deriving Inhabited

structure Label where
  arity : Nat
  target : Nat
  height : Nat
  deriving Inhabited

structure Frame where
  fn : Nat
  locals : Array Val
  pc : Nat
  labels : List Label
  height : Nat
  arity : Nat
  deriving Inhabited

structure MState where
  store : Store
  stack : Array Val
  frames : List Frame
  deriving Inhabited

/-- A suspended computation (after a host call or fuel exhaustion). -/
structure Cont where
  static : Static
  st : MState
  deriving Inhabited

inductive Outcome where
  | value (vs : List Val) (inst : Inst)
  | trap (msg : String) (inst : Inst)
  | hostCall (imp : String) (args : List Val) (k : Cont)
  | exhausted (k : Cont)
  deriving Inhabited

/-- Granted import names (`module.name`).  Everything not listed is denied. -/
abbrev ImportEnv := List String

inductive InstErr where
  | ungrantedImport (name : String)
  | invalid (diags : List Diag)
  | malformed (why : String)
  deriving Repr, DecidableEq, Inhabited

/-! ## Numeric operations -/

def toSigned (w a : Nat) : Int := if a < 2 ^ (w - 1) then a else (a : Int) - 2 ^ w
def wrapInt (w : Nat) (x : Int) : Nat := (x % (2 ^ w : Nat)).toNat

def binOpN (w : Nat) (op : IBinOp) (a b : Nat) : Except String Nat :=
  let m := 2 ^ w
  match op with
  | .add => .ok ((a + b) % m)
  | .sub => .ok ((a + m - b % m) % m)
  | .mul => .ok ((a * b) % m)
  | .divU => if b = 0 then .error "integer divide by zero" else .ok (a / b)
  | .remU => if b = 0 then .error "integer divide by zero" else .ok (a % b)
  | .divS =>
    if b = 0 then .error "integer divide by zero"
    else if toSigned w a = -(2 ^ (w - 1) : Nat) ∧ toSigned w b = -1 then .error "integer overflow"
    else .ok (wrapInt w (Int.tdiv (toSigned w a) (toSigned w b)))
  | .remS =>
    if b = 0 then .error "integer divide by zero"
    else .ok (wrapInt w (Int.tmod (toSigned w a) (toSigned w b)))
  | .and => .ok (a &&& b)
  | .or => .ok (a ||| b)
  | .xor => .ok (a ^^^ b)
  | .shl => .ok ((a * 2 ^ (b % w)) % m)
  | .shrU => .ok (a / 2 ^ (b % w))
  | .shrS => .ok (wrapInt w (toSigned w a / (2 ^ (b % w) : Nat)))

def relOpN (w : Nat) (op : IRelOp) (a b : Nat) : Bool :=
  match op with
  | .eq => a == b
  | .ne => a != b
  | .ltU => decide (a < b)
  | .gtU => decide (a > b)
  | .leU => decide (a ≤ b)
  | .geU => decide (a ≥ b)
  | .ltS => decide (toSigned w a < toSigned w b)
  | .gtS => decide (toSigned w a > toSigned w b)
  | .leS => decide (toSigned w a ≤ toSigned w b)
  | .geS => decide (toSigned w a ≥ toSigned w b)

def boolVal (b : Bool) : Val := .i32 (if b then 1 else 0)

/-! ## Floating-point semantics

Finite results, infinities and zeros are the correctly rounded (nearest, ties to
even) IEEE-754 results, computed with the kernel's exact softfloat
(`Noema.FFmt`), whose non-NaN results were cross-checked against hardware.  The
WebAssembly specification leaves the *payload and sign of a NaN result*
nondeterministic (any arithmetic NaN is allowed).  This interpreter makes a fixed,
legal choice that deliberately differs from the kernel's x86-SSE policy
(`Noema.Core.Num`), so that every place where generated code relies on the
engine's NaN choice shows up as a differential disagreement:

* an arithmetic result that is a NaN is the **positive canonical NaN** (`0x7FC00000`
  / `0x7FF8000000000000`) when no operand is a NaN (the kernel gives the *negative*
  default NaN), and the **last** NaN operand, quieted, otherwise (the kernel gives
  the *first*);
* `promote` / `demote` of a NaN give the positive canonical NaN (the kernel keeps
  sign and payload);
* `abs`, `neg` and `reinterpret` only change or keep bits (deterministic in the
  specification).
-/

/-- The positive canonical NaN of a format. -/
def fCanonNaN (f : FFmt) : Nat := f.expMax * f.hidden + f.quietBit

/-- The interpreter's NaN choice for the operands `xs` (see above). -/
def fNanOf (f : FFmt) (xs : List Nat) : Nat :=
  match (xs.filter f.isNaN).getLast? with
  | some x => f.quiet x
  | none => fCanonNaN f

def fBinSem (f : FFmt) (op : FBinOp) (x y : Nat) : Nat :=
  let r := match op with
    | .add => f.add x y
    | .sub => f.sub x y
    | .mul => f.mul x y
    | .div => f.div x y
  if f.isNaN x || f.isNaN y || f.isNaN r then fNanOf f [x, y] else r

def fUnSem (f : FFmt) (op : FUnOp) (x : Nat) : Nat :=
  match op with
  | .abs => f.abs x
  | .neg => f.neg x
  | .sqrt =>
    let r := f.sqrt x
    if f.isNaN x || f.isNaN r then fNanOf f [x] else r

def fRelSem (f : FFmt) (op : FRelOp) (x y : Nat) : Bool :=
  match op with
  | .eq => f.cmp .eq x y
  | .ne => f.cmp .ne x y
  | .lt => f.cmp .lt x y
  | .gt => f.cmp .gt x y
  | .le => f.cmp .le x y
  | .ge => f.cmp .ge x y

def fPromoteSem (x : Nat) : Nat := if FFmt.f32.isNaN x then fCanonNaN FFmt.f64 else FFmt.ext x
def fDemoteSem (x : Nat) : Nat := if FFmt.f64.isNaN x then fCanonNaN FFmt.f32 else FFmt.trunc x

/-- `iNN.trunc_sat_f64_{s,u}` as a bit pattern of `bits` bits. -/
def fTruncSatSem (signed : Bool) (bits : Nat) (x : Nat) : Nat :=
  let w : IntWidth := if bits = 32 then (if signed then .i32 else .u32) else (if signed then .i64 else .u64)
  FFmt.f64.toIntSat w x

/-! ## Memory -/

def mget (mem : ByteArray) (i : Nat) : UInt8 := if h : i < mem.size then mem[i] else 0
def mset (mem : ByteArray) (i : Nat) (b : UInt8) : ByteArray := if h : i < mem.size then mem.set i b h else mem

def readLEAux (mem : ByteArray) (a : Nat) : Nat → Nat
  | 0 => 0
  | k + 1 => (mget mem a).toNat + 256 * readLEAux mem (a + 1) k

def readLE (mem : ByteArray) (a n : Nat) : Option Nat :=
  if a + n ≤ mem.size then some (readLEAux mem a n) else none

def writeLEAux (mem : ByteArray) (a v : Nat) : Nat → ByteArray
  | 0 => mem
  | k + 1 => writeLEAux (mset mem a (v % 256).toUInt8) (a + 1) (v / 256) k

def writeLE (mem : ByteArray) (a n v : Nat) : Option ByteArray :=
  if a + n ≤ mem.size then some (writeLEAux mem a v n) else none

def zeroBytes (n : Nat) : ByteArray := ⟨Array.replicate n 0⟩

/-! ## Stack helpers -/

def popVal (stk : Array Val) : Option (Val × Array Val) :=
  match stk.back? with
  | some v => some (v, stk.pop)
  | none => none

/-- Split off the top `n` values (bottom first). -/
def popN (stk : Array Val) (n : Nat) : Option (List Val × Array Val) :=
  if n ≤ stk.size then some ((stk.extract (stk.size - n) stk.size).toList, stk.extract 0 (stk.size - n))
  else none

/-! ## The step function -/

inductive StepRes (n : Nat) where
  | next (st : MState)
  | done (vs : List Val) (store : Store)
  | trap (msg : String) (store : Store)
  /-- Call of import `i` (an index into the instance's imports). -/
  | hostCall (i : Fin n) (args : List Val) (st : MState)

def maxPagesLimit : Nat := 4096

def Static.funcType? (s : Static) (f : Nat) : Option FuncType :=
  if f < s.imports.size then
    match s.imports[f]? with
    | some i => s.types[i.typeIdx]?
    | none => none
  else
    match s.funcs[f - s.imports.size]? with
    | some fi => s.types[fi.typeIdx]?
    | none => none

section
variable {n : Nat}

def retFrom (st : MState) (fr : Frame) (rest : List Frame) : StepRes n :=
  if fr.arity + fr.height ≤ st.stack.size then
    let res := st.stack.extract (st.stack.size - fr.arity) st.stack.size
    let stack := st.stack.extract 0 fr.height ++ res
    match rest with
    | [] => .done stack.toList st.store
    | _ => .next { st with stack, frames := rest }
  else .trap "stack underflow" st.store

def branch (st : MState) (fr : Frame) (rest : List Frame) (l : Nat) : StepRes n :=
  match fr.labels[l]? with
  | some lab =>
    if lab.arity + lab.height ≤ st.stack.size then
      let vals := st.stack.extract (st.stack.size - lab.arity) st.stack.size
      .next { st with
        stack := st.stack.extract 0 lab.height ++ vals,
        frames := { fr with labels := fr.labels.drop (l + 1), pc := lab.target } :: rest }
    else .trap "stack underflow" st.store
  | none => if l = fr.labels.length then retFrom st fr rest else .trap "invalid branch depth" st.store

/-- Continue in the current frame at the next instruction with a new stack. -/
def adv (st : MState) (fr : Frame) (rest : List Frame) (stack : Array Val) : StepRes n :=
  .next { st with stack, frames := { fr with pc := fr.pc + 1 } :: rest }

def un32 (st : MState) (fr : Frame) (rest : List Frame) (f : UInt32 → Val) : StepRes n :=
  match popVal st.stack with
  | some (.i32 a, stk) => adv st fr rest (stk.push (f a))
  | _ => .trap "type mismatch" st.store

def un64 (st : MState) (fr : Frame) (rest : List Frame) (f : UInt64 → Val) : StepRes n :=
  match popVal st.stack with
  | some (.i64 a, stk) => adv st fr rest (stk.push (f a))
  | _ => .trap "type mismatch" st.store

def bin32 (st : MState) (fr : Frame) (rest : List Frame) (f : Nat → Nat → Except String Val) : StepRes n :=
  match popVal st.stack with
  | some (.i32 b, stk) =>
    match popVal stk with
    | some (.i32 a, stk') =>
      match f a.toNat b.toNat with
      | .ok v => adv st fr rest (stk'.push v)
      | .error m => .trap m st.store
    | _ => .trap "type mismatch" st.store
  | _ => .trap "type mismatch" st.store

def bin64 (st : MState) (fr : Frame) (rest : List Frame) (f : Nat → Nat → Except String Val) : StepRes n :=
  match popVal st.stack with
  | some (.i64 b, stk) =>
    match popVal stk with
    | some (.i64 a, stk') =>
      match f a.toNat b.toNat with
      | .ok v => adv st fr rest (stk'.push v)
      | .error m => .trap m st.store
    | _ => .trap "type mismatch" st.store
  | _ => .trap "type mismatch" st.store

def unF32 (st : MState) (fr : Frame) (rest : List Frame) (f : UInt32 → Val) : StepRes n :=
  match popVal st.stack with
  | some (.f32 a, stk) => adv st fr rest (stk.push (f a))
  | _ => .trap "type mismatch" st.store

def unF64 (st : MState) (fr : Frame) (rest : List Frame) (f : UInt64 → Val) : StepRes n :=
  match popVal st.stack with
  | some (.f64 a, stk) => adv st fr rest (stk.push (f a))
  | _ => .trap "type mismatch" st.store

def binF32 (st : MState) (fr : Frame) (rest : List Frame) (f : Nat → Nat → Val) : StepRes n :=
  match popVal st.stack with
  | some (.f32 b, stk) =>
    match popVal stk with
    | some (.f32 a, stk') => adv st fr rest (stk'.push (f a.toNat b.toNat))
    | _ => .trap "type mismatch" st.store
  | _ => .trap "type mismatch" st.store

def binF64 (st : MState) (fr : Frame) (rest : List Frame) (f : Nat → Nat → Val) : StepRes n :=
  match popVal st.stack with
  | some (.f64 b, stk) =>
    match popVal stk with
    | some (.f64 a, stk') => adv st fr rest (stk'.push (f a.toNat b.toNat))
    | _ => .trap "type mismatch" st.store
  | _ => .trap "type mismatch" st.store

def loadOp (st : MState) (fr : Frame) (rest : List Frame) (off width : Nat) (mk : Nat → Val) : StepRes n :=
  match popVal st.stack with
  | some (.i32 a, stk) =>
    match readLE st.store.mem (a.toNat + off) width with
    | some v => adv st fr rest (stk.push (mk v))
    | none => .trap "out of bounds memory access" st.store
  | _ => .trap "type mismatch" st.store

def storeOp (st : MState) (fr : Frame) (rest : List Frame) (off width : Nat) (get : Val → Option Nat) : StepRes n :=
  match popVal st.stack with
  | some (v, stk) =>
    match get v, popVal stk with
    | some x, some (.i32 a, stk') =>
      match writeLE st.store.mem (a.toNat + off) width (x % 2 ^ (8 * width)) with
      | some mem => .next { st with
          store := { st.store with mem := mem }, stack := stk',
          frames := { fr with pc := fr.pc + 1 } :: rest }
      | none => .trap "out of bounds memory access" st.store
    | _, _ => .trap "type mismatch" st.store
  | none => .trap "type mismatch" st.store

end

def getI32 : Val → Option Nat | .i32 v => some v.toNat | _ => none
def getI64 : Val → Option Nat | .i64 v => some v.toNat | _ => none

/-- Call function index `f` (imports first).  The caller's frame has already been
advanced past the call. -/
def callFn (s : Static) (st : MState) (fr : Frame) (rest : List Frame) (f : Nat) : StepRes s.imports.size :=
  let caller := { fr with pc := fr.pc + 1 }
  if h : f < s.imports.size then
    let imp := s.imports[f]
    match popN st.stack imp.nParams with
    | some (args, stk) => .hostCall ⟨f, h⟩ args { st with stack := stk, frames := caller :: rest }
    | none => .trap "stack underflow" st.store
  else
    match s.funcs[f - s.imports.size]? with
    | some fi =>
      match popN st.stack fi.nParams with
      | some (args, stk) =>
        .next { st with
          stack := stk,
          frames := ⟨f - s.imports.size, args.toArray ++ fi.localsInit, 0, [], stk.size, fi.arity⟩ :: caller :: rest }
      | none => .trap "stack underflow" st.store
    | none => .trap "call to an unknown function" st.store

def exec (s : Static) (fi : FuncInfo) (st : MState) (fr : Frame) (rest : List Frame) : Instr → StepRes s.imports.size
  | .unreachable => .trap "unreachable" st.store
  | .nop => adv st fr rest st.stack
  | .block bt =>
    let lab : Label := ⟨bt.results.length, fi.ends.getD fr.pc 0 + 1, st.stack.size⟩
    .next { st with frames := { fr with pc := fr.pc + 1, labels := lab :: fr.labels } :: rest }
  | .loop _ =>
    let lab : Label := ⟨0, fr.pc, st.stack.size⟩
    .next { st with frames := { fr with pc := fr.pc + 1, labels := lab :: fr.labels } :: rest }
  | .if_ bt =>
    match popVal st.stack with
    | some (.i32 c, stk) =>
      let lab : Label := ⟨bt.results.length, fi.ends.getD fr.pc 0 + 1, stk.size⟩
      if c ≠ 0 then
        .next { st with stack := stk, frames := { fr with pc := fr.pc + 1, labels := lab :: fr.labels } :: rest }
      else
        match fi.elses.getD fr.pc none with
        | some e => .next { st with stack := stk, frames := { fr with pc := e + 1, labels := lab :: fr.labels } :: rest }
        | none => .next { st with stack := stk, frames := { fr with pc := fi.ends.getD fr.pc 0 + 1 } :: rest }
    | _ => .trap "type mismatch" st.store
  | .else_ =>
    .next { st with frames := { fr with pc := fi.ends.getD fr.pc 0 + 1, labels := fr.labels.drop 1 } :: rest }
  | .end_ =>
    .next { st with frames := { fr with pc := fr.pc + 1, labels := fr.labels.drop 1 } :: rest }
  | .br l => branch st fr rest l
  | .brIf l =>
    match popVal st.stack with
    | some (.i32 c, stk) =>
      if c ≠ 0 then branch { st with stack := stk } fr rest l else adv st fr rest stk
    | _ => .trap "type mismatch" st.store
  | .return_ => retFrom st fr rest
  | .call f => callFn s st fr rest f
  | .callIndirect ty =>
    match popVal st.stack with
    | some (.i32 i, stk) =>
      match s.table[i.toNat]? with
      | some (some f) =>
        if s.funcType? f = s.types[ty]? ∧ (s.types[ty]?).isSome then callFn s { st with stack := stk } fr rest f
        else .trap "indirect call type mismatch" st.store
      | some none => .trap "uninitialized element" st.store
      | none => .trap "undefined element" st.store
    | _ => .trap "type mismatch" st.store
  | .drop =>
    match popVal st.stack with
    | some (_, stk) => adv st fr rest stk
    | none => .trap "stack underflow" st.store
  | .select =>
    match popVal st.stack with
    | some (.i32 c, stk) =>
      match popVal stk with
      | some (v2, stk1) =>
        match popVal stk1 with
        | some (v1, stk2) => adv st fr rest (stk2.push (if c ≠ 0 then v1 else v2))
        | none => .trap "stack underflow" st.store
      | none => .trap "stack underflow" st.store
    | _ => .trap "type mismatch" st.store
  | .localGet i =>
    match fr.locals[i]? with
    | some v => adv st fr rest (st.stack.push v)
    | none => .trap "unknown local" st.store
  | .localSet i =>
    match popVal st.stack with
    | some (v, stk) =>
      if i < fr.locals.size then
        .next { st with stack := stk, frames := { fr with pc := fr.pc + 1, locals := fr.locals.setIfInBounds i v } :: rest }
      else .trap "unknown local" st.store
    | none => .trap "stack underflow" st.store
  | .localTee i =>
    match st.stack.back? with
    | some v =>
      if i < fr.locals.size then
        .next { st with frames := { fr with pc := fr.pc + 1, locals := fr.locals.setIfInBounds i v } :: rest }
      else .trap "unknown local" st.store
    | none => .trap "stack underflow" st.store
  | .globalGet i =>
    match st.store.globals[i]? with
    | some v => adv st fr rest (st.stack.push v)
    | none => .trap "unknown global" st.store
  | .globalSet i =>
    match popVal st.stack with
    | some (v, stk) =>
      if i < st.store.globals.size then
        .next { st with
          store := { st.store with globals := st.store.globals.setIfInBounds i v }, stack := stk,
          frames := { fr with pc := fr.pc + 1 } :: rest }
      else .trap "unknown global" st.store
    | none => .trap "stack underflow" st.store
  | .i32Load off => loadOp st fr rest off 4 fun v => .i32 (UInt32.ofNat v)
  | .i64Load off => loadOp st fr rest off 8 fun v => .i64 (UInt64.ofNat v)
  | .i32Load8u off => loadOp st fr rest off 1 fun v => .i32 (UInt32.ofNat v)
  | .i32Load16u off => loadOp st fr rest off 2 fun v => .i32 (UInt32.ofNat v)
  | .i32Store off => storeOp st fr rest off 4 getI32
  | .i64Store off => storeOp st fr rest off 8 getI64
  | .i32Store8 off => storeOp st fr rest off 1 getI32
  | .i32Store16 off => storeOp st fr rest off 2 getI32
  | .memorySize => adv st fr rest (st.stack.push (.i32 (UInt32.ofNat (st.store.mem.size / pageSize))))
  | .memoryGrow =>
    match popVal st.stack with
    | some (.i32 d, stk) =>
      let pages := st.store.mem.size / pageSize
      if pages + d.toNat ≤ s.maxPages then
        .next { st with
          store := { st.store with mem := st.store.mem ++ zeroBytes (d.toNat * pageSize) },
          stack := stk.push (.i32 (UInt32.ofNat pages)), frames := { fr with pc := fr.pc + 1 } :: rest }
      else adv st fr rest (stk.push (.i32 0xFFFFFFFF))
    | _ => .trap "type mismatch" st.store
  | .i32Const v => adv st fr rest (st.stack.push (.i32 v))
  | .i64Const v => adv st fr rest (st.stack.push (.i64 v))
  | .i32Eqz => un32 st fr rest fun a => boolVal (a == 0)
  | .i64Eqz => un64 st fr rest fun a => boolVal (a == 0)
  | .i32Rel op => bin32 st fr rest fun a b => .ok (boolVal (relOpN 32 op a b))
  | .i64Rel op => bin64 st fr rest fun a b => .ok (boolVal (relOpN 64 op a b))
  | .i32Bin op => bin32 st fr rest fun a b => (binOpN 32 op a b).map fun r => .i32 (UInt32.ofNat r)
  | .i64Bin op => bin64 st fr rest fun a b => (binOpN 64 op a b).map fun r => .i64 (UInt64.ofNat r)
  | .i32WrapI64 => un64 st fr rest fun a => .i32 a.toUInt32
  | .i64ExtendI32s => un32 st fr rest fun a => .i64 (UInt64.ofNat (wrapInt 64 (toSigned 32 a.toNat)))
  | .i64ExtendI32u => un32 st fr rest fun a => .i64 a.toUInt64
  | .f32Const v => adv st fr rest (st.stack.push (.f32 v))
  | .f64Const v => adv st fr rest (st.stack.push (.f64 v))
  | .f32Rel op => binF32 st fr rest fun a b => boolVal (fRelSem FFmt.f32 op a b)
  | .f64Rel op => binF64 st fr rest fun a b => boolVal (fRelSem FFmt.f64 op a b)
  | .f32Un op => unF32 st fr rest fun a => .f32 (UInt32.ofNat (fUnSem FFmt.f32 op a.toNat))
  | .f64Un op => unF64 st fr rest fun a => .f64 (UInt64.ofNat (fUnSem FFmt.f64 op a.toNat))
  | .f32Bin op => binF32 st fr rest fun a b => .f32 (UInt32.ofNat (fBinSem FFmt.f32 op a b))
  | .f64Bin op => binF64 st fr rest fun a b => .f64 (UInt64.ofNat (fBinSem FFmt.f64 op a b))
  | .f32ConvertI64s => un64 st fr rest fun a =>
      .f32 (UInt32.ofNat (FFmt.f32.ofInt (toSigned 64 a.toNat)))
  | .f64ConvertI64s => un64 st fr rest fun a =>
      .f64 (UInt64.ofNat (FFmt.f64.ofInt (toSigned 64 a.toNat)))
  | .f32DemoteF64 => unF64 st fr rest fun a => .f32 (UInt32.ofNat (fDemoteSem a.toNat))
  | .f64PromoteF32 => unF32 st fr rest fun a => .f64 (UInt64.ofNat (fPromoteSem a.toNat))
  | .i32ReinterpretF32 => unF32 st fr rest fun a => .i32 a
  | .i64ReinterpretF64 => unF64 st fr rest fun a => .i64 a
  | .f32ReinterpretI32 => un32 st fr rest fun a => .f32 a
  | .f64ReinterpretI64 => un64 st fr rest fun a => .f64 a
  | .i32TruncSatF64 sg => unF64 st fr rest fun a => .i32 (UInt32.ofNat (fTruncSatSem sg 32 a.toNat))
  | .i64TruncSatF64 sg => unF64 st fr rest fun a => .i64 (UInt64.ofNat (fTruncSatSem sg 64 a.toNat))

def step (s : Static) (st : MState) : StepRes s.imports.size :=
  match st.frames with
  | [] => .done st.stack.toList st.store
  | fr :: rest =>
    match s.funcs[fr.fn]? with
    | none => .trap "unknown function" st.store
    | some fi =>
      match fi.code[fr.pc]? with
      | none => retFrom st fr rest
      | some ins => exec s fi st fr rest ins

/-- Run at most `fuel` instructions. -/
def run (s : Static) : Nat → MState → Outcome
  | 0, st => .exhausted ⟨s, st⟩
  | fuel + 1, st =>
    match step s st with
    | .next st' => run s fuel st'
    | .done vs store => .value vs ⟨s, store⟩
    | .trap m store => .trap m ⟨s, store⟩
    | .hostCall i args st' => .hostCall s.imports[i].name args ⟨s, st'⟩

/-- Continue a suspended computation; `results` are the host call's results (empty
when continuing after fuel exhaustion). -/
def resume (k : Cont) (results : List Val) (fuel : Nat) : Outcome :=
  run k.static fuel { k.st with stack := k.st.stack ++ results.toArray }

def invoke (inst : Inst) (fname : String) (args : List Val) (fuel : Nat) : Outcome :=
  let s := inst.static
  match s.exports.find? (fun e => e.name == fname && e.kind == .func) with
  | none => .trap ("no exported function " ++ fname) inst
  | some e =>
    if e.idx < s.imports.size then .trap "cannot invoke an imported function" inst
    else
      match s.funcs[e.idx - s.imports.size]? with
      | none => .trap "unknown function" inst
      | some fi =>
        if args.length = fi.nParams then
          run s fuel ⟨inst.store, #[], [⟨e.idx - s.imports.size, args.toArray ++ fi.localsInit, 0, [], 0, fi.arity⟩]⟩
        else .trap "argument count mismatch" inst

/-! ## Instantiation -/

/-- Matching `end_` (and `else_`) positions of a flat body. -/
def matchBlocks : List Instr → Nat → List Nat → Array Nat → Array (Option Nat) →
    Option (Array Nat × Array (Option Nat))
  | [], _, stk, ends, elses => if stk.isEmpty then some (ends, elses) else none
  | i :: is, pc, stk, ends, elses =>
    match i with
    | .block _ | .loop _ | .if_ _ => matchBlocks is (pc + 1) (pc :: stk) ends elses
    | .else_ =>
      match stk with
      | o :: _ => matchBlocks is (pc + 1) stk ends (elses.setIfInBounds o (some pc))
      | [] => none
    | .end_ =>
      match stk with
      | o :: stk' =>
        let ends := ends.setIfInBounds o pc
        let ends := match elses.getD o none with
          | some e => ends.setIfInBounds e pc
          | none => ends
        matchBlocks is (pc + 1) stk' ends elses
      | [] => none
    | _ => matchBlocks is (pc + 1) stk ends elses

def mkFuncInfo (m : Module) (f : Func) : Except InstErr FuncInfo :=
  match m.types[f.typeIdx]? with
  | none => .error (.malformed "unknown function type")
  | some ft =>
    match matchBlocks f.body 0 [] (Array.replicate f.body.length 0) (Array.replicate f.body.length none) with
    | none => .error (.malformed "unbalanced blocks")
    | some (ends, elses) =>
      .ok ⟨f.typeIdx, ft.params.length, ft.results.length, (f.locals.map Val.zero).toArray,
        f.body.toArray, ends, elses⟩

def importInfos (m : Module) : Array ImportInfo :=
  (m.imports.map fun i =>
    ⟨i.fullName, i.typeIdx, ((m.types[i.typeIdx]?).map (·.params.length)).getD 0⟩).toArray

def fillTable : List Elem → Array (Option Nat) → Except InstErr (Array (Option Nat))
  | [], t => .ok t
  | e :: es, t =>
    if e.offset + e.funcs.length ≤ t.size then
      fillTable es ((List.range e.funcs.length).foldl
        (fun t j => t.setIfInBounds (e.offset + j) (e.funcs[j]?)) t)
    else .error (.malformed "element segment out of bounds")

def writeBytes (mem : ByteArray) (a : Nat) : List UInt8 → ByteArray
  | [] => mem
  | b :: bs => writeBytes (mset mem a b) (a + 1) bs

def fillMem : List Data → ByteArray → Except InstErr ByteArray
  | [], mem => .ok mem
  | d :: ds, mem =>
    if d.offset + d.bytes.length ≤ mem.size then fillMem ds (writeBytes mem d.offset d.bytes)
    else .error (.malformed "data segment out of bounds")

/-- Everything of the instance except its imports. -/
def build (m : Module) : Except InstErr (Static × Store) := do
  match validate m with
  | [] => pure ()
  | ds => throw (.invalid ds)
  let funcs ← m.funcs.mapM (mkFuncInfo m)
  let tableSize := (m.table.map (·.min)).getD 0
  let table ← fillTable m.elems (Array.replicate tableSize none)
  let memPages := (m.mem.map (·.min)).getD 0
  let maxPages := min maxPagesLimit (((m.mem.bind (·.max)).getD maxPagesLimit))
  if memPages > maxPages then throw (.malformed "initial memory exceeds the interpreter limit")
  let mem ← fillMem m.datas (zeroBytes (memPages * pageSize))
  pure (⟨m.types.toArray, #[], funcs.toArray, table, m.exports, maxPages⟩,
        ⟨mem, (m.globals.map (·.init)).toArray⟩)

/-- Imports are checked in order; the first ungranted one is reported. -/
def checkImports (env : ImportEnv) : List Import → Except InstErr Unit
  | [] => .ok ()
  | i :: is => if i.fullName ∈ env then checkImports env is else .error (.ungrantedImport i.fullName)

def instantiate (m : Module) (env : ImportEnv) : Except InstErr Inst :=
  match checkImports env m.imports with
  | .error e => .error e
  | .ok () =>
    match build m with
    | .error e => .error e
    | .ok (s, store) => .ok ⟨{ s with imports := importInfos m }, store⟩

/-! ## Theorems: default deny -/

theorem checkImports_ungranted (env : ImportEnv) :
    ∀ (is : List Import), (∃ i ∈ is, i.fullName ∉ env) →
      ∃ n, n ∉ env ∧ checkImports env is = .error (.ungrantedImport n)
  | [], ⟨_, hi, _⟩ => by simp at hi
  | i :: is, ⟨j, hj, hn⟩ => by
    simp only [checkImports]
    by_cases h : i.fullName ∈ env
    · simp only [h, ite_true]
      rcases List.mem_cons.mp hj with rfl | hj'
      · exact absurd h hn
      · exact checkImports_ungranted env is ⟨j, hj', hn⟩
    · exact ⟨i.fullName, h, by simp [h]⟩

theorem checkImports_ok (env : ImportEnv) :
    ∀ (is : List Import), checkImports env is = .ok () → ∀ i ∈ is, i.fullName ∈ env
  | [], _, i, hi => by simp at hi
  | j :: is, h, i, hi => by
    simp only [checkImports] at h
    split at h
    · next hj =>
      rcases List.mem_cons.mp hi with rfl | hi'
      · exact hj
      · exact checkImports_ok env is h i hi'
    · cases h

/-- **Default deny.**  If a module imports anything that is not granted, instantiation
fails with `ungrantedImport` naming an ungranted import. -/
theorem instantiate_ungranted {m : Module} {env : ImportEnv} {i : Import}
    (hi : i ∈ m.imports) (hn : i.fullName ∉ env) :
    ∃ n, n ∉ env ∧ instantiate m env = .error (.ungrantedImport n) := by
  obtain ⟨n, hn', h⟩ := checkImports_ungranted env m.imports ⟨i, hi, hn⟩
  exact ⟨n, hn', by simp [instantiate, h]⟩

theorem importInfos_names (m : Module) :
    (importInfos m).toList.map ImportInfo.name = m.imports.map Import.fullName := by
  simp [importInfos]

/-- Every import of an instance is granted. -/
theorem instantiate_granted {m : Module} {env : ImportEnv} {inst : Inst}
    (h : instantiate m env = .ok inst) : ∀ name ∈ inst.static.imports.toList.map ImportInfo.name, name ∈ env := by
  simp only [instantiate] at h
  split at h
  · cases h
  · next hc =>
    split at h
    · cases h
    · next s store _ =>
      cases h
      intro name hname
      simp only [importInfos_names] at hname
      obtain ⟨i, hi, rfl⟩ := List.mem_map.mp hname
      exact checkImports_ok env m.imports hc i hi

/-- The only host calls a run can make are calls of the instance's imports, and the
continuation stays in the same instance. -/
theorem run_hostCall (s : Static) : ∀ (fuel : Nat) (st : MState) {name : String} {args : List Val} {k : Cont},
    run s fuel st = .hostCall name args k → name ∈ s.imports.toList.map ImportInfo.name ∧ k.static = s
  | 0, st, _, _, _, h => by simp [run] at h
  | fuel + 1, st, name, args, k, h => by
    simp only [run] at h
    split at h
    · exact run_hostCall s fuel _ h
    · cases h
    · cases h
    · next i a st' _ =>
      cases h
      refine ⟨?_, rfl⟩
      exact List.mem_map.mpr ⟨s.imports[i], Array.getElem_mem_toList i.isLt, rfl⟩

theorem run_static (s : Static) : ∀ (fuel : Nat) (st : MState) {k : Cont},
    run s fuel st = .exhausted k → k.static = s
  | 0, st, _, h => by simp [run] at h; cases h; rfl
  | fuel + 1, st, k, h => by
    simp only [run] at h
    split at h
    · exact run_static s fuel _ h
    all_goals cases h

theorem invoke_hostCall {inst : Inst} {f : String} {as : List Val} {fuel : Nat} {name : String}
    {args : List Val} {k : Cont} (h : invoke inst f as fuel = .hostCall name args k) :
    name ∈ inst.static.imports.toList.map ImportInfo.name ∧ k.static = inst.static := by
  simp only [invoke] at h
  split at h
  · cases h
  · split at h
    · cases h
    · split at h
      · cases h
      · split at h
        · exact run_hostCall _ _ _ h
        · cases h

theorem invoke_exhausted {inst : Inst} {f : String} {as : List Val} {fuel : Nat} {k : Cont}
    (h : invoke inst f as fuel = .exhausted k) : k.static = inst.static := by
  simp only [invoke] at h
  split at h
  · cases h
  · split at h
    · cases h
    · split at h
      · cases h
      · split at h
        · exact run_static _ _ _ h
        · cases h

theorem resume_hostCall {k : Cont} {rs : List Val} {fuel : Nat} {name : String} {args : List Val} {k' : Cont}
    (h : resume k rs fuel = .hostCall name args k') :
    name ∈ k.static.imports.toList.map ImportInfo.name ∧ k'.static = k.static :=
  run_hostCall _ _ _ h

/-- **Host calls are granted.**  Every host call of an instance created under `env`
names an import granted by `env`. -/
theorem invoke_hostCall_granted {m : Module} {env : ImportEnv} {inst : Inst}
    (hi : instantiate m env = .ok inst) {f : String} {as : List Val} {fuel : Nat} {name : String}
    {args : List Val} {k : Cont} (h : invoke inst f as fuel = .hostCall name args k) : name ∈ env :=
  instantiate_granted hi name (invoke_hostCall h).1

/-- Resuming a continuation of an instance created under `env` (after a host call or
fuel exhaustion) again only calls granted imports. -/
theorem resume_hostCall_granted {m : Module} {env : ImportEnv} {inst : Inst}
    (hi : instantiate m env = .ok inst) {k : Cont} (hk : k.static = inst.static)
    {rs : List Val} {fuel : Nat} {name : String} {args : List Val} {k' : Cont}
    (h : resume k rs fuel = .hostCall name args k') : name ∈ env ∧ k'.static = inst.static := by
  obtain ⟨h1, h2⟩ := resume_hostCall h
  rw [hk] at h1 h2
  exact ⟨instantiate_granted hi name h1, h2⟩

/-- **No authority without a grant.**  An instance created with the empty import
environment never performs a host call. -/
theorem invoke_no_hostCall_empty {m : Module} {inst : Inst} (hi : instantiate m [] = .ok inst)
    (f : String) (as : List Val) (fuel : Nat) (name : String) (args : List Val) (k : Cont) :
    invoke inst f as fuel ≠ .hostCall name args k := by
  intro h
  have := invoke_hostCall_granted hi h
  simp at this

theorem resume_no_hostCall_empty {m : Module} {inst : Inst} (hi : instantiate m [] = .ok inst)
    {k : Cont} (hk : k.static = inst.static) (rs : List Val) (fuel : Nat) (name : String) (args : List Val)
    (k' : Cont) : resume k rs fuel ≠ .hostCall name args k' := by
  intro h
  have := (resume_hostCall_granted hi hk h).1
  simp at this

/-- A module without imports never performs a host call, whatever environment it
was instantiated with. -/
theorem invoke_no_hostCall_of_no_imports {inst : Inst} (h0 : inst.static.imports.size = 0)
    (f : String) (as : List Val) (fuel : Nat) (name : String) (args : List Val) (k : Cont) :
    invoke inst f as fuel ≠ .hostCall name args k := by
  intro h
  have := (invoke_hostCall h).1
  have hnil : inst.static.imports.toList = [] := by
    rw [← Array.length_toList] at h0
    exact List.eq_nil_of_length_eq_zero h0
  rw [hnil] at this
  simp at this

theorem instantiate_no_imports_static {m : Module} {env : ImportEnv} {inst : Inst}
    (h : instantiate m env = .ok inst) (h0 : m.imports = []) : inst.static.imports.size = 0 := by
  simp only [instantiate] at h
  split at h
  · cases h
  · split at h
    · cases h
    · cases h
      simp [importInfos, h0]

/-! ## Checks -/

private def facMod : Module where
  types := [⟨[.i64], [.i64]⟩, ⟨[.i32], [.i32]⟩]
  imports := [⟨"env", "ask", 1⟩]
  funcs := [
    -- fac(n) = n <= 1 ? 1 : n * fac(n-1)
    ⟨0, [], [.localGet 0, .i64Const 1, .i64Rel .leS, .if_ (.val .i64), .i64Const 1, .else_,
      .localGet 0, .localGet 0, .i64Const 1, .i64Bin .sub, .call 1, .i64Bin .mul, .end_]⟩,
    -- loop summing 1..n
    ⟨0, [.i64], [.block .empty, .loop .empty, .localGet 0, .i64Eqz, .brIf 1,
      .localGet 1, .localGet 0, .i64Bin .add, .localSet 1, .localGet 0, .i64Const 1, .i64Bin .sub,
      .localSet 0, .br 0, .end_, .end_, .localGet 1]⟩,
    -- memory round trip and a host call
    ⟨1, [], [.i32Const 8, .localGet 0, .i32Store 0, .i32Const 8, .i32Load 0, .call 0, .i32Const 1, .i32Bin .add]⟩,
    ⟨1, [], [.i32Const 1, .i32Const 0, .i32Bin .divU]⟩]
  table := some ⟨1, none⟩
  mem := some ⟨1, some 2⟩
  exports := [⟨"fac", .func, 1⟩, ⟨"sum", .func, 2⟩, ⟨"ask", .func, 3⟩, ⟨"div0", .func, 4⟩]
  elems := [⟨0, [1]⟩]

private def outVals : Outcome → Option (List Val)
  | .value vs _ => some vs
  | _ => none

#guard validate facMod = []
#guard match instantiate facMod [] with | .error (.ungrantedImport "env.ask") => true | _ => false
#guard match instantiate facMod ["env.ask"] with
  | .ok i => outVals (invoke i "fac" [.i64 10] 10000) = some [.i64 3628800] | _ => false
#guard match instantiate facMod ["env.ask"] with
  | .ok i => outVals (invoke i "sum" [.i64 100] 10000) = some [.i64 5050] | _ => false
#guard match instantiate facMod ["env.ask"] with
  | .ok i => match invoke i "ask" [.i32 41] 10000 with
    | .hostCall "env.ask" [.i32 41] k => outVals (resume k [.i32 99] 1000) = some [.i32 100]
    | _ => false
  | _ => false
#guard match instantiate facMod ["env.ask"] with
  | .ok i => match invoke i "div0" [.i32 0] 100 with | .trap "integer divide by zero" _ => true | _ => false
  | _ => false
#guard match instantiate facMod ["env.ask"] with
  | .ok i => match invoke i "fac" [.i64 10] 5 with | .exhausted _ => true | _ => false
  | _ => false

/-! Float instructions (bit-exact; NaN results follow the interpreter's documented choice). -/

private def fltMod : Module where
  types := [⟨[.f64, .f64], [.f64]⟩, ⟨[.f32], [.f64]⟩, ⟨[.f64], [.i32]⟩, ⟨[.f64], [.i64]⟩]
  funcs := [
    ⟨0, [], [.localGet 0, .localGet 1, .f64Bin .add]⟩,
    ⟨1, [], [.localGet 0, .f64PromoteF32]⟩,
    ⟨2, [], [.localGet 0, .i32TruncSatF64 true]⟩,
    ⟨3, [], [.localGet 0, .i64TruncSatF64 false]⟩]
  exports := [⟨"add", .func, 0⟩, ⟨"promote", .func, 1⟩, ⟨"sat32", .func, 2⟩, ⟨"sat64u", .func, 3⟩]

private def fltRun (f : String) (args : List Val) : Option (List Val) :=
  match instantiate fltMod [] with
  | .ok i => outVals (invoke i f args 1000)
  | .error _ => none

-- 0.1 + 0.2; inf + -inf is the positive canonical NaN here (the kernel: negative default NaN)
#guard fltRun "add" [.f64 0x3FB999999999999A, .f64 0x3FC999999999999A] = some [.f64 0x3FD3333333333334]
#guard fltRun "add" [.f64 0x7FF0000000000000, .f64 0xFFF0000000000000] = some [.f64 0x7FF8000000000000]
-- two NaN operands: the last one, quieted
#guard fltRun "add" [.f64 0x7FF8000000000001, .f64 0xFFF4000000000002] = some [.f64 0xFFFC000000000002]
-- promote is exact, a NaN becomes the positive canonical NaN
#guard fltRun "promote" [.f32 0x3DCCCCCD] = some [.f64 0x3FB99999A0000000]
#guard fltRun "promote" [.f32 0xFFC00123] = some [.f64 0x7FF8000000000000]
-- saturating truncation: NaN gives 0, 2^31 saturates, negative to unsigned gives 0
#guard fltRun "sat32" [.f64 0x7FF8000000000000] = some [.i32 0]
#guard fltRun "sat32" [.f64 0x41E0000000000000] = some [.i32 0x7FFFFFFF]
#guard fltRun "sat32" [.f64 0xC00C000000000000] = some [.i32 0xFFFFFFFD]
#guard fltRun "sat64u" [.f64 0xBFF0000000000000] = some [.i64 0]
#guard fltRun "sat64u" [.f64 0x43F0000000000000] = some [.i64 0xFFFFFFFFFFFFFFFF]

end Noema.Wasm
