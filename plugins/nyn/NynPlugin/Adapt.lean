import NynPlugin.NmirValue
import NynPlugin.Lower
import Noema.Lib.StrBytes
/-!
# `NynPlugin.Adapt`: the NMIR value to `NynPlugin.Fn`, and the whole emitter (plugin, source side)

The adapter of WG-6234, written as a Noema definition: it is ingested into kernel objects
(`lean.NynPlugin.Adapt.*`) and committed by a transaction, like the lowering and the C printer.  Input: the
committed NMIR value object (`NynPlugin.NV.Module`).  Output: `NynPlugin.Fn` per function
(`NynPlugin.Mir`), which `NynPlugin.emitC` lowers and prints.

What it does, and nothing else:

* looks a register's representation up in the module's `reprs` table and names its class through the
  module's `value_class` vocabulary (`Integer`, `Float`, `Pointer`; any other class is refused: an
  aggregate or a vector never reaches a register of the valley);
* parses a signature or a result into `Rep`/`Ret`/`Sig` through the `return_kind` vocabulary (`None`,
  `Direct`, `Indirect`; a variadic signature is refused);
* cuts each block's instructions out of the function's instruction arena (up to the first terminator's
  `position`, or the block's `count`);
* turns the `i128` immediate (a `Nat` below `2^128`) into the signed `Int`, drops the symbol's other fields,
  and refuses a static with pointer relocations (the valley has none).

A refused function makes `emitModule` return `ECG_ADAPTER_REFUSED <symbol>` instead of C, which the shell
treats as failure; there is no partial output.
-/
namespace NynPlugin

namespace Adapt

def strEq (a b : String) : Bool := decide (a = b)

/-- The entries of the vocabulary table `table`. -/
def tableOf (vs : List (String × List String)) (table : String) : List String :=
  match vs with
  | [] => []
  | v :: rest => if strEq v.1 table then v.2 else tableOf rest table

/-- Entry `i` of a list of names, or `?`. -/
def nameAt (xs : List String) (i : Nat) : String :=
  match xs with
  | [] => "?"
  | x :: rest => match i with
    | 0 => x
    | k + 1 => nameAt rest k

def optAt (xs : List (Option Nat)) (i : Nat) : Option Nat :=
  match xs with
  | [] => none
  | x :: rest => match i with
    | 0 => x
    | k + 1 => optAt rest k

def signedOf (n : Nat) : Int :=
  if n < 170141183460469231731687303715884105728 then Int.ofNat n
  else Int.sub (Int.ofNat n) (Int.ofNat 340282366920938463463374607431768211456)

/-- The representation of table row `i`. -/
def repOf (vs : List (String × List String)) (reprs : Array NV.ReprRow) (i : Nat) : Option Rep :=
  match reprs[i]? with
  | none => none
  | some r =>
    let cls := nameAt (tableOf vs "value_class") r.klass
    if strEq cls "Integer" then some (Rep.mk Cls.int r.bits)
    else if strEq cls "Float" then some (Rep.mk Cls.float r.bits)
    else if strEq cls "Pointer" then some (Rep.mk Cls.ptr r.bits)
    else none

def repsOf (vs : List (String × List String)) (reprs : Array NV.ReprRow) : List Nat → Option (List Rep)
  | [] => some []
  | i :: rest =>
    match repOf vs reprs i with
    | none => none
    | some r =>
      match repsOf vs reprs rest with
      | none => none
      | some rs => some (r :: rs)

def retOf (vs : List (String × List String)) (reprs : Array NV.ReprRow) (r : NV.Returns) : Option Ret :=
  let kind := nameAt (tableOf vs "return_kind") r.kind
  if strEq kind "None" then some Ret.none
  else if strEq kind "Indirect" then some Ret.indirect
  else if strEq kind "Direct" then
    match repOf vs reprs r.repr with
    | none => none
    | some rp => some (Ret.direct rp)
  else none

def sigOf (vs : List (String × List String)) (reprs : Array NV.ReprRow) (s : NV.Sig) : Option Sig :=
  match s.variadicFrom with
  | some _ => none
  | none =>
    match repsOf vs reprs s.parameters with
    | none => none
    | some ps =>
      match retOf vs reprs s.returns with
      | none => none
      | some r => some (Sig.mk ps r)

def sigsOf (vs : List (String × List String)) (reprs : Array NV.ReprRow) : List NV.Sig → Option (List Sig)
  | [] => some []
  | s :: rest =>
    match sigOf vs reprs s with
    | none => none
    | some g =>
      match sigsOf vs reprs rest with
      | none => none
      | some gs => some (g :: gs)

def paramsOf (vs : List (String × List String)) (reprs : Array NV.ReprRow) : List NV.Param → Option (List Param)
  | [] => some []
  | p :: rest =>
    match repOf vs reprs p.repr with
    | none => none
    | some rp =>
      match paramsOf vs reprs rest with
      | none => none
      | some ps => some (Param.mk p.register rp :: ps)

def staticsOf : List NV.Static → Option (List Static)
  | [] => some []
  | s :: rest =>
    match s.pointers with
    | _ :: _ => none
    | [] =>
      match staticsOf rest with
      | none => none
      | some ss => some (Static.mk s.bytes s.align (decide (s.mutability = 1)) :: ss)

def symsOf : List NV.Symbol → List Sym
  | [] => []
  | s :: rest => Sym.mk s.name (decide (s.kind = 0)) s.data :: symsOf rest

def stackOf : List NV.StackObj → List StackObj
  | [] => []
  | s :: rest => StackObj.mk s.size s.align :: stackOf rest

def instOf (i : NV.Inst) : Inst :=
  Inst.mk i.op i.dest (optAt i.operands 0) (optAt i.operands 1) (optAt i.operands 2) (signedOf i.immediate)
    i.symbol i.stack i.signature i.arguments i.aux

def casesOf : List NV.Case → List Case
  | [] => []
  | c :: rest => Case.mk (signedOf c.value) c.target c.arguments :: casesOf rest

def argsAt (xs : List (List Nat)) (i : Nat) : List Nat :=
  match xs with
  | [] => []
  | x :: rest => match i with
    | 0 => x
    | k + 1 => argsAt rest k

def termOf (t : NV.Term) : Term :=
  Term.mk t.kind t.condition t.value (optAt t.targets 0) (optAt t.targets 1) (argsAt t.targetArguments 0)
    (argsAt t.targetArguments 1) t.default t.defaultArguments (casesOf t.cases) t.aux

/-- The `n` instructions of the arena from `start`. -/
def sliceInsts (arena : Array NV.Inst) (start : Nat) : Nat → List Inst
  | 0 => []
  | n + 1 =>
    match arena[start]? with
    | none => []
    | some i => instOf i :: sliceInsts arena (start + 1) n

def blockOf (insts : Array NV.Inst) (terms : Array NV.Term) (b : NV.Block) : Block :=
  let first : Option NV.Term := if b.terminatorCount = 0 then none else terms[b.terminatorStart]?
  let n := match first with
    | some t => t.position
    | none => b.count
  Block.mk b.parameters (sliceInsts insts b.start n) (match first with
    | some t => some (termOf t)
    | none => none)

def blocksOf (insts : Array NV.Inst) (terms : Array NV.Term) : List NV.Block → List Block
  | [] => []
  | b :: rest => blockOf insts terms b :: blocksOf insts terms rest

/-- One function, index `k` in the module. -/
def fnOf (m : NV.Module) (reprs : Array NV.ReprRow) (k : Nat) (f : NV.Function) : Option Fn :=
  let vs := m.vocabulary
  match paramsOf vs reprs f.parameters with
  | none => none
  | some ps =>
    match retOf vs reprs f.returns with
    | none => none
    | some ret =>
      match repsOf vs reprs f.registers with
      | none => none
      | some regs =>
        match sigsOf vs reprs f.signatures with
        | none => none
        | some sigs =>
          match staticsOf f.statics with
          | none => none
          | some sts =>
            some (Fn.mk k f.symbol ps ret regs (stackOf f.stack) (symsOf f.symbols) sts sigs f.entry
              (blocksOf f.instructions.toArray f.terminators.toArray f.blocks) f.tailReserve.aggregateBytes)

/-- Every function of the module, from index `k`; `Except`-free: `Sum`-like result as a pair of the
functions so far and the first refused symbol (empty when none). -/
def fnsOf (m : NV.Module) (reprs : Array NV.ReprRow) : Nat → List NV.Function → Option (List Fn) × String
  | _, [] => (some [], "")
  | k, f :: rest =>
    match fnOf m reprs k f with
    | none => (none, f.symbol)
    | some fn =>
      match fnsOf m reprs (k + 1) rest with
      | (some fs, _) => (some (fn :: fs), "")
      | (none, s) => (none, s)

end Adapt

/-- The functions of an NMIR value, or the first refused symbol. -/
def adaptModule (m : NV.Module) : Option (List Fn) × String :=
  Adapt.fnsOf m m.reprs.toArray 0 m.functions

/-- The C of a whole NMIR module: adapter, lowering, tail-cycle merge and printer. -/
def emitModule (m : NV.Module) : String :=
  match adaptModule m with
  | (some fs, _) => emitC fs
  | (none, s) => String.append "ECG_ADAPTER_REFUSED " s

/-- A request for one slice of the module's C: the sandbox caps a run's standard output (16 MiB), and the
valley's C is larger, so the shell asks for the text in byte ranges and concatenates them.  Every request
runs the whole emitter again; the slice is a pure function of the module and the range. -/
structure EmitJob where
  module : NV.Module
  offset : Nat
  length : Nat

/-- The bytes `[offset, offset + length)` of `emitModule job.module` (fewer at the end, none past it). -/
def emitSlice (j : EmitJob) : String :=
  let c := emitModule j.module
  let total := Noema.Lib.strByteLen c
  let off := Int.ofNat j.offset
  let len := Int.ofNat j.length
  if decide (total ≤ off) then ""
  else Noema.Lib.strSlice c off (if decide (total < Int.add off len) then Int.sub total off else len)

end NynPlugin
