import TypeScriptPlugin.JsAgree
import TypeScriptPlugin.Source
import Noema.Graph.FastBytes

/-! A project supplies an ordered call table and a separate observation
table. Check the entire translated module before any case can qualify it.
Results apply to the recorded calls, never to untested inputs. -/
namespace TypeScriptPlugin.Agreement
open Noema Noema.Layer1 Noema.Json
open TypeScriptPlugin.JsTree TypeScriptPlugin.JsAgree

private def recordTy := "ts.agreement.Module"
private def bodyTy := "ts.agreement.Definition"
def types : List (ObjId × SemObject) :=
  [(bodyTy,.type ⟨0,[⟨"Definition",[.str,.bytes]⟩]⟩),
   (recordTy,.type ⟨0,[⟨"Checked",[.str,.str,.str,.str,.str,.str,SourceSeq.ty (.adt bodyTy [])]⟩]⟩)]
def key (obj : SemObject) := "ts.agreement:" ++ (Hash.contentIdOfBA obj).hex

structure Evidence where
  cases : List String
  observed : List String
  functions : List String
  definitions : List (String × DefDecl)

def check (path src text calls observations : String) : Except String Evidence := do
  let d ← Export.decode text
  unless d.encode == text do throw "noncanonical TSX1"
  let [file] := d.files | throw "expected one closed module"
  unless file.idx == 1 && file.path == utf16Units path && file.bytes == src.utf8ByteSize &&
      file.sha256 == Hash.sha256HexBA src.toUTF8 && d.imports.isEmpty do throw "TSX1 source mismatch or imports"
  let tree := JsModules.withAliasMemo {Tree.ofDoc d with srcs := #[utf16Units src]}
  let inputs : JsCensus.TreeAnalysis tree := {}
  let lowered := JsCensus.run tree inputs
  let verdicts := JsCensus.verdictMap tree lowered inputs
  for n in tree.nodes do
    let some v := verdicts[n.id]? | throw "missing census verdict"
    if v.cls == .refused then throw s!"{v.name} at {v.loc}"
  let mut names := []
  for (c,r) in lowered.rows do
    let .ok _ := r | throw s!"untranslated {c.key}"
    unless c.node.kind == "FunctionDeclaration" &&
        (tree.node? c.node.parent).any (·.kind == "SourceFile") do
      throw s!"nested or non-function construct requires its own agreement: {c.key}"
    if names.contains c.key then throw s!"duplicate construct {c.key}"
    names := c.key :: names
  if names.isEmpty || !lowered.constRows.isEmpty then throw "expected standalone functions"
  let defs := JsCensus.defsOf lowered
  let prog := JsTranslate.program defs
  for (id,fn) in defs do
    unless JsTranslate.typeChecks prog fn && (JsCensus.missingDefsOf prog fn).isEmpty do
      throw s!"invalid translated definition {id}"
  let all := caseLines calls
  let expected ← parseExpected all observations
  let mut seen : Std.HashSet String := {}
  let mut cases := #[]
  let mut answers := #[]
  for line in all do
    let _ :: target :: _ := line.splitOn "\t" | throw "malformed case"
    unless target.startsWith (path ++ ":") do continue
    if cases.size ≥ 512 || line.utf8ByteSize > 65536 then throw "case budget exceeded"
    let some c := parseCase line | throw "unsupported case"
    unless names.contains c.key && c.answers.isEmpty && !(line.splitOn "\t").contains "turns" do
      throw s!"unsupported entry point or host case {c.id}"
    let some want := expected[c.id]? | throw "missing observation"
    let result := runCall prog c.key c.args []
    if ["fail:", "stuck:", "nohost", "other:", "hostfn:"].any (result.startsWith ·) ||
        result != want then throw s!"reference machine disagrees on {c.id}"
    seen := seen.insert c.key
    cases := cases.push line
    answers := answers.push (c.id ++ "\t" ++ result)
  for n in names do
    unless seen.contains n do throw s!"no project observation for {n}"
  return ⟨cases.toList,answers.toList,names.reverse,defs⟩

def record (e : Evidence) (compiler path text emit : String) : SemObject :=
  let defs := e.definitions.toArray.map fun (id,d) =>
    DataVal.con bodyTy 0 [strD id,bytesD (Fast.encObjectBA (.defn d))]
  .value ⟨.adt recordTy [],.con recordTy 0 [strD compiler,strD path,strD text,strD emit,
    strD ("\n".intercalate e.cases),strD ("\n".intercalate e.observed),SourceSeq.pack defs]⟩

/-- Rebuild the program and rerun the calls on readback. Match the code
digest to the compiler report from this same ingest step. -/
def replay (obj : SemObject) (compiler : String) (row : J) (src : String) : Except String J := do
  let .value ⟨_,.con _ 0 [.lit (.str report),.lit (.str path),.lit (.str text),.lit (.str emit),
       .lit (.str cases),.lit (.str expected),_]⟩ := obj | throw "invalid agreement record"
  let some (.str base) := row.get? "project" | throw "missing project path"
  let some (.arr outputs) := row.get? "emitted" | throw "missing compiler output"
  let some (.str full) := row.get? "path" | throw "missing source path"
  let digest := fun (o : J) => match o.get? "sha256" with | some (.str h) => h == emit | _ => false
  unless compiler == report && full == base ++ path && outputs.any digest do
    throw "agreement belongs to a different program"
  let e ← check path src text cases expected
  unless record e report path text emit == obj do throw "stored translation differs from replay"
  return .obj [("oracle",.str "Node 24.15.0"),("functions",.arr (e.functions.map J.str)),
    ("cases",.num e.cases.length),("definitions",.num e.definitions.length),
    ("observations",.arr (e.observed.map J.str)),("emit",.str emit)]

end TypeScriptPlugin.Agreement
