import Std.Data.HashSet
/-!
# NMIR v2: nyn's optimised whole-program MIR as bytes

`nyn build --emit-nmir <file>` writes a program's optimised MIR, at the point
nyn's canon digests are taken, in the format specified by nyn's `docs/nmir.md`
(WG-6242).  This module holds that format's data types, a total decoder
`decode : ByteArray → Except String Module`, the encoder `encode : Module →
ByteArray`, the validator, and the descriptor renderers `Render.*`, which write
the `Debug` text the canon digests hash.

Version 2 is structured: every descriptor is a set of fields, not text.  Version
1 files are refused.

The types are NMIR's own and deliberately self-contained: they mirror the file,
not Noema's kernel, so this module depends on nothing else in `Noema`.

**Round trip.** `encode` is the inverse of `decode` on every file nyn writes: the
decoder accepts exactly the canonical encoding (shortest LEB128, flags `0`/`1`,
every byte consumed), so `encode (decode b) = b` whenever `decode b` succeeds.
`noema-nmir-test` checks that on real files; the `#guard`s below check it on a
hand-built module.

Encoding conventions (as in the spec):
* `number`: unsigned LEB128, shortest form, below `2^64`;
* `optional`: `0` for none, `n + 1` for `some n`;
* `flag`: one byte, `0` or `1`;
* `signed`: an `i128` as 16 bytes little endian (two's complement), held here as
  a `Nat` below `2^128`;
* `text`/`blob`: a `number` length, then that many bytes (text is UTF-8).
* `fixed` runs (operands, targets): the arity is in the header, no count.
-/
namespace NynPlugin.NMIR

/-- The four bytes every NMIR file starts with: `NMIR`. -/
def magic : ByteArray := ⟨#[0x4E, 0x4D, 0x49, 0x52]⟩

/-- The format version this module reads and writes. -/
def version : Nat := 2

/-- The vocabulary tables NMIR v2 holds, in order (nyn `nmir.rs`). -/
def vocabularyTables : Array String :=
  #["opcode", "terminator", "symbol_kind", "provenance", "mutability", "value_class",
    "passing", "lane_shape", "return_kind", "trap_fact", "return_fact", "calling_convention",
    "llvm_memory", "variable_role", "optimization_mode", "architecture", "operating_system",
    "environment", "object_format", "debug_format", "unwind_format", "relocation_model",
    "isa_level", "int_operator", "float_operator", "bit_operator", "shift_operator",
    "int_predicate", "float_predicate", "vector_operator", "vector_unary", "vector_shift",
    "vector_convert", "mask_reduce", "vector_access", "check_kind", "opcode_aux",
    "terminator_aux"]

/-! ## Data types -/

/-- A source position: file index, line, column. -/
structure Span where
  file : Nat
  line : Nat
  column : Nat

/-- A value representation: `value_class`, width, `passing`, optional `lane_shape`. -/
structure ReprRow where
  klass : Nat
  bits : Nat
  passing : Nat
  lane : Option Nat
  deriving BEq, Hashable

structure Flags where
  entry : Bool
  exported : Bool
  generated : Bool
  tailCycle : Bool
  noInline : Bool
  alwaysInline : Bool
  willreturn : Bool

/-- One parameter's `LlvmArgument` attributes. -/
structure Argument where
  uncaptured : Bool
  readonly : Bool
  noalias : Bool

/-- `TargetSpec`, every field. -/
structure Spec where
  pointerBits : Nat
  machineFlags : Nat
  interferenceExponent : Nat
  objectMaxExponent : Nat
  stackExponent : Nat

/-- `TargetDescription`, every field. -/
structure Target where
  architecture : Nat
  operatingSystem : Nat
  environment : Nat
  spec : Spec
  objectFormat : Nat
  debugFormat : Nat
  unwindFormat : Option Nat
  relocationModel : Nat
  linkerProgram : String
  linkerArguments : Array String
  stackAlign : Nat
  shadowSpace : Nat
  functionAlign : Nat
  minimumObjectAlign : Nat
  usesFramePointer : Bool
  usesRedZone : Bool
  generatesCode : Bool
  cConvention : Nat
  isaLevel : Nat
  destructiveInterferenceBytes : Nat
  pageBytes : Nat
  allocationGranularityBytes : Nat

/-- `Returns`: a return kind, a representation, an optional boundary representation. -/
structure Returns where
  kind : Nat
  repr : Nat
  boundary : Option Nat

/-- `TailReserve`. -/
structure Tail where
  positions : Nat
  aggregateBytes : Nat

/-- `Parameter`. -/
structure Param where
  repr : Nat
  register : Nat
  home : Option Nat
  sharesResult : Bool

/-- `Signature`. -/
structure Sig where
  convention : Nat
  parameters : Array Nat
  returns : Returns
  variadicFrom : Option Nat
  tailReserve : Tail

structure Symbol where
  name : String
  kind : Nat
  provenance : Nat
  trap : Nat
  returns : Nat
  sharesMemory : Bool
  data : Option Nat

structure Static where
  bytes : ByteArray
  align : Nat
  mutability : Nat
  pointers : Array (Nat × Nat)

structure StackObj where
  size : Nat
  align : Nat
  addressTaken : Bool

structure Inst where
  op : Nat
  dest : Option Nat
  operands : Array (Option Nat)
  /-- The `i128` immediate as its two's-complement value below `2^128`. -/
  immediate : Nat
  access : Option Nat
  symbol : Option Nat
  stack : Option Nat
  signature : Option Nat
  arguments : Array Nat
  aux : Nat
  debugVar : Option Nat
  inlineSite : Option Nat
  span : Span

structure Case where
  value : Nat
  target : Nat
  arguments : Array Nat

structure Term where
  position : Nat
  kind : Nat
  condition : Option Nat
  value : Option Nat
  targets : Array (Option Nat)
  targetArguments : Array (Array Nat)
  default : Option Nat
  defaultArguments : Array Nat
  cases : Array Case
  aux : Nat
  span : Span

