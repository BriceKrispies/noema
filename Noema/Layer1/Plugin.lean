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

/-- How a grammar's string literals are cooked into values (the `literal` relation, `docs/design/extractors-as-rules.md`).
Data only: the node kinds are the grammar's own names, and one escape cooker serves every grammar. -/
structure LiteralForm where
  /-- branch kinds that are string literals -/
  strings : List String := []
  /-- kinds (token or branch) whose bytes are the literal's text as written -/
  content : List String := []
  /-- token kinds that are escape sequences (`\n`, `\u{41}`, `{{`) -/
  escapes : List String := []
  /-- kinds that make a literal a template with holes: such a literal has no value -/
  holes : List String := []
  /-- the value is the resolver's constant (`const_value`), not cooked from the tree -/
  fromResolver : Bool := false
  deriving Repr, Inhabited

/-- How a data grammar (JSON, XML, ...) nests keyed values: what the `data_key` built-in walks to give a node its key
path (NM-26). Data only, in the grammar's own kind names; what a path means is rules. -/
structure DataForm where
  /-- branch kinds that are a keyed member: the child-index path from the member to its key node, and a prefix of the
  key (`@` for an XML attribute). The key is the key node's literal, else the text of its tokens. -/
  members : List (String × List Nat × String) := []
  /-- branch kinds that are an ordered sequence, with the kinds of their children that are not items (brackets,
  separators, comments): an item's key is its position among the items, from 0 -/
  sequences : List (String × List String) := []
  /-- kinds that are a scalar value (a string, a number, an attribute value, element text): with the members, the
  nodes `data_key` answers for; a member's key node is not a value and has no key path -/
  scalars : List String := []
  deriving Repr, Inhabited

structure SyntaxPlugin where
  name : String
  /-- Each language the grammar parses, with its file extensions (lower case, no dot). -/
  languages : List (String × List String)
  pin : String
  literals : LiteralForm := {}
  data : DataForm := {}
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

/-- The kind of project configuration a file is by its name (a build file, a package manifest, a lock file): these
are held as `syn.Config` objects, exact bytes tagged with the kind, until a plugin parses them. -/
def configKind (path : String) : Option String :=
  let name := (path.splitOn "/").getLastD path
  if name == "Cargo.toml" then some "cargo-manifest"
  else if name == "Cargo.lock" then some "cargo-lock"
  else if name == "build.nyn" then some "nyn-build"
  else if name == "nyn.package" then some "nyn-package"
  else if name == "package.json" then some "npm-manifest"
  else if name == "package-lock.json" then some "npm-lock"
  else if name == "tsconfig.json" then some "typescript-config"
  else if name == "go.mod" then some "go-module"
  else if name == "go.sum" then some "go-sums"
  else if name == "pyproject.toml" then some "python-project"
  else if name == "requirements.txt" then some "python-requirements"
  else if name == "lakefile.lean" || name == "lakefile.toml" || name == "lake-manifest.json" then some "lake-build"
  else if name == "lean-toolchain" then some "lean-toolchain"
  else if name.endsWith ".csproj" || name.endsWith ".props" || name.endsWith ".targets" then some "msbuild-project"
  else if name.endsWith ".sln" then some "msbuild-solution"
  else if name == "Makefile" then some "make"
  else none

/-- What happened to one file (the census's level and reason, `Census.lean`). -/
inductive Verdict where
  /-- A lossless tree of the file is stored: its plugin and the pin of the grammar. -/
  | parsed (plugin pin : String)
  /-- A plugin claimed the file but no tree is trusted: exact bytes with the named reason. -/
  | refused (plugin reason : String)
  /-- No plugin claims the file: exact bytes, not understood.  A project-configuration file keeps its kind. -/
  | unclaimed (config : Option String)
  deriving Repr, Inhabited

/-- A census entry's level and reason for a verdict. -/
def Verdict.levelReason : Verdict → String × String
  | .parsed p pin => ("syntax", s!"parsed by {p} ({pin})")
  | .refused p why => ("bytes", s!"refused by {p}: {why}")
  | .unclaimed none => ("bytes", "bytes, not understood")
  | .unclaimed (some k) => ("bytes", s!"bytes, not understood (project configuration: {k})")

end Noema.Layer1
