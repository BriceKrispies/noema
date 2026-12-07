import Noema.Ingest.Repo
import Noema.Git.Object
/-!
# Source provenance (layer 1, WG-6475; the source object is the ingest's, WG-6539)

Layer 1 of `docs/VISION.md` holds, next to the syntax trees, where every source file came from.  That provenance
is the ingest's source object (`SemObject.source`, `Noema.Ingest.SourceDecl`): repository, commit, path, git mode,
git blob id, SHA-256 and the exact bytes, named by `Noema.Ingest.sourceId` (repository, mode, blob id and path,
so an unchanged file is the same object at every commit and is never written twice).  A file's syntax tree, or its
exact bytes when no tree is trusted, names its source object by that id (`syn.File.source`).

This module only builds the source object of a file whose exact bytes are at hand (the layer-1 tools read the
bytes themselves): the git blob id is computed from them (`Noema.Git.objectName`), which is what the ingest
records for the same file.
-/
namespace Noema.Layer1

/-- The git blob id of exact bytes: what git names a file's content. -/
def blobIdOf (bytes : ByteArray) : String := Git.objectName .blob bytes

/-- The identity of the source object of a file with these exact bytes at git `mode`. -/
def sourceIdOfBytes (repository mode path : String) (bytes : ByteArray) : ObjId :=
  Ingest.sourceId repository mode (blobIdOf bytes) path

/-- The source object of a file read at `commit`. -/
def sourceObject (repository commit mode path : String) (bytes : ByteArray) : SemObject :=
  .source (Ingest.sourceOf repository commit
    { path, mode, gitBlob := blobIdOf bytes, bytes := bytes.toList })

end Noema.Layer1
