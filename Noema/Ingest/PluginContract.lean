import Noema.Graph.Object
/-!
# Plugin contract for codebase ingestion (WG-6539)

The minimal interface between the ingest front door (`Noema.Ingest.Repo`, `NoemaShell.Repo`) and the
language plugins. A plugin *claims* the files that are its own; files no plugin claims stay exact bytes,
marked not understood. A plugin registers its claimers with its `NoemaShell.Plugin` record.

WG-6475 (the shared layer-1 model, the generic tree-sitter exporter and the plugin manifest) adopts this
interface, or replaces it by a mechanical merge. Nothing here names a language.
-/
namespace Noema.Ingest

/-- How far Noema understands a file (docs/VISION.md, "Three layers"): exact bytes only, a lossless syntax
tree (layer 1), the language's semantic dialect (layer 2), or the shared meaning (layer 3). -/
inductive Level where
  | bytes
  | syntax
  | semantics
  | meaning
  deriving Repr, Inhabited

def Level.name : Level → String
  | .bytes => "bytes"
  | .syntax => "syntax"
  | .semantics => "semantics"
  | .meaning => "meaning"

/-- A plugin's claim on files. `claims path` is decided from the repository path alone (WG-7042): the census of a
tree is then known from its listing, without reading a blob, and the same path is always claimed by the same
plugin. -/
structure Claimer where
  name : String
  claims : String → Bool

/-- The first plugin that claims a file, if any. -/
def classify (cs : List Claimer) (path : String) : Option Claimer :=
  cs.find? fun c => c.claims path

end Noema.Ingest