structure Block where
  parameters : Array Nat
  start : Nat
  count : Nat
  span : Span
  /-- First index of the block's terminators in the function's terminator table. -/
  terminatorStart : Nat
  /-- How many terminators the block owns; the first one ends it. -/
  terminatorCount : Nat

/-- An inline site: a callee name, the call's position, an optional parent site. -/
structure Site where
  callee : Option String
  call : Span
  parent : Option Nat

/-- A debug variable. -/
structure Variable where
  name : Option String
  ty : Nat
  repr : Nat
  span : Span
  storage : Option Nat
  role : Nat
  optimisedOut : Bool

/-- The debug section of a function. -/
structure DebugInfo where
  span : Span
  sites : Array Site
  variables : Array Variable

structure Function where
  symbol : String
  written : String
  module : String
  span : String
  roots : Array String
  flags : Flags
  arguments : Array Argument
  memory : Nat
  target : Target
  convention : Nat
  returns : Returns
  tailReserve : Tail
  parameters : Array Param
  blobs : Array (Nat × String)
  symbols : Array Symbol
  statics : Array Static
  registers : Array Nat
  stack : Array StackObj
  signatures : Array Sig
  instructions : Array Inst
  entry : Nat
  blocks : Array Block
  terminators : Array Term
  debug : DebugInfo

/-- The optimisation contract: mode and budgets, and the flags. -/
structure Contract where
  mode : Nat
  examinationBudget : Nat
  coalescingBudget : Nat
  honorsAlwaysInline : Bool
  keepsBoundsChecks : Bool
  traceProbes : Bool
  cTrace : Bool
  inlineBudget : Nat
  aggregateBudget : Nat
  unrollBudget : Nat
  leafInlineBudget : Nat
  leafInlineGrowth : Nat
  leafInlineRounds : Nat
  inlineRounds : Nat

structure Module where
  producer : String
  maxOperands : Nat
  maxTargets : Nat
  contract : Contract
  vocabulary : Array (String × Array String)
  files : Array (Nat × String)
  reprs : Array ReprRow
  functions : Array Function
  kernels : Array (String × ByteArray)
  externals : Array String

/-- Counts of what a module holds. -/
structure Counts where
  functions : Nat
  blocks : Nat
  instructions : Nat
  kernels : Nat
  externals : Nat

def Module.counts (m : Module) : Counts :=
  { functions := m.functions.size
    blocks := m.functions.foldl (fun n f => n + f.blocks.size) 0
    instructions := m.functions.foldl (fun n f => n + f.instructions.size) 0
    kernels := m.kernels.size
    externals := m.externals.size }

/-- The terminator that ends a block: the first of its extent (`Block::first_terminator`). -/
def Block.firstTerminator (b : Block) (arena : Array Term) : Option Term :=
  if b.terminatorCount == 0 then none else arena[b.terminatorStart]?

/-! ## Encoder -/

/-- Unsigned LEB128 (values below `2^70` are written exactly; NMIR numbers are below `2^64`). -/
def putNumF : Nat → Nat → ByteArray → ByteArray
  | 0, _, o => o
  | fuel + 1, n, o =>
    if n < 128 then o.push n.toUInt8
    else putNumF fuel (n / 128) (o.push (n % 128 + 128).toUInt8)

def putNum (n : Nat) (o : ByteArray) : ByteArray := putNumF 10 n o

def putOpt (v : Option Nat) (o : ByteArray) : ByteArray :=
  match v with
  | none => putNum 0 o
  | some n => putNum (n + 1) o

def putFlag (b : Bool) (o : ByteArray) : ByteArray := o.push (if b then 1 else 0)

/-- 16 bytes little endian of `n mod 2^128`. -/
def putSigned (n : Nat) (o : ByteArray) : ByteArray :=
  (List.range 16).foldl (fun o k => o.push ((n / 2 ^ (8 * k)) % 256).toUInt8) o

def putBlob (b : ByteArray) (o : ByteArray) : ByteArray := (putNum b.size o).append b

def putText (s : String) (o : ByteArray) : ByteArray := putBlob s.toUTF8 o

def putArr {α : Type} (f : α → ByteArray → ByteArray) (xs : Array α) (o : ByteArray) : ByteArray :=
  xs.foldl (fun o x => f x o) (putNum xs.size o)

/-- A fixed-arity run: the count is in the header, not before the run. -/
def putFixed {α : Type} (f : α → ByteArray → ByteArray) (xs : Array α) (o : ByteArray) : ByteArray :=
  xs.foldl (fun o x => f x o) o

def putRegs (xs : Array Nat) (o : ByteArray) : ByteArray := putArr putNum xs o

def Flags.bits (f : Flags) : Nat :=
  [f.entry, f.exported, f.generated, f.tailCycle, f.noInline, f.alwaysInline, f.willreturn].zipIdx.foldl
    (fun n (b, k) => if b then n + 2 ^ k else n) 0

def putSpan (s : Span) (o : ByteArray) : ByteArray :=
  putNum s.column (putNum s.line (putNum s.file o))

def putContract (c : Contract) (o : ByteArray) : ByteArray :=
  let o := putNum c.coalescingBudget (putNum c.examinationBudget (putNum c.mode o))
  let o := putFlag c.honorsAlwaysInline o
  let o := putFlag c.keepsBoundsChecks o
  let o := putFlag c.traceProbes o
  let o := putFlag c.cTrace o
  [c.inlineBudget, c.aggregateBudget, c.unrollBudget, c.leafInlineBudget, c.leafInlineGrowth,
    c.leafInlineRounds, c.inlineRounds].foldl (fun o n => putNum n o) o

def putRepr (r : ReprRow) (o : ByteArray) : ByteArray :=
  putOpt r.lane (putNum r.passing (putNum r.bits (putNum r.klass o)))

