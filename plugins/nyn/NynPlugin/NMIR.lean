import Std.Data.HashSet
/-!
# NMIR v1: nyn's optimised whole-program MIR as bytes

`nyn build --emit-nmir <file>` writes a program's optimised MIR, at the point
nyn's canon digests are taken, in the format specified by nyn's `docs/nmir.md`.
This module holds that format's data types, a total decoder
`decode : ByteArray → Except String Module` and the encoder
`encode : Module → ByteArray`.

The types are NMIR's own and deliberately self-contained: they mirror the file,
not Noema's kernel, so this module depends on nothing else in `Noema`.

**Round trip.** `encode` is the inverse of `decode` on every file nyn writes: the
decoder accepts exactly the canonical encoding (shortest LEB128, flags `0`/`1`,
tags `0`/`1`, every byte consumed), so `encode (decode b) = b` whenever `decode b`
succeeds.  That is checked here by `#guard` on a hand-built module and by
`noema-nmir-test` on real files; it is not proved.

Encoding conventions (as in the spec):
* `number`: unsigned LEB128, shortest form, below `2^64`;
* `optional`: `0` for none, `n + 1` for `some n`;
* `flag`: one byte, `0` or `1`;
* `signed`: an `i128` as 16 bytes little endian (two's complement), held here as
  a `Nat` below `2^128`;
* `text`/`blob`: a `number` length, then that many bytes (text is UTF-8).
-/
namespace NynPlugin.NMIR

/-- The four bytes every NMIR file starts with: `NMIR`. -/
def magic : ByteArray := ⟨#[0x4E, 0x4D, 0x49, 0x52]⟩

/-- The format version this module reads and writes. -/
def version : Nat := 1

/-! ## Data types -/

/-- A value representation: `value_class` and `passing` codes, width, form index. -/
structure ReprRow where
  klass : Nat
  bits : Nat
  passing : Nat
  form : Nat

structure Flags where
  entry : Bool
  exported : Bool
  generated : Bool
  tailCycle : Bool
  noInline : Bool
  alwaysInline : Bool
  willreturn : Bool

/-- Function-level descriptors, each a form index. -/
structure Descriptors where
  arguments : Nat
  memory : Nat
  target : Nat
  convention : Nat
  returns : Nat
  tailReserve : Nat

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

structure Case where
  value : Nat
  target : Nat
  arguments : Array Nat

structure Term where
  kind : Nat
  condition : Option Nat
  value : Option Nat
  targets : Array (Option Nat)
  targetArguments : Array (Array Nat)
  default : Option Nat
  defaultArguments : Array Nat
  cases : Array Case
  aux : Nat

structure Block where
  parameters : Array Nat
  start : Nat
  count : Nat
  /-- The terminator, with how many of the block's instructions precede it. -/
  terminator : Option (Nat × Term)

structure Function where
  symbol : String
  written : String
  span : String
  roots : Array String
  flags : Flags
  descriptors : Descriptors
  parameters : Array Nat
  blobs : Array (Nat × String)
  symbols : Array Symbol
  statics : Array Static
  registers : Array Nat
  stack : Array StackObj
  signatures : Array Nat
  instructions : Array Inst
  entry : Nat
  blocks : Array Block

structure Module where
  producer : String
  maxOperands : Nat
  maxTargets : Nat
  vocabulary : Array (String × Array String)
  forms : Array String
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
  putOpt i.inlineSite o

def putCase (c : Case) (o : ByteArray) : ByteArray :=
  putRegs c.arguments (putNum c.target (putSigned c.value o))

def putTerm (t : Term) (o : ByteArray) : ByteArray :=
  let o := putNum t.kind o
  let o := putOpt t.condition o
  let o := putOpt t.value o
  let o := putFixed putOpt t.targets o
  let o := putFixed putRegs t.targetArguments o
  let o := putOpt t.default o
  let o := putRegs t.defaultArguments o
  let o := putArr putCase t.cases o
  putNum t.aux o

def putBlock (b : Block) (o : ByteArray) : ByteArray :=
  let o := putNum b.count (putNum b.start (putRegs b.parameters o))
  match b.terminator with
  | none => putNum 0 o
  | some (p, t) => putTerm t (putNum p (putNum 1 o))

def putSymbol (s : Symbol) (o : ByteArray) : ByteArray :=
  let o := putNum s.returns (putNum s.trap (putNum s.provenance (putNum s.kind (putText s.name o))))
  putOpt s.data (putFlag s.sharesMemory o)

def putStatic (s : Static) (o : ByteArray) : ByteArray :=
  let o := putNum s.mutability (putNum s.align (putBlob s.bytes o))
  putArr (fun (p : Nat × Nat) o => putNum p.2 (putNum p.1 o)) s.pointers o

def putFunction (f : Function) (o : ByteArray) : ByteArray :=
  let o := putText f.span (putText f.written (putText f.symbol o))
  let o := putArr putText f.roots o
  let o := putNum f.flags.bits o
  let d := f.descriptors
  let o := [d.arguments, d.memory, d.target, d.convention, d.returns, d.tailReserve].foldl
    (fun o n => putNum n o) o
  let o := putRegs f.parameters o
  let o := putArr (fun (b : Nat × String) o => putText b.2 (putNum b.1 o)) f.blobs o
  let o := putArr putSymbol f.symbols o
  let o := putArr putStatic f.statics o
  let o := putRegs f.registers o
  let o := putArr (fun (s : StackObj) o => putFlag s.addressTaken (putNum s.align (putNum s.size o))) f.stack o
  let o := putRegs f.signatures o
  let o := putArr putInst f.instructions o
  let o := putNum f.entry o
  putArr putBlock f.blocks o

def encode (m : Module) : ByteArray :=
  let o := magic
  let o := putNum version o
  let o := putText m.producer o
  let o := putNum m.maxTargets (putNum m.maxOperands o)
  let o := putArr (fun (v : String × Array String) o => putArr putText v.2 (putText v.1 o)) m.vocabulary o
  let o := putArr putText m.forms o
  let o := putArr (fun (r : ReprRow) o => putNum r.form (putNum r.passing (putNum r.bits (putNum r.klass o)))) m.reprs o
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

def inst (ops : Nat) : D Inst := do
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
  pure { op, dest, operands, immediate, access, symbol, stack, signature, arguments, aux, debugVar, inlineSite }

def case : D Case := do
  let value ← signed
  let target ← num
  let arguments ← regs
  pure { value, target, arguments }

def term (targets : Nat) : D Term := do
  let kind ← num
  let condition ← opt
  let value ← opt
  let ts ← fixed targets opt
  let targetArguments ← fixed targets regs
  let default ← opt
  let defaultArguments ← regs
  let cases ← list case
  let aux ← num
  pure { kind, condition, value, targets := ts, targetArguments, default, defaultArguments, cases, aux }

def block (targets : Nat) : D Block := do
  let parameters ← regs
  let start ← num
  let count ← num
  let tag ← num
  match tag with
  | 0 => pure { parameters, start, count, terminator := none }
  | 1 =>
    let p ← num
    let t ← term targets
    pure { parameters, start, count, terminator := some (p, t) }
  | _ => fault "terminator tag other than 0 or 1"

def symbol : D Symbol := do
  let name ← text
  let kind ← num
  let provenance ← num
  let trap ← num
  let returns ← num
  let sharesMemory ← flag
  let data ← opt
  pure { name, kind, provenance, trap, returns, sharesMemory, data }

def static : D Static := do
  let bytes ← blob
  let align ← num
  let mutability ← num
  let pointers ← list (pair num num)
  pure { bytes, align, mutability, pointers }

def stackObj : D StackObj := do
  let size ← num
  let align ← num
  let addressTaken ← flag
  pure { size, align, addressTaken }

def flagsOf (n : Nat) : Flags :=
  let bit (k : Nat) := (n / 2 ^ k) % 2 == 1
  { entry := bit 0, exported := bit 1, generated := bit 2, tailCycle := bit 3
    noInline := bit 4, alwaysInline := bit 5, willreturn := bit 6 }

def function (ops targets : Nat) : D Function := do
  let symbol ← text
  let written ← text
  let span ← text
  let roots ← list text
  let bits ← num
  if bits ≥ 2 ^ 7 then fault "function flags with an unknown bit" else
  let arguments ← num
  let memory ← num
  let target ← num
  let convention ← num
  let returns ← num
  let tailReserve ← num
  let parameters ← regs
  let blobs ← list (pair num text)
  let symbols ← list NMIR.symbol
  let statics ← list static
  let registers ← regs
  let stack ← list stackObj
  let signatures ← regs
  let instructions ← list (inst ops)
  let entry ← num
  let blocks ← list (block targets)
  pure { symbol, written, span, roots, flags := flagsOf bits
         descriptors := { arguments, memory, target, convention, returns, tailReserve }
         parameters, blobs, symbols, statics, registers, stack, signatures, instructions, entry, blocks }

def reprRow : D ReprRow := do
  let klass ← num
  let bits ← num
  let passing ← num
  let form ← num
  pure { klass, bits, passing, form }

def module : D Module := do
  let m ← take 4
  if m.data != magic.data then fault "not an NMIR file (bad magic)" else
  let v ← num
  if v != version then fault s!"NMIR version {v}, this reader reads {version}" else
  let producer ← text
  let maxOperands ← num
  let maxTargets ← num
  if maxOperands > 16 || maxTargets > 16 then fault "operand or target arity past 16" else
  let vocabulary ← list (pair text (list text))
  let forms ← list text
  let reprs ← list reprRow
  let functions ← list (function maxOperands maxTargets)
  let kernels ← list (pair text blob)
  let externals ← list text
  pure { producer, maxOperands, maxTargets, vocabulary, forms, reprs, functions, kernels, externals }

/-! ## Validation (nyn `docs/nmir.md` §3.2)

What a decoder refuses beyond the byte grammar, the same checks as nyn's
`modules/nyn-build/src/nmir_check.rs`: the header's arities, the vocabulary's
tables, every code against its table, every index against the table it names,
canonical interning of forms and representations, increasing blob slots, and
the external list.  A file that passes is one nyn's encoder writes for the
decoded module. -/

/-- The vocabulary tables NMIR v1 holds, in order. -/
def vocabularyTables : Array String :=
  #["opcode", "terminator", "symbol_kind", "provenance", "mutability", "value_class", "passing"]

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

/-- Each vocabulary table's size, in `vocabularyTables` order. -/
def codeSizes (m : Module) : Array Nat := m.vocabulary.map (·.2.size)

def termOk (sizes : Array Nat) (blocks registers : Nat) (t : Term) : Bool :=
  t.kind < sizes.getD 1 0 && optBelow t.condition registers && optBelow t.value registers
    && t.targets.all (optBelow · blocks) && t.targetArguments.all (allBelow · registers)
    && optBelow t.default blocks && allBelow t.defaultArguments registers
    && t.cases.all (fun c => c.target < blocks && allBelow c.arguments registers)

def instOk (sizes : Array Nat) (f : Function) (i : Inst) : Bool :=
  let registers := f.registers.size
  i.op < sizes.getD 0 0 && optBelow i.dest registers && i.operands.all (optBelow · registers)
    && optBelow i.symbol f.symbols.size && optBelow i.stack f.stack.size
    && optBelow i.signature f.signatures.size && allBelow i.arguments registers

def functionOk (sizes : Array Nat) (f : Function) : Except String Unit :=
  let symbols := f.symbols.size
  let registers := f.registers.size
  let blocks := f.blocks.size
  let slots := f.blobs.map (·.1)
  let increasing := (slots.toList.zip (slots.toList.drop 1)).all (fun (a, b) => a < b)
  if !(increasing && allBelow slots symbols) then .error "blob slots not increasing or past the symbol table"
  else if !(f.symbols.all fun s => s.kind < sizes.getD 2 0 && s.provenance < sizes.getD 3 0
      && optBelow s.data f.statics.size) then .error "a symbol with a code or static index out of range"
  else if !(f.statics.all fun d => d.mutability < sizes.getD 4 0 && d.pointers.all (·.2 < symbols)) then
    .error "a static with a code or pointer target out of range"
  else if !(f.instructions.all (instOk sizes f)) then .error "an instruction with a code or index out of range"
  else if !(if blocks = 0 then f.entry = 0 else f.entry < blocks) then .error "entry block out of range"
  else if !(f.blocks.all fun b => b.start + b.count ≤ f.instructions.size && allBelow b.parameters registers
      && match b.terminator with
         | none => true
         | some (p, t) => p ≤ b.count && termOk sizes blocks registers t) then
    .error "a block holds an index or code out of range"
  else .ok ()

/-- First-use numbering of forms and representations. -/
structure Order where
  forms : Array Bool
  reprs : Array Bool
  nextForm : Nat
  nextRepr : Nat

def Order.form (o : Order) (f : Nat) : Except String Order :=
  match o.forms[f]? with
  | none => .error s!"form {f} past the table"
  | some true => .ok o
  | some false =>
    if f != o.nextForm then .error s!"form {f} first used where form {o.nextForm} was due"
    else match o with
      | ⟨fs, rs, nf, nr⟩ => .ok ⟨fs.modify f (fun _ => true), rs, nf + 1, nr⟩

def Order.repr (m : Module) (o : Order) (r : Nat) : Except String Order :=
  match o.reprs[r]? with
  | none => .error s!"repr {r} past the table"
  | some true => .ok o
  | some false =>
    if r != o.nextRepr then .error s!"repr {r} first used where repr {o.nextRepr} was due"
    else
      let form := (m.reprs[r]?.map (·.form)).getD (2 ^ 64)
      match o with
      | ⟨fs, rs, nf, nr⟩ => Order.form ⟨fs, rs.modify r (fun _ => true), nf, nr + 1⟩ form

/-- One function's uses, in nyn's encoder order. -/
def Order.function (m : Module) (o : Order) (f : Function) : Except String Order :=
  let d := f.descriptors
  let firstForms := #[d.arguments, d.memory, d.target, d.convention, d.returns, d.tailReserve]
    ++ f.parameters ++ f.symbols.flatMap (fun s => #[s.trap, s.returns])
  match foldE firstForms Order.form 0 o with
  | .error e => .error e
  | .ok o =>
    match foldE f.registers (Order.repr m) 0 o with
    | .error e => .error e
    | .ok o =>
      match foldE f.signatures Order.form 0 o with
      | .error e => .error e
      | .ok o => foldE (f.instructions.filterMap (·.access)) (Order.repr m) 0 o

def interningOk (m : Module) : Except String Unit :=
  let texts : Std.HashSet String := m.forms.foldl (fun s x => s.insert x) {}
  let reprForms : Std.HashSet Nat := m.reprs.foldl (fun s r => s.insert r.form) {}
  if texts.size != m.forms.size then .error "a form appears twice"
  else if reprForms.size != m.reprs.size then .error "a representation appears twice"
  else
    let o0 : Order := ⟨Array.replicate m.forms.size false, Array.replicate m.reprs.size false, 0, 0⟩
    match foldE m.functions (Order.function m) 0 o0 with
    | .error e => .error e
    | .ok o =>
      if o.nextForm != m.forms.size || o.nextRepr != m.reprs.size then
        .error "a form or representation no function uses"
      else .ok ()

/-- The sorted, unique set of symbol names no function defines. -/
def externalsOf (fs : Array Function) : Array String :=
  let defined : Std.HashSet String := fs.foldl (fun s f =>
    f.blobs.foldl (fun s b => s.insert b.2) (s.insert f.symbol)) {}
  let names : Std.HashSet String := fs.foldl (fun s f =>
    f.symbols.foldl (fun s x => if x.name.isEmpty || defined.contains x.name then s else s.insert x.name) s) {}
  (names.toList.mergeSort (fun a b => decide (a ≤ b))).toArray

def validate (m : Module) : Except String Unit :=
  let sizes := codeSizes m
  if m.maxOperands != 3 || m.maxTargets != 2 then
    .error s!"arities {m.maxOperands} operand(s) / {m.maxTargets} target(s); NMIR v1 has 3 / 2"
  else if m.vocabulary.map (·.1) != vocabularyTables then .error "vocabulary tables are not NMIR v1's seven"
  else match interningOk m with
    | .error e => .error e
    | .ok () =>
      if !(m.reprs.all fun r => r.klass < sizes.getD 5 0 && r.passing < sizes.getD 6 0) then
        .error "a repr holds a code past its vocabulary table"
      else
        match foldE m.functions (fun (i : Nat) f => match functionOk sizes f with
            | .ok () => .ok (i + 1)
            | .error e => .error s!"function {i} ({f.symbol}): {e}") 0 0 with
        | .error e => .error e
        | .ok _ =>
          if m.externals != externalsOf m.functions then
            .error "the external list is not the sorted, unique set of names no function defines"
          else .ok ()

/-- Decode a whole NMIR v1 file and validate it; every byte must be consumed. -/
def decode (b : ByteArray) : Except String Module :=
  match (module.run 0).run b with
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

def sample : Module :=
  { producer := "Nyn 0.1.0", maxOperands := 3, maxTargets := 2
    vocabulary := #[("opcode", #["int-const", "runtime-check"]), ("terminator", #["branch", "return"]),
                    ("symbol_kind", #["function", "data"]), ("provenance", #["defined", "foreign"]),
                    ("mutability", #["constant"]), ("value_class", #["Integer"]),
                    ("passing", #["Undecided", "ByAddress", "InRegister"])]
    forms := #["Win64", "ValueRepr { class: Integer, bits: 32, passing: InRegister, lane: None }"]
    reprs := #[{ klass := 0, bits := 32, passing := 2, form := 1 }]
    functions := #[
      { symbol := "nyn.m.f", written := "f", span := "m.nyn:1:1", roots := #["entry"]
        flags := flagsOf 1, descriptors := ⟨0, 0, 0, 0, 0, 0⟩
        parameters := #[0], blobs := #[(1, "nyn.m.f.blob0")]
        symbols := #[{ name := "puts", kind := 0, provenance := 1, trap := 0, returns := 0
                       sharesMemory := false, data := none },
                     { name := "nyn.m.f.blob0", kind := 1, provenance := 0, trap := 0, returns := 0
                       sharesMemory := true, data := some 0 }]
        statics := #[{ bytes := ⟨#[1, 2, 3, 200]⟩, align := 8, mutability := 0, pointers := #[(0, 0)] }]
        registers := #[0, 0]
        stack := #[{ size := 16, align := 8, addressTaken := true }]
        signatures := #[0]
        instructions := #[
          { op := 0, dest := some 1, operands := #[none, none, none], immediate := 2 ^ 128 - 1
            access := none, symbol := none, stack := none, signature := none, arguments := #[]
            aux := 0, debugVar := none, inlineSite := none },
          { op := 1, dest := none, operands := #[some 1, none, some 0], immediate := 300
            access := some 0, symbol := some 1, stack := some 0, signature := some 0
            arguments := #[0, 1], aux := 7, debugVar := some 3, inlineSite := some 0 }]
        entry := 0
        blocks := #[
          { parameters := #[], start := 0, count := 2
            terminator := some (2, { kind := 1, condition := none, value := some 1
                                     targets := #[none, none], targetArguments := #[#[], #[]]
                                     default := none, defaultArguments := #[]
                                     cases := #[{ value := 5, target := 0, arguments := #[1] }], aux := 0 }) },
          { parameters := #[0], start := 2, count := 0, terminator := none }] }]
    kernels := #[("k", ⟨#[3, 2, 35, 7]⟩)]
    externals := #["puts"] }

#guard match decode (encode sample) with
  | .ok m => (encode m).data == (encode sample).data
  | .error _ => false

#guard match decode (encode sample) with
  | .ok m => m.counts.instructions == 2 && m.counts.blocks == 2 && m.functions.size == 1
  | .error _ => false

-- A truncated file is refused, not misread.
#guard match decode ((encode sample).extract 0 ((encode sample).size - 1)) with
  | .ok _ => false
  | .error _ => true

-- A non-shortest LEB128 number is refused.
#guard (num.run 0 |>.run ⟨#[0x80, 0x00]⟩ |> fun r => match r with | .ok _ => false | .error _ => true)

-- A module whose instruction names a register past the table is refused.
#guard match decode (encode { sample with functions := sample.functions.map (fun f => { f with registers := #[0] }) }) with
  | .ok _ => false
  | .error _ => true

-- A module with an unused form is refused.
#guard match decode (encode { sample with forms := sample.forms.push "unused" }) with
  | .ok _ => false
  | .error _ => true

end NynPlugin.NMIR
