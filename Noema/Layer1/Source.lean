import Noema.Graph.Object
/-!
# Source provenance (layer 1, WG-6475)

Layer 1 of `docs/VISION.md` holds, next to the syntax trees, where every source file came from.  A `Source` is the
provenance of one file: the repository, the commit whose ingest stored it, its path in the repository, its git
mode and the SHA-256 of its exact bytes (lower-case hex).  It is held as a value object of type `syn.Source`
(`Model.lean`); `toData` and `ofData` are its canonical encoding and `ofData_toData` says they round trip.

A file's syntax tree, or its exact bytes when no tree is trusted, names its `Source` by object id.  A source whose
bytes did not change keeps its object across commits (`Source.keep`): the commit field names the commit that first
stored it, so an unchanged file is never rewritten.
-/
namespace Noema.Layer1

structure Source where
  repository : String
  commit : String
  path : String
  mode : String
  sha256 : String
  deriving Repr, Inhabited, DecidableEq

def tSource : TypeId := "syn.Source"

def Source.toData (s : Source) : DataVal :=
  .con tSource 0 [.lit (.str s.repository), .lit (.str s.commit), .lit (.str s.path), .lit (.str s.mode),
    .lit (.str s.sha256)]

def Source.ofData : DataVal → Option Source
  | .con t 0 [.lit (.str r), .lit (.str c), .lit (.str p), .lit (.str m), .lit (.str h)] =>
    if t == tSource then some ⟨r, c, p, m, h⟩ else none
  | _ => none

/-- The canonical encoding round trips. -/
theorem Source.ofData_toData (s : Source) : Source.ofData s.toData = some s := by
  cases s with
  | mk r c p m h => simp [Source.toData, Source.ofData]

/-- The object to store for a file read at a commit: the one already stored when the file's bytes and mode are
unchanged, else the new one. -/
def Source.keep (old : Option Source) (new : Source) : Source :=
  match old with
  | some o => if o.repository == new.repository && o.path == new.path && o.mode == new.mode &&
      o.sha256 == new.sha256 then o else new
  | none => new

/-- The object id of a file's provenance. -/
def sourceId (repository path : String) : ObjId := "syn.source:" ++ repository ++ ":" ++ path

end Noema.Layer1