def putSpec (s : Spec) (o : ByteArray) : ByteArray :=
  [s.pointerBits, s.machineFlags, s.interferenceExponent, s.objectMaxExponent, s.stackExponent].foldl
    (fun o n => putNum n o) o

def putTarget (t : Target) (o : ByteArray) : ByteArray :=
  let o := putNum t.operatingSystem (putNum t.architecture o)
  let o := putNum t.environment o
  let o := putSpec t.spec o
  let o := putNum t.objectFormat o
  let o := putNum t.debugFormat o
  let o := putOpt t.unwindFormat o
  let o := putNum t.relocationModel o
  let o := putText t.linkerProgram o
  let o := putArr putText t.linkerArguments o
  let o := [t.stackAlign, t.shadowSpace, t.functionAlign, t.minimumObjectAlign].foldl
    (fun o n => putNum n o) o
  let o := putFlag t.usesFramePointer o
  let o := putFlag t.usesRedZone o
  let o := putFlag t.generatesCode o
  let o := putNum t.cConvention o
  let o := putNum t.isaLevel o
  [t.destructiveInterferenceBytes, t.pageBytes, t.allocationGranularityBytes].foldl
    (fun o n => putNum n o) o

def putReturns (r : Returns) (o : ByteArray) : ByteArray :=
  putOpt r.boundary (putNum r.repr (putNum r.kind o))

def putTail (t : Tail) (o : ByteArray) : ByteArray :=
  putNum t.aggregateBytes (putNum t.positions o)

def putParam (p : Param) (o : ByteArray) : ByteArray :=
  putFlag p.sharesResult (putOpt p.home (putNum p.register (putNum p.repr o)))

def putSig (s : Sig) (o : ByteArray) : ByteArray :=
  let o := putNum s.convention o
  let o := putRegs s.parameters o
  let o := putReturns s.returns o
  let o := putOpt s.variadicFrom o
  putTail s.tailReserve o

def putSymbol (s : Symbol) (o : ByteArray) : ByteArray :=
  let o := putNum s.returns (putNum s.trap (putNum s.provenance (putNum s.kind (putText s.name o))))
  putOpt s.data (putFlag s.sharesMemory o)

def putStatic (s : Static) (o : ByteArray) : ByteArray :=
  let o := putNum s.mutability (putNum s.align (putBlob s.bytes o))
  putArr (fun (p : Nat × Nat) o => putNum p.2 (putNum p.1 o)) s.pointers o

def putStack (s : StackObj) (o : ByteArray) : ByteArray :=
  putFlag s.addressTaken (putNum s.align (putNum s.size o))

def putArgument (a : Argument) (o : ByteArray) : ByteArray :=
  putFlag a.noalias (putFlag a.readonly (putFlag a.uncaptured o))

def putInst (i : Inst) (o : ByteArray) : ByteArray :=
  let o := putNum i.op o
  let o := putOpt i.dest o
  let o := putFixed putOpt i.operands o
  let o := putSigned i.immediate o
  let o := putOpt i.access o
  let o := putOpt i.symbol o
  let o := putOpt i.stack o
  let o := putOpt i.signature o
  let o := putRegs i.arguments o
  let o := putNum i.aux o
  let o := putOpt i.debugVar o
  let o := putOpt i.inlineSite o
  putSpan i.span o

def putCase (c : Case) (o : ByteArray) : ByteArray :=
  putRegs c.arguments (putNum c.target (putSigned c.value o))

def putTerm (t : Term) (o : ByteArray) : ByteArray :=
  let o := putNum t.position o
  let o := putNum t.kind o
  let o := putOpt t.condition o
  let o := putOpt t.value o
  let o := putFixed putOpt t.targets o
  let o := putFixed putRegs t.targetArguments o
  let o := putOpt t.default o
  let o := putRegs t.defaultArguments o
  let o := putArr putCase t.cases o
  let o := putNum t.aux o
  putSpan t.span o

def putBlock (b : Block) (o : ByteArray) : ByteArray :=
  let o := putRegs b.parameters o
  let o := putNum b.count (putNum b.start o)
  let o := putSpan b.span o
  putNum b.terminatorCount (putNum b.terminatorStart o)

def putMaybeText (s : Option String) (o : ByteArray) : ByteArray :=
  match s with
  | none => putFlag false o
  | some t => putText t (putFlag true o)

def putSite (s : Site) (o : ByteArray) : ByteArray :=
  putOpt s.parent (putSpan s.call (putMaybeText s.callee o))

def putVariable (v : Variable) (o : ByteArray) : ByteArray :=
  let o := putMaybeText v.name o
  let o := putNum v.ty o
  let o := putNum v.repr o
  let o := putSpan v.span o
  let o := putOpt v.storage o
  let o := putNum v.role o
  putFlag v.optimisedOut o

def putDebug (d : DebugInfo) (o : ByteArray) : ByteArray :=
  let o := putSpan d.span o
  let o := putArr putSite d.sites o
  putArr putVariable d.variables o

def putFunction (f : Function) (o : ByteArray) : ByteArray :=
  let o := putText f.span (putText f.module (putText f.written (putText f.symbol o)))
  let o := putArr putText f.roots o
  let o := putNum f.flags.bits o
  let o := putArr putArgument f.arguments o
  let o := putNum f.memory o
  let o := putTarget f.target o
  let o := putNum f.convention o
  let o := putReturns f.returns o
  let o := putTail f.tailReserve o
  let o := putArr putParam f.parameters o
  let o := putArr (fun (b : Nat × String) o => putText b.2 (putNum b.1 o)) f.blobs o
  let o := putArr putSymbol f.symbols o
  let o := putArr putStatic f.statics o
  let o := putRegs f.registers o
  let o := putArr putStack f.stack o
  let o := putArr putSig f.signatures o
  let o := putArr putInst f.instructions o
  let o := putNum f.entry o
  let o := putArr putBlock f.blocks o
  let o := putArr putTerm f.terminators o
  putDebug f.debug o

