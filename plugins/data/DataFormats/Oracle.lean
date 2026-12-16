import DataFormats.Decoders
import Noema.Layer1.SourceSeq
import Noema.Graph.Hash

/-! Reproduce a checked-in decoder expectation by decoding its corresponding
input blob in the same Git tree. The stored result represents the decoded
configuration, from which the existing reference-dump printer writes every line. -/
namespace DataFormats.Oracle
open Noema Noema.Layer1

private def keyId := "data.config.Key"
def valueId := "data.config.Value"
private def fieldId := "data.config.Field"
private def resultId := "data.oracle.Result"
private def evidenceId := "data.oracle.Comparison"
private def key (sha : String) := "data.oracle.result:" ++ sha
def valueTypes : List (ObjId × SemObject) :=
  [SourceSeq.object,
   (keyId, .type ⟨0,[⟨"String",[.str]⟩,⟨"Bool",[.bool]⟩,⟨"Null",[]⟩,⟨"Number",[.str]⟩]⟩),
   (valueId, .type ⟨0,[⟨"Null",[]⟩,⟨"Bool",[.bool]⟩,⟨"Number",[.str]⟩,⟨"String",[.str]⟩,
     ⟨"Array",[SourceSeq.ty (.adt valueId [])]⟩,⟨"Object",[SourceSeq.ty (.adt fieldId [])]⟩]⟩),
   (fieldId, .type ⟨0,[⟨"Field",[.adt keyId [],.adt valueId []]⟩]⟩)]

private def types : List (ObjId × SemObject) :=
  valueTypes ++ [(resultId, .type ⟨0,[⟨"Value",[.adt valueId []]⟩,⟨"Diagnostic",[.str]⟩]⟩),
   (evidenceId, .type ⟨0,[⟨"Compared",[.str,.str,.str,.str]⟩]⟩)]

private def encodeKey : Key → DataVal
  | .str s => .con keyId 0 [strD s]
  | .bool b => .con keyId 1 [.lit (.bool b)]
  | .null => .con keyId 2 []
  | .num s => .con keyId 3 [strD s]

def encode : Nat → DataFormats.Value → Option DataVal
  | 0, _ => none
  | _+1, .null => some (.con valueId 0 [])
  | _+1, .bool b => some (.con valueId 1 [.lit (.bool b)])
  | _+1, .num s => some (.con valueId 2 [strD s])
  | _+1, .str s => some (.con valueId 3 [strD s])
  | n+1, .arr xs => return .con valueId 4 [SourceSeq.pack (← xs.toArray.mapM (encode n))]
  | n+1, .obj xs => do
    let fields ← xs.toArray.mapM fun (k,v) => do
      return DataVal.con fieldId 0 [encodeKey k,← encode n v]
    return .con valueId 5 [SourceSeq.pack fields]

private def decodeKey : DataVal → Option Key
  | .con _ 0 [.lit (.str s)] => some (.str s)
  | .con _ 1 [.lit (.bool b)] => some (.bool b)
  | .con _ 2 [] => some .null
  | .con _ 3 [.lit (.str s)] => some (.num s)
  | _ => none

def decode : Nat → DataVal → Option DataFormats.Value
  | 0, _ => none
  | _+1, .con _ 0 [] => some .null
  | _+1, .con _ 1 [.lit (.bool b)] => some (.bool b)
  | _+1, .con _ 2 [.lit (.str s)] => some (.num s)
  | _+1, .con _ 3 [.lit (.str s)] => some (.str s)
  | n+1, .con _ 4 [xs] => return .arr (← (← SourceSeq.unpack xs).mapM (decode n))
  | n+1, .con _ 5 [xs] => do
    let fields ← (← SourceSeq.unpack xs).mapM fun x => do
      let .con _ 0 [k,v] := x | none
      return (← decodeKey k, ← decode n v)
    return .obj fields
  | _+1, _ => none

private def lines : DataVal → Option (List String)
  | .con _ 0 [v] => return DataFormats.dump (← decode 4096 v)
  | .con _ 1 [.lit (.str why)] => some ["REFUSED " ++ why]
  | _ => none

def writer (snap : Snapshot) (sha : String) : Option (Except String ByteArray) := do
  let obj ← snap.get? (key sha)
  return do
    let .value v := obj | throw "invalid config expectation"
    let some rows := lines v.val | throw "malformed config value"
    let b := ((String.intercalate "\n" rows) ++ "\n").toUTF8
    unless Hash.sha256HexBA b == sha do throw "changed decoder result"
    return b

def root := "plugins/data/oracle/expected/"
def inputFor (paths : Array String) (path : String) : Except String (String × String) := do
  let [format, name] := ((path.drop root.length).toString).splitOn "/" | throw "invalid expectation path"
  let stem := (name.dropEnd 4).toString
  let pathsFound := paths.filter fun p => p.startsWith "corpus/" && (p.drop 7).toString.replace "/" "_" == stem
  let [input] := pathsFound.toList | throw s!"{path}: expected one matching corpus input, found {pathsFound.size}"
  return (format,input)

def regenerate (format input : String) (bytes expected : ByteArray) : Except String (List (ObjId × SemObject) × String) := do
  let some parse := decoder format | throw s!"unknown decoder {format}"
  let result ← match String.fromUTF8? bytes with
    | none => pure (DataVal.con resultId 1 [strD "not UTF-8"])
    | some s => match parse s with
      | .ok v => do
        let some data := encode 4096 v | throw "configuration exceeds the canonical dump depth"
        pure (.con resultId 0 [data])
      | .error why => pure (.con resultId 1 [strD (format ++ ": " ++ why)])
  let some rows := lines result | throw "invalid decoder output"
  unless ("\n".intercalate rows ++ "\n").toUTF8 == expected do
    throw s!"{format} decoder on {input} disagrees with the tracked expectation"
  let sha := Hash.sha256HexBA expected
  let inputSha := Hash.sha256HexBA bytes
  let evidence := SemObject.value ⟨.adt evidenceId [], .con evidenceId 0
    [strD format,strD input,strD inputSha,strD sha]⟩
  let id := "data.oracle.comparison:" ++ (Hash.contentIdOfBA evidence).hex
  return (types ++ [(key sha,.value ⟨.adt resultId [],result⟩),(id,evidence)],
    s!"{format} decoder on {input} ({inputSha}) reproduced the tracked expectation")

end DataFormats.Oracle
