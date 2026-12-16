import LeanElab.Export
import LeanElab.Closure

namespace LeanElab.Closure
open Lean Noema Noema.Layer1

def declaration (env : Environment) (ci : ConstantInfo) (ranges := true) : DataVal :=
  let span := match if ranges then rangeOf env ci else none with
    | none => #[]
    | some r => #[natD r.range.pos.line,natD r.range.pos.column,
                  natD r.range.endPos.line,natD r.range.endPos.column]
  let body := match ci.value? (allowOpaque := true) with
    | some term => natD term.hash.toNat
    | none => .lit (.int (-1))
  .con rowTy (kind ci) [strD ci.name.toString,.lit (.bool ci.isUnsafe),natD ci.type.hash.toNat,
    body, SourceSeq.pack span, namesD ci.type.getUsedConstantsAsSet, namesD (references ci)]

/-- One compiler environment, no target initializers. The module boundary comes
from the compiler's resolver, independent of the project's namespace layout. -/
def worker (dest : System.FilePath) (roots : List String) : IO UInt32 := do
  let sysroot ← findSysroot
  initSearchPath sysroot
  let imports ← roots.toArray.mapM fun s => do
    let some n := Syntax.decodeNameLit ("`" ++ s) | throw (IO.userError "invalid module name")
    return ({module := n} : Import)
  let env ← importModules imports {}
  let builtin := (← IO.FS.realPath (sysroot / "lib" / "lean")).components
  let mut modules := #[]
  for mn in env.header.moduleNames, md in env.header.moduleData do
    let file ← IO.FS.realPath (← findOLean mn)
    if builtin.isPrefixOf file.components then continue
    let defs := md.constants.qsort fun a b => Name.quickLt a.name b.name
    let imps := md.imports.map (fun i => strD i.module.toString)
    modules := modules.push (.con modTy 0 [strD mn.toString,SourceSeq.pack imps,
      SourceSeq.pack (defs.map (fun ci => declaration env ci))])
  if modules.isEmpty then throw (IO.userError "no project modules outside the toolchain")
  let data := DataVal.con graphTy 0 [strD Lean.versionString,SourceSeq.pack (roots.toArray.map strD),
    SourceSeq.pack modules]
  IO.FS.writeBinFile dest (Fast.encodeDataBA data)
  return 0

end LeanElab.Closure