def encode (m : Module) : ByteArray :=
  let o := magic
  let o := putNum version o
  let o := putText m.producer o
  let o := putNum m.maxTargets (putNum m.maxOperands o)
  let o := putContract m.contract o
  let o := putArr (fun (v : String × Array String) o => putArr putText v.2 (putText v.1 o)) m.vocabulary o
  let o := putArr (fun (f : Nat × String) o => putText f.2 (putNum f.1 o)) m.files o
  let o := putArr putRepr m.reprs o
  let o := putArr putFunction m.functions o
  let o := putArr (fun (k : String × ByteArray) o => putBlob k.2 (putText k.1 o)) m.kernels o
  putArr putText m.externals o

/-! ## Decoder -/

/-- A decoder: reads the input from a position, fails with a message. -/
abbrev D := StateT Nat (ReaderT ByteArray (Except String))

def fault {α : Type} (what : String) : D α := do
  let i ← get
  throw s!"{what} at offset {i}"

def byte : D UInt8 := do
  let i ← get
  let b ← read
  if h : i < b.size then
    set (i + 1)
    pure b[i]
  else fault "unexpected end of file"

def numGo (b : ByteArray) : Nat → Nat → Nat → Nat → Except String (Nat × Nat)
  | 0, _, _, i => .error s!"LEB128 number past 64 bits at offset {i}"
  | fuel + 1, acc, shift, i =>
    if h : i < b.size then
      let x := b[i].toNat
      let acc := acc + (x % 128) * 2 ^ shift
      if x < 128 then
        if x == 0 && shift > 0 then .error s!"LEB128 number not in its shortest form at offset {i}"
        else if acc ≥ 2 ^ 64 then .error s!"LEB128 number past 64 bits at offset {i}"
        else .ok (acc, i + 1)
      else numGo b fuel acc (shift + 7) (i + 1)
    else .error s!"unexpected end of file at offset {i}"

def num : D Nat := do
  let i ← get
  let b ← read
  match numGo b 10 0 0 i with
  | .ok (n, j) => set j; pure n
  | .error e => throw e

def opt : D (Option Nat) := do
  let n ← num
  pure (if n = 0 then none else some (n - 1))

def flag : D Bool := do
  match (← byte) with
  | 0 => pure false
  | 1 => pure true
  | _ => fault "flag byte other than 0 or 1"

def take (n : Nat) : D ByteArray := do
  let i ← get
  let b ← read
  if i + n ≤ b.size then
    set (i + n)
    pure (b.extract i (i + n))
  else fault "unexpected end of file"

def signed : D Nat := do
  let w ← take 16
  pure ((List.range 16).foldl (fun n k => n + (w.data.getD k 0).toNat * 2 ^ (8 * k)) 0)

def blob : D ByteArray := do
  let n ← num
  take n

def text : D String := do
  let b ← blob
  match String.fromUTF8? b with
  | some s => pure s
  | none => fault "text that is not UTF-8"

/-- Tail-recursive run of `n` elements. -/
def listGo {α : Type} (p : D α) (b : ByteArray) : Nat → Array α → Nat → Except String (Array α × Nat)
  | 0, acc, i => .ok (acc, i)
  | n + 1, acc, i =>
    match (p.run i).run b with
    | .ok (x, j) => listGo p b n (acc.push x) j
    | .error e => .error e

/-- `n` elements, with no count before them. -/
def fixed {α : Type} (n : Nat) (p : D α) : D (Array α) := do
  let i ← get
  let b ← read
  match listGo p b n #[] i with
  | .ok (xs, j) => set j; pure xs
  | .error e => throw e

/-- A count, then that many elements.  A count past the bytes left is refused
before anything is read: every element takes at least one byte. -/
def list {α : Type} (p : D α) : D (Array α) := do
  let n ← num
  let i ← get
  let b ← read
  if n > b.size - i then fault "count larger than the bytes left"
  else fixed n p

def regs : D (Array Nat) := list num

def pair {α β : Type} (p : D α) (q : D β) : D (α × β) := do
  let a ← p
  let b ← q
  pure (a, b)

def spanD : D Span := do
  let file ← num
  let line ← num
  let column ← num
  pure { file, line, column }

def reprRow : D ReprRow := do
  let klass ← num
  let bits ← num
  let passing ← num
  let lane ← opt
  pure { klass, bits, passing, lane }

def contractD : D Contract := do
  let mode ← num
  let examinationBudget ← num
  let coalescingBudget ← num
  let honorsAlwaysInline ← flag
  let keepsBoundsChecks ← flag
  let traceProbes ← flag
  let cTrace ← flag
  let inlineBudget ← num
  let aggregateBudget ← num
  let unrollBudget ← num
  let leafInlineBudget ← num
  let leafInlineGrowth ← num
  let leafInlineRounds ← num
  let inlineRounds ← num
  pure { mode, examinationBudget, coalescingBudget, honorsAlwaysInline, keepsBoundsChecks,
         traceProbes, cTrace, inlineBudget, aggregateBudget, unrollBudget, leafInlineBudget,
         leafInlineGrowth, leafInlineRounds, inlineRounds }

def argumentD : D Argument := do
  let uncaptured ← flag
  let readonly ← flag
  let noalias ← flag
  pure { uncaptured, readonly, noalias }

def specD : D Spec := do
  let pointerBits ← num
  let machineFlags ← num
  let interferenceExponent ← num
  let objectMaxExponent ← num
  let stackExponent ← num
  pure { pointerBits, machineFlags, interferenceExponent, objectMaxExponent, stackExponent }

