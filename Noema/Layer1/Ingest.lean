import Noema.Layer1.Plugin
import Noema.Layer1.Bundle
/-!
# One file into layer 1 (WG-6475)

`classify` decides what the store holds for one file (its source object is the ingest's, named by `sourceIdOfBytes`) and builds the value: a `syn.File` when a plugin claims the
file and its exported tree is trusted, otherwise a `syn.Raw` holding the exact bytes with the named reason (the
file's census entry carries the same reason).  Nothing is dropped and nothing is approximated: a tree is trusted
only when it names the claiming plugin and its pin, uses the grammar's kind count, covers the whole file and
prints back to exactly the file's bytes.
-/
namespace Noema.Layer1

structure Classified where
  verdict : Verdict
  id : ObjId
  ty : Ty
  value : DataVal

/-- What the plugin exported for a claimed file: its blob, or the refusal it named, or nothing. -/
structure Export where
  blob : Option ByteArray := none
  refusal : Option String := none

/-- Why a tree is not trusted for a file, or `none` when it is. -/
def untrusted (p : SyntaxPlugin) (kindCount : Nat) (bytes : ByteArray) (blob : ByteArray) : Option String :=
  match decode blob with
  | .error e => some s!"blob does not decode: {e}"
  | .ok t =>
    if t.grammar != p.name then some s!"blob names grammar {t.grammar}"
    else if t.pin != p.pin then some s!"blob names pin {t.pin}"
    else if t.kindCount != kindCount then some s!"kind count {t.kindCount} differs from the table's {kindCount}"
    else if t.base != 0 || t.length != bytes.size then some "tree does not cover the whole file"
    else if print t != bytes then some "printed tree differs from the file"
    else none

/-- The stored form of one file read at `path` with exact `bytes`.  `kindCount` gives a grammar's kind-table size. -/
def classify (ps : List SyntaxPlugin) (kindCount : String → Option Nat) (repository mode path : String)
    (bytes : ByteArray) (ex : Export) : Classified :=
  let src := sourceIdOfBytes repository mode path bytes
  let raw (v : Verdict) : Classified :=
    ⟨v, rawId repository path, .adt tRaw [], rawD src (v.levelReason.2) bytes⟩
  match claimFirst ps path with
  | none =>
    match configKind path with
    | some k =>
      let v : Verdict := .unclaimed (some k)
      ⟨v, configId repository path, .adt tConfig [], configD k src bytes⟩
    | none => raw (.unclaimed none)
  | some p =>
    match ex.blob, ex.refusal with
    | some blob, _ =>
      match kindCount p.name with
      | none => raw (.refused p.name s!"no kind table for grammar {p.name}")
      | some kc =>
        match untrusted p kc bytes blob with
        | some why => raw (.refused p.name why)
        | none =>
          match decode blob with
          | .error e => raw (.refused p.name e)
          | .ok t =>
            match fileOfTree t src "" with
            | some v => ⟨.parsed p.name p.pin, fileId repository path, .adt tFile [], v⟩
            | none => raw (.refused p.name "tree is not a single tree")
    | none, some why => raw (.refused p.name why)
    | none, none => raw (.refused p.name "the plugin exported no tree")

/-- The kind names of `nsyn-export kinds`: rows `code TAB named TAB name`, one per line, in code order. -/
def kindTableOfTsv (text : String) : List String :=
  ((text.splitOn "
").filter fun l => !l.isEmpty).map fun l =>
    match l.splitOn "	" with
    | _ :: _ :: name => "	".intercalate name
    | _ => ""

end Noema.Layer1
