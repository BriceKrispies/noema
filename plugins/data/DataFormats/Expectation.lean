import DataFormats.Oracle
import Noema.Graph.DataEval
import Noema.Persist.Hex
import Std.Data.HashSet

/-! Typed declarations in the canonical configuration dump language. A
declaration is a separate object from a decoder result and its comparison.
Parsing an expected tree cannot establish how any decoder behaves. -/
namespace DataFormats.Expectation
open Noema Noema.Layer1

private def declaration := "data.expectation.Declaration"
private def types : List (ObjId × SemObject) := Oracle.valueTypes ++
  [(declaration,.type ⟨0,[⟨"Tree",[.adt Oracle.valueId []]⟩,⟨"Diagnostic",[.str]⟩]⟩)]

def key (sha : String) := "data.expectation:" ++ sha

private def stringOf (hex : String) : Except String String := do
  let some bs := Persist.unhex hex | throw "expected lower-case hexadecimal in dump"
  let some s := String.fromUTF8? ⟨bs.toArray⟩ | throw "invalid UTF-8 in dump"
  return s

private def numberOf (hex : String) : Except String String := do
  let n ← stringOf hex
  unless Json.isJsonNumber n.toList do throw "invalid dump number"
  return n

private def keyOf (seg : String) : Except String Key := do
  match seg with
  | "kt" => return .bool true
  | "kf" => return .bool false
  | "kn" => return .null
  | _ =>
    -- A string key's first hex digit can itself be d. The numeric
    -- discriminator is an extra character before an even number of digits.
    if seg.startsWith "kd" && seg.length % 2 == 0 then return .num (← numberOf (seg.drop 2).toString)
    unless seg.startsWith "k" do throw "expected a mapping key in dump"
    return .str (← stringOf (seg.drop 1).toString)

private abbrev Rows := Array (String × String)

/-- Preorder parsing consumes exactly one subtree. A descendant must
immediately follow its parent or a preceding sibling's complete subtree. -/
private def tree (rows : Rows) : Nat → Nat → Except String (Value × Nat)
  | 0,_ => throw "expected tree exceeds depth limit"
  | fuel+1,start => do
    let some (path,kind) := rows[start]? | throw "missing dump node"
    match kind with
    | "n" => return (.null,start+1)
    | "t" => return (.bool true,start+1)
    | "f" => return (.bool false,start+1)
    | "a" | "o" =>
      let pre := path ++ "/"
      let mut next := start+1
      let mut items := #[]
      let mut pairs := #[]
      let mut seen : Std.HashSet String := {}
      for _ in [start+1:rows.size] do
        let some (p,_) := rows[next]? | break
        unless p.startsWith pre do break
        let segment := (p.drop pre.length).toString
        if segment.contains '/' then throw "dump path skips a parent"
        if kind == "a" then
          unless segment == "i" ++ toString items.size do throw "nonconsecutive dump array index"
          let (v,endPos) ← tree rows fuel next
          items := items.push v
          next := endPos
        else
          if seen.contains segment then throw "duplicate dump key"
          seen := seen.insert segment
          let k ← keyOf segment
          let (v,endPos) ← tree rows fuel next
          pairs := pairs.push (k,v)
          next := endPos
      return (if kind == "a" then .arr items.toList else .obj pairs.toList,next)
    | _ =>
      let payload := (kind.drop 1).toString
      if kind.startsWith "s" then return (.str (← stringOf payload),start+1)
      if kind.startsWith "d" then return (.num (← numberOf payload),start+1)
      throw "unknown dump node tag"

private def parse (b : ByteArray) : Except String DataVal := do
  let some text := String.fromUTF8? b | throw "expected UTF-8 declaration"
  unless text.endsWith "\n" && !text.contains '\r' && !text.contains '\x00' do
    throw "expected canonical LF-terminated dump lines"
  let lines := (text.dropEnd 1).toString.splitOn "\n"
  if let [s] := lines then
    if s.startsWith "REFUSED " && s.length > 8 then return .con declaration 1 [strD (s.drop 8).toString]
  let rows ← lines.toArray.mapM fun row => do
    let [path,kind] := row.splitOn "|" | throw "expected dump path and node kind"
    return (path,kind)
  unless rows[0]?.map Prod.fst == some "" do throw "missing dump root"
  let (value,stop) ← tree rows 260 0
  unless stop == rows.size do throw "unattached dump node"
  let some d := Oracle.encode 260 value | throw "dump value exceeds depth limit"
  return .con declaration 0 [d]

def objects (b : ByteArray) : Except String (List (ObjId × SemObject)) := do
  let d ← parse b
  return types ++ [(key (Hash.sha256HexBA b),.value ⟨.adt declaration [],d⟩)]

inductive Result where
  | tree (value : Value)
  | diagnostic (message : String)

def replay (snap : Snapshot) (sha : String) : Except String (ByteArray × Result) := do
  for (id,obj) in types do
    unless snap.get? id == some obj do throw s!"changed declaration type {id}"
  let some (.value d) := snap.get? (key sha) | throw "missing expectation declaration"
  unless d.ty == .adt declaration [] && DataVal.check (Snapshot.ofList types).toProgram d.ty d.val do
    throw "invalid expectation declaration"
  let (lines,result) ← match d.val with
    | .con _ 0 [v] => do
      let some value := Oracle.decode 260 v | throw "invalid expected tree"
      pure (DataFormats.dump value,Result.tree value)
    | .con _ 1 [.lit (.str s)] => pure (["REFUSED " ++ s],Result.diagnostic s)
    | _ => throw "invalid declaration variant"
  let b := ("\n".intercalate lines ++ "\n").toUTF8
  unless Hash.sha256HexBA b == sha && (← parse b) == d.val do
    throw "expectation is noncanonical or changed"
  return (b,result)

end DataFormats.Expectation