def targetD : D Target := do
  let architecture ← num
  let operatingSystem ← num
  let environment ← num
  let spec ← specD
  let objectFormat ← num
  let debugFormat ← num
  let unwindFormat ← opt
  let relocationModel ← num
  let linkerProgram ← text
  let linkerArguments ← list text
  let stackAlign ← num
  let shadowSpace ← num
  let functionAlign ← num
  let minimumObjectAlign ← num
  let usesFramePointer ← flag
  let usesRedZone ← flag
  let generatesCode ← flag
  let cConvention ← num
  let isaLevel ← num
  let destructiveInterferenceBytes ← num
  let pageBytes ← num
  let allocationGranularityBytes ← num
  pure { architecture, operatingSystem, environment, spec, objectFormat, debugFormat, unwindFormat,
         relocationModel, linkerProgram, linkerArguments, stackAlign, shadowSpace, functionAlign,
         minimumObjectAlign, usesFramePointer, usesRedZone, generatesCode, cConvention, isaLevel,
         destructiveInterferenceBytes, pageBytes, allocationGranularityBytes }

def returnsD : D Returns := do
  let kind ← num
  let repr ← num
  let boundary ← opt
  pure { kind, repr, boundary }

def tailD : D Tail := do
  let positions ← num
  let aggregateBytes ← num
  pure { positions, aggregateBytes }

def paramD : D Param := do
  let repr ← num
  let register ← num
  let home ← opt
  let sharesResult ← flag
  pure { repr, register, home, sharesResult }

def sigD : D Sig := do
  let convention ← num
  let parameters ← regs
  let returns ← returnsD
  let variadicFrom ← opt
  let tailReserve ← tailD
  pure { convention, parameters, returns, variadicFrom, tailReserve }

def symbolD : D Symbol := do
  let name ← text
  let kind ← num
  let provenance ← num
  let trap ← num
  let returns ← num
  let sharesMemory ← flag
  let data ← opt
  pure { name, kind, provenance, trap, returns, sharesMemory, data }

def staticD : D Static := do
  let bytes ← blob
  let align ← num
  let mutability ← num
  let pointers ← list (pair num num)
  pure { bytes, align, mutability, pointers }

def stackD : D StackObj := do
  let size ← num
  let align ← num
  let addressTaken ← flag
  pure { size, align, addressTaken }

def flagsOf (n : Nat) : Flags :=
  let bit (k : Nat) := (n / 2 ^ k) % 2 == 1
  { entry := bit 0, exported := bit 1, generated := bit 2, tailCycle := bit 3
    noInline := bit 4, alwaysInline := bit 5, willreturn := bit 6 }

def instD (ops : Nat) : D Inst := do
  let op ← num
  let dest ← opt
  let operands ← fixed ops opt
  let immediate ← signed
  let access ← opt
  let symbol ← opt
  let stack ← opt
  let signature ← opt
  let arguments ← regs
  let aux ← num
  let debugVar ← opt
  let inlineSite ← opt
  let span ← spanD
  pure { op, dest, operands, immediate, access, symbol, stack, signature, arguments, aux,
         debugVar, inlineSite, span }

def caseD : D Case := do
  let value ← signed
  let target ← num
  let arguments ← regs
  pure { value, target, arguments }

def termD (targets : Nat) : D Term := do
  let position ← num
  let kind ← num
  let condition ← opt
  let value ← opt
  let ts ← fixed targets opt
  let targetArguments ← fixed targets regs
  let default ← opt
  let defaultArguments ← regs
  let cases ← list caseD
  let aux ← num
  let span ← spanD
  pure { position, kind, condition, value, targets := ts, targetArguments, default,
         defaultArguments, cases, aux, span }

def blockD : D Block := do
  let parameters ← regs
  let start ← num
  let count ← num
  let span ← spanD
  let terminatorStart ← num
  let terminatorCount ← num
  pure { parameters, start, count, span, terminatorStart, terminatorCount }

def maybeText : D (Option String) := do
  if (← flag) then some <$> text else pure none

def siteD : D Site := do
  let callee ← maybeText
  let call ← spanD
  let parent ← opt
  pure { callee, call, parent }

def variableD : D Variable := do
  let name ← maybeText
  let ty ← num
  let repr ← num
  let span ← spanD
  let storage ← opt
  let role ← num
  let optimisedOut ← flag
  pure { name, ty, repr, span, storage, role, optimisedOut }

def debugD : D DebugInfo := do
  let span ← spanD
  let sites ← list siteD
  let variables ← list variableD
  pure { span, sites, variables }

def functionD (ops targets : Nat) : D Function := do
  let symbol ← text
  let written ← text
  let moduleName ← text
  let span ← text
  let roots ← list text
  let bits ← num
  if bits ≥ 2 ^ 7 then fault "function flags with an unknown bit" else
  let arguments ← list argumentD
  let memory ← num
  let target ← targetD
  let convention ← num
  let returns ← returnsD
  let tailReserve ← tailD
  let parameters ← list paramD
  let blobs ← list (pair num text)
  let symbols ← list symbolD
  let statics ← list staticD
  let registers ← regs
  let stack ← list stackD
  let signatures ← list sigD
  let instructions ← list (instD ops)
  let entry ← num
  let blocks ← list blockD
  let terminators ← list (termD targets)
  let debug ← debugD
  pure { symbol, written, module := moduleName, span, roots, flags := flagsOf bits, arguments, memory, target,
         convention, returns, tailReserve, parameters, blobs, symbols, statics, registers, stack,
         signatures, instructions, entry, blocks, terminators, debug }

def moduleFile : D Module := do
  let m ← take 4
  if m.data != magic.data then fault "not an NMIR file (bad magic)" else
  let v ← num
  if v == 1 then fault "NMIR version 1 is refused: this reader reads version 2 only; rebuild with --emit-nmir" else
  if v != version then fault s!"NMIR version {v}, this reader reads {version}" else
  let producer ← text
  let maxOperands ← num
  let maxTargets ← num
  if maxOperands > 16 || maxTargets > 16 then fault "operand or target arity past 16" else
  let contract ← contractD
  let vocabulary ← list (pair text (list text))
  let files ← list (pair num text)
  let reprs ← list reprRow
  let functions ← list (functionD maxOperands maxTargets)
  let kernels ← list (pair text blob)
  let externals ← list text
  pure { producer, maxOperands, maxTargets, contract, vocabulary, files, reprs, functions, kernels,
         externals }

