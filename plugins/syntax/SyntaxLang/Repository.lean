import SyntaxLang.All
import Noema.Graph.Hash

/-! The ordinary repository front door uses the same manifests and lossless
trees as noema-syntax. The worker sees no target paths. Only a checked parse
and exact writer qualify, and those alone establish syntax, never meaning. -/
namespace SyntaxLang.Repository
open Noema Noema.Layer1

private def model := "syn.EncodedTree"
private def key (tag sha : String) := "syn.tree:" ++ tag ++ ":" ++ sha

private def check : Nat → String → ByteArray → Except String Tree
  | 0, _, _ => throw "syntax region nesting exceeds the decoder limit"
  | fuel+1, tag, data => do
    let tree ← decode data
    let some grammar := plugins.find? (·.name == tag) | throw s!"unregistered grammar {tag}"
    unless tree.grammar == tag && tree.pin == grammar.pin && encode tree == data do
      throw s!"unexpected grammar or noncanonical tree for {tag}"
    for x in tree.items do
      unless x.kind < tree.kindCount && x.form != .missing do throw s!"invalid {tag} node"
      if x.form == .region then
        let r ← parseRegionBody x.text
        let _ ← check fuel r.plugin r.child
    return tree

def writer : Snapshot → String → String → Option (Except String ByteArray) := fun snap path sha => do
  let grammar ← claimFirst plugins path
  let obj ← snap.get? (key grammar.name sha)
  return do
    let .value ⟨.adt ty [],.con ctor 0 [.lit (.bytes data)]⟩ := obj | throw "invalid encoded tree"
    unless ty == model && ctor == model do throw "wrong tree type"
    let tree ← check 64 grammar.name data
    let bytes ← printE 64 tree
    unless tree.base == 0 && tree.length == bytes.size && Hash.sha256HexBA bytes == sha do
      throw "syntax tree differs from its source"
    return bytes

/-- Reconcile the host parser's embedded regions with semantic projections.
Source offsets must describe the actual printing position, including all
surrounding tokens and gaps. An identity decoding map can then be checked
against the embedded language's independent source writer. -/
def regions (tag : String) (data : ByteArray) : Except String (Array RegionBody) := do
  let tree ← decode data
  unless tree.grammar == tag && tree.base == 0 do throw "unexpected region host"
  let mut pos := 0
  let mut result := #[]
  for item in tree.items do
    match item.form with
    | .region =>
      let r ← parseRegionBody item.text
      unless r.lo == pos && r.hi ≥ pos && r.hi ≤ tree.length do throw "region position mismatch"
      pos := r.hi
      result := result.push r
    | .token | .gap => pos := pos + item.text.size
    | _ => pure ()
  unless pos == tree.length do throw "wrong host extent"
  return result

def regionTree (snap : Snapshot) (tag sha : String) : Except String ByteArray := do
  let some (.value ⟨.adt ty [],.con ctor 0 [.lit (.bytes data)]⟩) := snap.get? (key tag sha)
    | throw "missing region host"
  unless ty == model && ctor == model do throw "wrong region host type"
  return data

def objects (tag : String) (bytes data : ByteArray) : List (ObjId × SemObject) :=
  [(model,.type ⟨0,[⟨"Tree",[.bytes]⟩]⟩),
   (key tag (Hash.sha256HexBA bytes),.value ⟨.adt model [],.con model 0 [bytesD data]⟩)]

end SyntaxLang.Repository
