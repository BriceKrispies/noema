import Noema.Layer1.SourceSeq
import Noema.Graph.Hash
import Noema.Graph.DataEval
import Noema.Api.Json

/-! Compiler evidence belongs to a project input set, including the exact
source digests. A binding position is a UTF-16 offset in the compiler's file.
Bindings and emit hashes are observations, never evidence of execution. -/
namespace TypeScriptPlugin.Source
open Noema Noema.Layer1 Noema.Json

private def inputTy := "ts.source.Input"
private def bindingTy := "ts.source.Binding"
private def diagTy := "ts.source.Diagnostic"
private def outputTy := "ts.source.Emit"
private def reportTy := "ts.source.Report"
private def seq (id : String) := SourceSeq.ty (.adt id [])
def types : List (ObjId × SemObject) :=
  [SourceSeq.object,
   (inputTy,.type ⟨0,[⟨"Input",[.str,.str]⟩]⟩),
   (bindingTy,.type ⟨0,[⟨"Binding",[.str,.int,.int,.str,.str,.int]⟩]⟩),
   (diagTy,.type ⟨0,[⟨"Diagnostic",[.str,.int,.int,.int,.int,.str]⟩]⟩),
   (outputTy,.type ⟨0,[⟨"Emit",[.str,.str]⟩]⟩),
   (reportTy,.type ⟨0,[⟨"Report",[.str,.str,.str,.str,.str,.str,.bool,seq inputTy,seq bindingTy,
     seq diagTy,seq outputTy]⟩]⟩)]

def key (obj : SemObject) := "ts.report:" ++ (Hash.contentIdOfBA obj).hex

private def field (j : J) (k : String) : Except String J := do
  let some v := j.get? k | throw s!"missing compiler field {k}"
  return v

private def rows (j : J) (k ty : String) : Except String DataVal := do
  let .arr xs ← field j k | throw s!"invalid {k}"
  let values ← xs.toArray.mapM fun x => do
    let .arr fields := x | throw s!"invalid {k} row"
    let fields ← fields.mapM fun v => match v with
      | .num i => pure (DataVal.lit (.int i))
      | .str s => pure (strD s)
      | _ => throw "invalid compiler field"
    return DataVal.con ty 0 fields
  return SourceSeq.pack values

def report (path sha project : String) (inputs : Array (String × String)) (j : J) : Except String SemObject := do
  let .str tree ← field j "tree" | throw "missing compiler tree digest"
  let .str mode ← field j "mode" | throw "missing compiler mode"
  let .str parser ← field j "parser" | throw "missing parser"
  let .bool skipped ← field j "skipped" | throw "missing emit status"
  unless inputs.contains (path,sha) do throw "source missing from project"
  let files := inputs.map fun (name,digest) => DataVal.con inputTy 0 [strD name,strD digest]
  let v := DataVal.con reportTy 0 [strD path,strD sha,strD project,strD tree,strD mode,strD parser,
    .lit (.bool skipped),SourceSeq.pack files,← rows j "bindings" bindingTy,
    ← rows j "diagnostics" diagTy,← rows j "emitted" outputTy]
  let ty := Ty.adt reportTy []
  unless DataVal.check (Snapshot.ofList types).toProgram ty v do throw "invalid compiler report schema"
  return .value ⟨ty,v⟩

private def table (v : DataVal) (labels : List String) (name : Option String := none) : Except String J := do
  let some xs := SourceSeq.unpack v | throw "invalid compiler table"
  let mut out := #[]
  for x in xs do
    let .con _ 0 fields := x | throw "invalid compiler record"
    if let some n := name then
      unless fields.head? == some (strD n) do continue
    let fields ← fields.mapM fun f => match f with
      | .lit (.str s) => pure (J.str s)
      | .lit (.int i) => pure (J.num i)
      | _ => throw "invalid compiler record field"
    unless fields.length == labels.length do throw "invalid compiler record width"
    out := out.push (J.obj (labels.zip fields))
  return .arr out.toList

def describe (obj : SemObject) (file digest : String) (name : Option String) : Except String J := do
  let .value ⟨_,.con _ 0 [.lit (.str path),.lit (.str sha),.lit (.str project),.lit (.str tree),
    .lit (.str mode),.lit (.str parser),.lit (.bool skipped),inputs,bindings,ds,outputs]⟩ := obj
    | throw "invalid TypeScript compiler evidence"
  unless path == file && sha == digest do throw "compiler evidence belongs to another source"
  return .obj [("path",.str path),("sha256",.str sha),("project",.str project),("tree",.str tree),
    ("compiler",.str "TypeScript 5.0.2"),("mode",.str mode),("parser",.str parser),("emitSkipped",.bool skipped),
    ("inputs",← table inputs ["path","sha256"]),
    ("bindings",← table bindings ["name","start","end","type","declarationFile","declarationStart"] name),
    ("diagnostics",← table ds ["file","start","length","category","code","message"]),
    ("emitted",← table outputs ["path","sha256"])]

end TypeScriptPlugin.Source
