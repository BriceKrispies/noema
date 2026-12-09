import NynPlugin.NMIR
import NynPlugin.NmirValue
import NynPlugin.Adapt
import NynPlugin.Nmir3
import NynPlugin.Nmir3Fx
/-!
# `NynPlugin.Nmir3Load`: a decoded NMIR module to the adapter's input, and the layer-3 translation of a program

`toNV` re-shapes a decoded `NynPlugin.NMIR.Module` into the value the adapter reads (`NynPlugin.NV.Module`), field for
field, as the importer of the build does (`NynPlugin.Import`) but without a value object in between.  `program` runs
the adapter per function (a refused function is refused alone, not the module) and the layer-3 translation.  Pure.
-/
namespace NynPlugin.Nmir3

open NynPlugin

def toNVReturns (r : NMIR.Returns) : NV.Returns := ⟨r.kind, r.repr, r.boundary⟩
def toNVTail (t : NMIR.Tail) : NV.Tail := ⟨t.positions, t.aggregateBytes⟩

def toNVFunction (f : NMIR.Function) : NV.Function :=
  { symbol := f.symbol, flags := f.flags.bits, returns := toNVReturns f.returns, tailReserve := toNVTail f.tailReserve
    parameters := f.parameters.toList.map fun p => ⟨p.repr, p.register, p.home, p.sharesResult⟩
    symbols := f.symbols.toList.map fun s => ⟨s.name, s.kind, s.provenance, s.trap, s.returns, s.sharesMemory, s.data⟩
    statics := f.statics.toList.map fun s => ⟨s.bytes.toList.map (·.toNat), s.align, s.mutability, s.pointers.toList⟩
    registers := f.registers.toList
    stack := f.stack.toList.map fun s => ⟨s.size, s.align, s.addressTaken⟩
    signatures := f.signatures.toList.map fun g =>
      ⟨g.convention, g.parameters.toList, toNVReturns g.returns, g.variadicFrom, toNVTail g.tailReserve⟩
    instructions := f.instructions.toList.map fun i =>
      ⟨i.op, i.dest, i.operands.toList, i.immediate, i.access, i.symbol, i.stack, i.signature, i.arguments.toList, i.aux⟩
    entry := f.entry
    blocks := f.blocks.toList.map fun b => ⟨b.parameters.toList, b.start, b.count, b.terminatorStart, b.terminatorCount⟩
    terminators := f.terminators.toList.map fun t =>
      ⟨t.position, t.kind, t.condition, t.value, t.targets.toList, t.targetArguments.toList.map (·.toList), t.default,
       t.defaultArguments.toList, t.cases.toList.map fun c => ⟨c.value, c.target, c.arguments.toList⟩, t.aux⟩ }

def toNV (m : NMIR.Module) : NV.Module :=
  { producer := m.producer
    vocabulary := m.vocabulary.toList.map fun (n, v) => (n, v.toList)
    reprs := m.reprs.toList.map fun r => ⟨r.klass, r.bits, r.passing, r.lane⟩
    functions := m.functions.toList.map toNVFunction }

/-- The adapter's result for every function of a module, in module order. -/
def adaptEach (m : NMIR.Module) : Array (Option Fn) :=
  let nv := toNV m
  let reprs := nv.reprs.toArray
  (nv.functions.zipIdx.map fun (f, k) => Adapt.fnOf nv reprs k f).toArray

/-- The layer-3 translation of a program's NMIR. -/
def program (name : String) (m : NMIR.Module) : Prog :=
  translateProgram name (m.functions.map (·.symbol)) (adaptEach m)

/-- The effect summaries of a program's functions (`NynPlugin.Nmir3Fx`). -/
def summaries (m : NMIR.Module) : Std.HashMap String Nmir3Fx.Summary :=
  Nmir3Fx.program (m.functions.map (·.symbol)) ((adaptEach m).map (·.map lowerFn))

end NynPlugin.Nmir3