/-! ## Renderers (nyn `nmir_render.rs`)

The `Debug` text of each descriptor, rebuilt from the structured fields and the
vocabulary names.  The canon digests hash exactly this text. -/
namespace Render

/-- The name the table `table` gives `code`, or `?` (the validator refuses such a file first). -/
def name (m : Module) (table : String) (code : Nat) : String :=
  match m.vocabulary.find? (·.1 == table) with
  | some (_, entries) => entries.getD code "?"
  | none => "?"

/-- A Rust `{:?}` of a `String`: quoted, with the escapes the linker names use. -/
def dbgStr (s : String) : String :=
  "\"" ++ s.foldl (fun acc c =>
    acc ++ (match c with
      | '"' => "\\\""
      | '\\' => "\\\\"
      | '\n' => "\\n"
      | '\r' => "\\r"
      | '\t' => "\\t"
      | c => c.toString)) "" ++ "\""

def dbgVec (xs : Array String) : String :=
  "[" ++ ", ".intercalate (xs.toList.map dbgStr) ++ "]"

def reprText (m : Module) (r : ReprRow) : String :=
  let lane := match r.lane with
    | none => "None"
    | some l => "Some(" ++ name m "lane_shape" l ++ ")"
  "ValueRepr { class: " ++ name m "value_class" r.klass ++ ", bits: " ++ toString r.bits ++
    ", passing: " ++ name m "passing" r.passing ++ ", lane: " ++ lane ++ " }"

/-- `ValueRepr`, from the representation table entry `i`. -/
def reprAt (m : Module) (i : Nat) : String :=
  match m.reprs[i]? with
  | some r => reprText m r
  | none => "?"

def arguments (args : Array Argument) : String :=
  "[" ++ ", ".intercalate (args.toList.map fun a =>
    "LlvmArgument { uncaptured: " ++ toString a.uncaptured ++ ", readonly: " ++ toString a.readonly ++
      ", noalias: " ++ toString a.noalias ++ " }") ++ "]"

def memory (m : Module) (code : Nat) : String := name m "llvm_memory" code

def convention (m : Module) (code : Nat) : String := name m "calling_convention" code

def trap (m : Module) (code : Nat) : String := name m "trap_fact" code

def returnFact (m : Module) (code : Nat) : String := name m "return_fact" code

def returns (m : Module) (r : Returns) : String :=
  let boundary := match r.boundary with
    | none => "None"
    | some b => "Some(" ++ reprAt m b ++ ")"
  "Returns { kind: " ++ name m "return_kind" r.kind ++ ", repr: " ++ reprAt m r.repr ++
    ", boundary: " ++ boundary ++ " }"

def tail (t : Tail) : String :=
  "TailReserve { positions: " ++ toString t.positions ++ ", aggregate_bytes: " ++ toString t.aggregateBytes ++ " }"

def parameter (m : Module) (p : Param) : String :=
  let home := match p.home with
    | none => "None"
    | some h => "Some(StackId(" ++ toString h ++ "))"
  "Parameter { repr: " ++ reprAt m p.repr ++ ", register: RegId(" ++ toString p.register ++
    "), home: " ++ home ++ ", shares_result: " ++ toString p.sharesResult ++ " }"

def signature (m : Module) (s : Sig) : String :=
  let variadic := match s.variadicFrom with
    | none => "None"
    | some f => "Some(" ++ toString f ++ ")"
  "Signature { convention: " ++ convention m s.convention ++ ", parameters: [" ++
    ", ".intercalate (s.parameters.toList.map (reprAt m)) ++ "], returns: " ++
    returns m s.returns ++ ", variadic_from: " ++ variadic ++ ", tail_reserve: " ++
    tail s.tailReserve ++ " }"

/-- `TargetDescription`, every field in declaration order. -/
def target (m : Module) (t : Target) : String :=
  let sp := t.spec
  let unwind := match t.unwindFormat with
    | none => "None"
    | some u => "Some(" ++ name m "unwind_format" u ++ ")"
  "TargetDescription { triple: TargetTriple { architecture: " ++ name m "architecture" t.architecture ++
    ", operating_system: " ++ name m "operating_system" t.operatingSystem ++
    ", environment: " ++ name m "environment" t.environment ++ " }, " ++
  "spec: TargetSpec { pointer_bits: " ++ toString sp.pointerBits ++
    ", machine_flags: " ++ toString sp.machineFlags ++
    ", interference_exponent: " ++ toString sp.interferenceExponent ++
    ", object_max_exponent: " ++ toString sp.objectMaxExponent ++
    ", stack_exponent: " ++ toString sp.stackExponent ++ " }, " ++
  "object_format: " ++ name m "object_format" t.objectFormat ++
    ", debug_format: " ++ name m "debug_format" t.debugFormat ++
    ", unwind_format: " ++ unwind ++
    ", relocation_model: " ++ name m "relocation_model" t.relocationModel ++ ", " ++
  "linker: LinkerDriver { program: " ++ dbgStr t.linkerProgram ++
    ", arguments: " ++ dbgVec t.linkerArguments ++ " }, " ++
  "stack_align: " ++ toString t.stackAlign ++ ", shadow_space: " ++ toString t.shadowSpace ++
    ", function_align: " ++ toString t.functionAlign ++
    ", minimum_object_align: " ++ toString t.minimumObjectAlign ++ ", " ++
  "uses_frame_pointer: " ++ toString t.usesFramePointer ++
    ", uses_red_zone: " ++ toString t.usesRedZone ++
    ", generates_code: " ++ toString t.generatesCode ++
    ", c_convention: " ++ name m "calling_convention" t.cConvention ++
    ", isa_level: " ++ name m "isa_level" t.isaLevel ++ ", " ++
  "destructive_interference_bytes: " ++ toString t.destructiveInterferenceBytes ++
    ", page_bytes: " ++ toString t.pageBytes ++
    ", allocation_granularity_bytes: " ++ toString t.allocationGranularityBytes ++ " }"

