import LeanElab.Index
import LeanElab.Source
import LeanElab.Str
import LeanElab.StrBytes

namespace LeanElab.Checked
open Lean Noema Noema.Layer1 NoemaShell

structure Contract where
  module : Name
  sources : List (String × String)
  functions : List Name
  types : List Name
  agreement : Snapshot → Except String Nat

def Contract.path (c : Contract) := c.module.toString.replace "." "/" ++ ".lean"
def Contract.digest (c : Contract) := (c.sources.lookup c.path).getD ""
def Contract.roots (c : Contract) := c.functions ++ c.types
def contracts : List Contract :=
  [⟨`Noema.Lib.StrBytes, linked_source_inputs% Noema.Lib.StrBytes "../../..",
     [``Lib.strByteLen,``Lib.strByteAt,``Lib.strSlice,``Lib.strOfBytes,``Lib.bytesZeros,``Lib.bytesLen,``Lib.bytesSet],
     [], StrBytes.agreement⟩,
   ⟨`Noema.Lib.Str, linked_source_inputs% Noema.Lib.Str "../../..",
     [``Lib.strLt,``Lib.strCmp], [``Lib.Cmp], Str.agreement⟩]
def receiptId := "lean.checked.Evidence"
def linkId := "lean.checked.ObjectLink"
def syntaxKey (sha : String) := "lean.source.syntax:" ++ sha
def receiptKey (sha : String) := "lean.checked.source:" ++ sha
def Contract.covered (c : Contract) : ConstantInfo → Bool
  | .thmInfo _ => true
  | .defnInfo d => c.functions.contains d.name
  | .inductInfo d => c.types.contains d.name
  | _ => false

def evidenceTypes : List (ObjId × SemObject) :=
  [(linkId, .type ⟨0,[⟨"Object", [.str,.str]⟩]⟩),
   (receiptId, .type ⟨0,[⟨"Agreement", [.str,.str,.int,SourceSeq.ty (.adt linkId [])]⟩]⟩)]

/-- Validate the association between this source model, its checked declarations,
and the executable definitions on every read, including after a store edit. -/
def writer : SourceWriter := fun snap _ sha => do
  let receipt ← snap.get? (receiptKey sha)
  return do
    let .value v := receipt | throw "invalid Lean agreement evidence"
    let .con _ 0 [.lit (.str mod),.lit (.str version),.lit (.int calls),links] := v.val
      | throw "malformed Lean agreement evidence"
    let some c := contracts.find? (fun c => c.module.toString == mod) | throw "unknown module in agreement evidence"
    unless version == Lean.versionString && calls > 0 do
      throw "unrecognized Lean agreement evidence"
    let some members := SourceSeq.unpack links | throw "invalid verified objects"
    let mut linked : Std.HashSet String := {}
    for member in members do
      let .con _ 0 [.lit (.str id), .lit (.str hash)] := member | throw "invalid object link"
      let some obj := snap.get? id | throw s!"missing verified object {id}"
      unless (Hash.contentIdOfBA obj).hex == hash do throw s!"verified object changed: {id}"
      linked := linked.insert id
    for id in [syntaxKey sha, "lean.elab.module:" ++ mod] ++ c.roots.map (fun n => "lean." ++ n.toString) do
      unless linked.contains id do throw s!"missing agreement link for {id}"
    let some (.value file) := snap.get? (syntaxKey sha) | throw "missing Lean syntax model"
    let some bytes := Source.write file | throw "Lean writer could not reconstruct source"
    unless Hash.sha256HexBA bytes == sha do throw "reconstructed Lean source digest differs"
    let some src := String.fromUTF8? bytes | throw "invalid Lean source encoding"
    unless Hash.sha256HexBA src.crlfToLf.toUTF8 == c.digest do throw "Lean oracle source changed"
    unless (← c.agreement snap) == calls.toNat do
      throw "stored definitions failed behavioral replay"
    return bytes

private def read (c : Contract) (_ : SourceInputs) (_ : String) (bytes : ByteArray) : IO (Except String SourceElaboration) :=
  IO.FS.withTempFile fun h path => do
    h.write bytes
    h.flush
    let r ← exporterOutput #["--check-lean-source",c.module.toString,path.toString]
    if r.exitCode != 0 then return .error s!"{c.module}: {r.stderr.trimAscii} {r.stdout.trimAscii}"
    return do
      let j ← Noema.Json.parse r.stdout
      let some (.arr rows) := j.get? "objects" | throw "compiler response missing objects"
      let some (.num calls) := j.get? "calls" | throw "compiler response missing agreement count"
      let objects ← rows.mapM fun row => do
        let .arr [.str id,v] := row | throw "malformed compiler object"
        return (id, ← Api.decObject v)
      return {objects, level := .meaning, reason := s!"{c.module}: exact Lean syntax, checked kernel declarations and {calls} behavioral comparisons"}

def plugin : NoemaShell.Plugin where
  name := "lean-checked-source"
  elaborators := contracts.map fun c => {name := s!"lean-checked:{c.module}", claims := (· == c.path), read := read c, writer, inputs :=
    (c.sources.map (fun (path,digest) => (path,matchesText digest)))}
where
  matchesText (digest : String) (b : ByteArray) : Bool :=
    (String.fromUTF8? b).any (fun s => Hash.sha256HexBA s.crlfToLf.toUTF8 == digest)

end LeanElab.Checked
