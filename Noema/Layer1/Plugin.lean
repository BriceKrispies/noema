import Noema.Layer1.Model
/-!
# The syntax-plugin contract (layer 1, WG-6475)

A syntax plugin is a language's way into layer 1.  It has four entry points (`plugins/syntax/FORMAT.md`):

* **manifest**: `SyntaxPlugin`, below: its name (the grammar tag written into every tree), the languages it parses
  with their file extensions, and its grammar pin.
* **claim**: `SyntaxPlugin.claims path`, decided from the path alone (the extension), so the same file is always
  claimed by the same plugin.  `claimFirst` is the census's question: which registered plugin owns this file.
* **parse**: turns a region of a host file, `[lo, hi)` of its bytes, into an NSYN blob (`Nsyn.lean`) whose
  offsets are absolute in the host file.  The parser is the plugin's own toolchain (for the tree-sitter plugins,
  the pinned grammar run by `nsyn-export`); the core only decodes what it returns and checks that printing the
  tree gives the region's bytes (`Verdict`).
* **describe**: `SyntaxPlugin.describe`, one JSON line with the manifest.

A claimed file whose tree cannot be trusted is not dropped: it stays exact bytes with a named refusal
(`Verdict.refused`), and a file no plugin claims stays exact bytes marked not understood (`Verdict.unclaimed`).
-/
namespace Noema.Layer1

structure SyntaxPlugin where
  name : String
  /-- Each language the grammar parses, with its file extensions (lower case, no dot). -/
  languages : List (String × List String)
  pin : String
  deriving Repr, Inhabited

/-- The extension of a path: the text after the last `.` of its last component, lower-cased. -/
def extensionOf (path : String) : Option String :=
  let comp := (path.splitOn "/").getLastD path
  match comp.splitOn "." with
  | [] | [_] => none
  | parts => some (parts.getLastD "").toLower

def SyntaxPlugin.claims (p : SyntaxPlugin) (path : String) : Bool :=
  match extensionOf path with
  | none => false
  | some e => p.languages.any fun (_, exts) => exts.contains e

/-- The first registered plugin that claims `path`. -/
def claimFirst (ps : List SyntaxPlugin) (path : String) : Option SyntaxPlugin :=
  ps.find? fun p => p.claims path

def jsonStr (s : String) : String := "\"" ++ (s.replace "\\" "\\\\").replace "\"" "\\\"" ++ "\""

def SyntaxPlugin.describe (p : SyntaxPlugin) : String :=
  let langs := p.languages.map fun (n, es) =>
    "{\"language\":" ++ jsonStr n ++ ",\"extensions\":[" ++ ",".intercalate (es.map jsonStr) ++ "]}"
  "{\"plugin\":" ++ jsonStr p.name ++ ",\"pin\":" ++ jsonStr p.pin ++ ",\"languages\":[" ++ ",".intercalate langs ++ "]}"

/-- What happened to one file (the census's level and reason, `Census.lean`). -/
inductive Verdict where
  /-- A lossless tree of the file is stored: its plugin and the pin of the grammar. -/
  | parsed (plugin pin : String)
  /-- A plugin claimed the file but no tree is trusted: exact bytes with the named reason. -/
  | refused (plugin reason : String)
  /-- No plugin claims the file: exact bytes, not understood. -/
  | unclaimed
  deriving Repr, Inhabited

/-- A census entry's level and reason for a verdict. -/
def Verdict.levelReason : Verdict → String × String
  | .parsed p pin => ("syntax", s!"parsed by {p} ({pin})")
  | .refused p why => ("bytes", s!"refused by {p}: {why}")
  | .unclaimed => ("bytes", "bytes, not understood")

end Noema.Layer1