end Render

/-! ## Validation (nyn `docs/nmir.md` §3.2, `nmir_check.rs`)

What a decoder refuses beyond the byte grammar: the header's arities, the
vocabulary's tables, every code against its table, every index against the
table it addresses, the first-use numbering of representations, the terminator
extents, and the external list. -/

/-- A fold that stops at the first error; tail-recursive over the index. -/
def foldE {α β : Type} (xs : Array α) (f : β → α → Except String β) (i : Nat) (acc : β) :
    Except String β :=
  if h : i < xs.size then
    match f acc xs[i] with
    | .ok b => foldE xs f (i + 1) b
    | .error e => .error e
  else .ok acc
termination_by xs.size - i

def optBelow (o : Option Nat) (n : Nat) : Bool :=
  match o with
  | some v => v < n
  | none => true

def allBelow (xs : Array Nat) (n : Nat) : Bool := xs.all (· < n)

/-- The size of vocabulary table `table` (0 when absent). -/
def sizeOf (m : Module) (table : String) : Nat :=
  match m.vocabulary.find? (·.1 == table) with
  | some (_, entries) => entries.size
  | none => 0

/-- Representations: first used in the encoder's walk order, each once. -/
structure Order where
  seen : Array Bool
  next : Nat

def Order.repr (o : Order) (r : Nat) : Except String Order :=
  match o.seen[r]? with
  | none => .error s!"repr {r} past the table"
  | some true => .ok o
  | some false =>
    if r != o.next then .error s!"repr {r} first used where repr {o.next} was due"
    else .ok { seen := o.seen.modify r (fun _ => true), next := o.next + 1 }

def Order.optRepr (o : Order) (r : Option Nat) : Except String Order :=
  match r with
  | none => .ok o
  | some x => o.repr x

/-- One function's uses, in the encoder's walk (`nmir_check.rs` `Order::function`). -/
def Order.function (o : Order) (f : Function) : Except String Order := do
  let o ← o.repr f.returns.repr
  let o ← o.optRepr f.returns.boundary
  let o ← foldE f.parameters (fun o p => o.repr p.repr) 0 o
  let o ← foldE f.registers (fun o r => o.repr r) 0 o
  let o ← foldE f.signatures (fun o s => do
    let o ← foldE s.parameters (fun o r => o.repr r) 0 o
    let o ← o.repr s.returns.repr
    o.optRepr s.returns.boundary) 0 o
  let o ← foldE (f.instructions.filterMap (·.access)) (fun o r => o.repr r) 0 o
  foldE f.debug.variables (fun o v => o.repr v.repr) 0 o

def interningOk (m : Module) : Except String Unit :=
  let distinct : Std.HashSet ReprRow := m.reprs.foldl (fun s r => s.insert r) {}
  if distinct.size != m.reprs.size then .error "a representation appears twice"
  else
    let o0 : Order := ⟨Array.replicate m.reprs.size false, 0⟩
    match foldE m.functions (fun o f => Order.function o f) 0 o0 with
    | .error e => .error e
    | .ok o =>
      if o.next != m.reprs.size then .error "a representation no function uses"
      else .ok ()

def functionOk (m : Module) (f : Function) : Except String Unit :=
  let reprs := m.reprs.size
  let registers := f.registers.size
  let symbols := f.symbols.size
  let stack := f.stack.size
  let signatures := f.signatures.size
  let sites := f.debug.sites.size
  let variables := f.debug.variables.size
  let blocks := f.blocks.size
  let terminators := f.terminators.size
  let sz (t : String) := sizeOf m t
  let reprOk (r : Nat) := r < reprs
  let retOk (r : Returns) := sz "return_kind" > r.kind && reprOk r.repr && optBelow r.boundary reprs
  if !(sz "llvm_memory" > f.memory && sz "calling_convention" > f.convention && retOk f.returns
      && optBelow (f.returns.boundary) reprs) then
    .error "a descriptor code or representation out of range"
  else
  let t := f.target
  if !(sz "architecture" > t.architecture && sz "operating_system" > t.operatingSystem
      && sz "environment" > t.environment && sz "object_format" > t.objectFormat
      && sz "debug_format" > t.debugFormat && (t.unwindFormat.all (· < sz "unwind_format"))
      && sz "relocation_model" > t.relocationModel && sz "calling_convention" > t.cConvention
      && sz "isa_level" > t.isaLevel) then
    .error "the target holds a code past its vocabulary table"
  else if !(f.parameters.all fun p => reprOk p.repr && p.register < registers && optBelow p.home stack) then
    .error "a parameter holds an index out of range"
  else if !(f.signatures.all fun s => sz "calling_convention" > s.convention
      && allBelow s.parameters reprs && retOk s.returns && sz "return_kind" > s.returns.kind) then
    .error "a signature holds a code or representation out of range"
  else if !(allBelow f.registers reprs) then .error "a register holds a representation out of range"
  else
  let slots := f.blobs.map (·.1)
  let increasing := (slots.toList.zip (slots.toList.drop 1)).all (fun (a, b) => a < b)
  if !(increasing && allBelow slots symbols) then .error "blob slots not increasing or past the symbol table"
  else if !(f.symbols.all fun s => sz "symbol_kind" > s.kind && sz "provenance" > s.provenance
      && sz "trap_fact" > s.trap && sz "return_fact" > s.returns && optBelow s.data f.statics.size) then
    .error "a symbol with a code or static index out of range"
  else if !(f.statics.all fun d => sz "mutability" > d.mutability && d.pointers.all (·.2 < symbols)) then
    .error "a static with a code or pointer target out of range"
  else if !(f.instructions.all fun i =>
      sz "opcode" > i.op && optBelow i.dest registers && i.operands.all (optBelow · registers)
      && optBelow i.symbol symbols && optBelow i.stack stack && optBelow i.signature signatures
      && allBelow i.arguments registers && optBelow i.access reprs && optBelow i.debugVar variables
      && optBelow i.inlineSite sites) then
    .error "an instruction with a code or index out of range"
  else if !(if blocks = 0 then f.entry = 0 else f.entry < blocks) then .error "entry block out of range"
  else
  let instructions := f.instructions.size
  let termOk (t : Term) : Bool :=
    sz "terminator" > t.kind && optBelow t.condition registers && optBelow t.value registers
      && t.targets.all (optBelow · blocks) && t.targetArguments.all (allBelow · registers)
      && optBelow t.default blocks && allBelow t.defaultArguments registers
      && t.cases.all (fun c => c.target < blocks && allBelow c.arguments registers)
  if !(f.blocks.all fun b => b.start + b.count ≤ instructions && allBelow b.parameters registers
      && b.terminatorStart + b.terminatorCount ≤ terminators
      && (b.firstTerminator f.terminators).all (fun t => t.position ≤ b.count)) then
    .error "a block holds an index or code out of range"
  else if !(f.terminators.all termOk) then .error "a terminator holds an index or code out of range"
  else if !(f.debug.sites.all fun s => optBelow s.parent sites) then
    .error "an inline site names a parent past the table"
  else if !(f.debug.variables.all fun v => reprOk v.repr && optBelow v.storage stack
      && sz "variable_role" > v.role) then
    .error "a debug variable holds an index or code out of range"
  else .ok ()

