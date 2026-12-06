import Noema
import NynPlugin.NMIR
import NynPlugin.NmirValue
/-!
# `NynPlugin.Import`: the NMIR file as a Noema value object (shell side, data import)

`importModule` re-shapes a decoded NMIR v2 module (`NynPlugin.NMIR.Module`) into the first-order data value of
type `lean.NynPlugin.NV.Module` (`NynPlugin/NmirValue.lean`), field for field.  It looks nothing up, parses
nothing and chooses nothing: arrays become lists, byte strings become lists of byte values, and the fields the
emitter never reads (docs/design/c-emitter.md section 11) are not carried.  The emitter, including the adapter
from this value to `NynPlugin.Fn`, is a Noema definition (`NynPlugin.Adapt`); this file is only the importer.
-/
namespace NynPlugin.Import
open Noema

def pre : String := "lean"
def tNV (n : String) : TypeId := s!"{pre}.NynPlugin.NV.{n}"
def tList : TypeId := s!"{pre}.List"
def tOption : TypeId := s!"{pre}.Option"
def tProd : TypeId := s!"{pre}.Prod"

def natD (n : Nat) : DataVal := .lit (.int n)
def boolD (b : Bool) : DataVal := .lit (.bool b)
def strD (s : String) : DataVal := .lit (.str s)
def lstD (xs : List DataVal) : DataVal := xs.foldr (fun x acc => .con tList 1 [x, acc]) (.con tList 0 [])
def optD : Option DataVal → DataVal
  | none => .con tOption 0 []
  | some x => .con tOption 1 [x]
def optND (o : Option Nat) : DataVal := optD (o.map natD)
def natsD (xs : Array Nat) : DataVal := lstD (xs.toList.map natD)
def pairD (a b : DataVal) : DataVal := .con tProd 0 [a, b]
def mk (n : String) (args : List DataVal) : DataVal := .con (tNV n) 0 args

open NynPlugin.NMIR in
def reprD (r : ReprRow) : DataVal := mk "ReprRow" [natD r.klass, natD r.bits, natD r.passing, optND r.lane]
open NynPlugin.NMIR in
def returnsD (r : Returns) : DataVal := mk "Returns" [natD r.kind, natD r.repr, optND r.boundary]
open NynPlugin.NMIR in
def tailD (t : Tail) : DataVal := mk "Tail" [natD t.positions, natD t.aggregateBytes]
open NynPlugin.NMIR in
def paramD (p : Param) : DataVal := mk "Param" [natD p.repr, natD p.register, optND p.home, boolD p.sharesResult]
open NynPlugin.NMIR in
def sigD (s : Sig) : DataVal :=
  mk "Sig" [natD s.convention, natsD s.parameters, returnsD s.returns, optND s.variadicFrom, tailD s.tailReserve]
open NynPlugin.NMIR in
def symbolD (s : Symbol) : DataVal :=
  mk "Symbol" [strD s.name, natD s.kind, natD s.provenance, natD s.trap, natD s.returns, boolD s.sharesMemory,
    optND s.data]
open NynPlugin.NMIR in
def staticD (s : Static) : DataVal :=
  mk "Static" [lstD (s.bytes.toList.map fun b => natD b.toNat), natD s.align, natD s.mutability,
    lstD (s.pointers.toList.map fun (a, b) => pairD (natD a) (natD b))]
open NynPlugin.NMIR in
def stackD (s : StackObj) : DataVal := mk "StackObj" [natD s.size, natD s.align, boolD s.addressTaken]
open NynPlugin.NMIR in
def instD (i : Inst) : DataVal :=
  mk "Inst" [natD i.op, optND i.dest, lstD (i.operands.toList.map optND), natD i.immediate, optND i.access,
    optND i.symbol, optND i.stack, optND i.signature, natsD i.arguments, natD i.aux]
open NynPlugin.NMIR in
def caseD (c : Case) : DataVal := mk "Case" [natD c.value, natD c.target, natsD c.arguments]
open NynPlugin.NMIR in
def termD (t : Term) : DataVal :=
  mk "Term" [natD t.position, natD t.kind, optND t.condition, optND t.value, lstD (t.targets.toList.map optND),
    lstD (t.targetArguments.toList.map natsD), optND t.default, natsD t.defaultArguments,
    lstD (t.cases.toList.map caseD), natD t.aux]
open NynPlugin.NMIR in
def blockD (b : Block) : DataVal :=
  mk "Block" [natsD b.parameters, natD b.start, natD b.count, natD b.terminatorStart, natD b.terminatorCount]
open NynPlugin.NMIR in
def flagsBits (f : Flags) : Nat := f.bits
open NynPlugin.NMIR in
def functionD (f : Function) : DataVal :=
  mk "Function" [strD f.symbol, natD (flagsBits f.flags), returnsD f.returns, tailD f.tailReserve,
    lstD (f.parameters.toList.map paramD), lstD (f.symbols.toList.map symbolD), lstD (f.statics.toList.map staticD),
    natsD f.registers, lstD (f.stack.toList.map stackD), lstD (f.signatures.toList.map sigD),
    lstD (f.instructions.toList.map instD), natD f.entry, lstD (f.blocks.toList.map blockD),
    lstD (f.terminators.toList.map termD)]
open NynPlugin.NMIR in
/-- The whole module as a data value of type `lean.NynPlugin.NV.Module`. -/
def moduleD (m : Module) : DataVal :=
  mk "Module" [strD m.producer,
    lstD (m.vocabulary.toList.map fun (n, es) => pairD (strD n) (lstD (es.toList.map strD))),
    lstD (m.reprs.toList.map reprD), lstD (m.functions.toList.map functionD)]

def moduleTy : Ty := .adt (tNV "Module") []

end NynPlugin.Import