/-- The sorted, unique set of symbol names no function defines. -/
def externalsOf (fs : Array Function) : Array String :=
  let defined : Std.HashSet String := fs.foldl (fun s f =>
    f.blobs.foldl (fun s b => s.insert b.2) (s.insert f.symbol)) {}
  let names : Std.HashSet String := fs.foldl (fun s f =>
    f.symbols.foldl (fun s x => if x.name.isEmpty || defined.contains x.name then s else s.insert x.name) s) {}
  (names.toList.mergeSort (fun a b => decide (a ≤ b))).toArray

def validate (m : Module) : Except String Unit :=
  if m.maxOperands != 3 || m.maxTargets != 2 then
    .error s!"arities {m.maxOperands} operand(s) / {m.maxTargets} target(s); NMIR v2 has 3 / 2"
  else if m.vocabulary.map (·.1) != vocabularyTables then
    .error "vocabulary tables are not NMIR v2's"
  else if !(m.contract.mode < sizeOf m "optimization_mode") then
    .error "the optimisation mode is past its vocabulary table"
  else
    let aux := m.vocabulary.filter (fun (n, _) => n == "opcode_aux" || n == "terminator_aux")
    let known := m.vocabulary.map (·.1)
    let badAux := aux.any fun (_, entries) => entries.any fun e =>
      (e.splitOn "+").any fun part => !part.isEmpty && !known.contains part
    if badAux then .error "an auxiliary table names an unknown table"
    else if !(m.reprs.all fun r => r.klass < sizeOf m "value_class" && r.passing < sizeOf m "passing"
        && (r.lane.all (· < sizeOf m "lane_shape"))) then
      .error "a repr holds a code past its vocabulary table"
    else match interningOk m with
    | .error e => .error e
    | .ok () =>
      match foldE m.functions (fun (i : Nat) f => match functionOk m f with
          | .ok () => .ok (i + 1)
          | .error e => .error s!"function {i} ({f.symbol}): {e}") 0 0 with
      | .error e => .error e
      | .ok _ =>
        if m.externals != externalsOf m.functions then
          .error "the external list is not the sorted, unique set of names no function defines"
        else .ok ()

/-- Decode a whole NMIR v2 file and validate it; every byte must be consumed. -/
def decode (b : ByteArray) : Except String Module :=
  match (moduleFile.run 0).run b with
  | .ok (m, i) =>
    if i = b.size then (validate m).map (fun () => m)
    else .error s!"{b.size - i} trailing byte(s) at offset {i}"
  | .error e => .error e

/-- Decode, re-encode, and require the same bytes. -/
def roundTrip (b : ByteArray) : Except String Module :=
  match decode b with
  | .ok m => if (encode m).data == b.data then .ok m else .error "re-encoding differs from the input"
  | .error e => .error e

/-! ## A hand-built module, round-tripped -/

/-- A module with no functions: every vocabulary table present, one entry each. -/
def sample : Module :=
  { producer := "Nyn 0.1.0", maxOperands := 3, maxTargets := 2
    contract := { mode := 0, examinationBudget := 1, coalescingBudget := 2,
                  honorsAlwaysInline := true, keepsBoundsChecks := false, traceProbes := false,
                  cTrace := false, inlineBudget := 3, aggregateBudget := 4, unrollBudget := 5,
                  leafInlineBudget := 6, leafInlineGrowth := 7, leafInlineRounds := 8,
                  inlineRounds := 9 }
    vocabulary := vocabularyTables.map (fun t => (t, if t == "opcode_aux" || t == "terminator_aux" then #[""] else #[t ++ "-entry"]))
    files := #[(0, "m.nyn")]
    reprs := #[]
    functions := #[]
    kernels := #[("k", ⟨#[3, 2, 35, 7]⟩)]
    externals := #[] }

#guard match decode (encode sample) with
  | .ok m => (encode m).data == (encode sample).data
  | .error _ => false

-- A truncated file is refused, not misread.
#guard match decode ((encode sample).extract 0 ((encode sample).size - 1)) with
  | .ok _ => false
  | .error _ => true

-- A version 1 file is refused by version, not misread.
#guard match decode ((magic.push 1).append ((encode sample).extract 5 (encode sample).size)) with
  | .ok _ => false
  | .error e => e.startsWith "NMIR version 1 is refused"

-- A non-shortest LEB128 number is refused.
#guard (num.run 0 |>.run ⟨#[0x80, 0x00]⟩ |> fun r => match r with | .ok _ => false | .error _ => true)

end NynPlugin.NMIR
