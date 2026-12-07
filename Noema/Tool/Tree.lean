import Noema.Graph.Object
/-!
# Toolchain trees: manifest well-formedness and text (WG-6575)

A tool object may carry a `ToolTree`: the manifest (relative path, size, SHA-256 per file) of a directory
tree its binary needs around itself.  This module is the pure part: what makes a manifest well-formed and its
canonical text.  The text's SHA-256 is the tree's key (the staging folder's name, computed by the shell,
`NoemaShell.Toolchain`); two manifests with the same files have the same text, so the same key.
-/
namespace Noema.Tool

open Noema

def isHex64' (s : String) : Bool :=
  decide (s.length = 64) && s.toList.all fun c => c.isDigit || decide ('a' ≤ c ∧ c ≤ 'f')

/-- A path inside a tree: nonempty `/`-separated components, none empty, `.` or `..`, no backslash, no
drive colon, no control character; it names a file below the tree root and nowhere else. -/
def treePathOk (p : String) : Bool :=
  !p.isEmpty && !p.startsWith "/" &&
  !p.toList.any (fun c => c == '\\' || c == ':' || c.toNat < 32 || c == '*' || c == '?' || c == '"' || c == '<' ||
                          c == '>' || c == '|') &&
  (p.splitOn "/").all fun c => !c.isEmpty && c != "." && c != ".." && !c.endsWith "." && !c.endsWith " "

/-- Strictly increasing by path, and no two paths equal when case is ignored (Windows paths are
case-insensitive, so such a pair would be one file). -/
def sortedUnique : List TreeFile → Bool
  | a :: b :: rest => decide (a.path < b.path) && a.path.toLower != b.path.toLower && sortedUnique (b :: rest)
  | _ => true

/-- `src` is a tree path prefix (empty = the whole tree, else a directory path) with a host directory hint. -/
def sourceOk (s : String × String) : Bool :=
  (s.1.isEmpty || treePathOk s.1) && !s.2.isEmpty && !s.2.toList.any (fun c => c == '\x00')

/-- What `ToolDecl.wf` demands of a tree: nonempty; every path well-formed and every hash 64-hex; strictly
sorted; the binary's entry present and hashing to `binarySha`; source hints well-formed. -/
def _root_.Noema.ToolTree.wf (t : ToolTree) (binarySha : String) : Except String Unit :=
  if t.files.isEmpty then .error "a toolchain tree has no files"
  else if !t.files.all (fun f => treePathOk f.path) then
    .error "a toolchain tree path must be a relative '/'-separated path (no '..', backslash, drive or wildcard)"
  else if !t.files.all (fun f => isHex64' f.sha256) then .error "a toolchain tree file needs a 64-hex sha256"
  else if !sortedUnique t.files then
    .error "toolchain tree files must be strictly sorted by path with no two paths equal ignoring case"
  else if !t.sources.all sourceOk then .error "a toolchain tree source is (path prefix, host directory)"
  else match t.files.find? (fun f => f.path == t.exe) with
    | none => .error "the tree's binary is not among its files"
    | some f => if f.sha256 == binarySha then .ok () else .error "the tree's binary does not hash to the tool's sha256"

/-- The canonical text of a manifest, one line per file in order: `path TAB size TAB sha256 LF`.  Its SHA-256
is the tree's key. -/
def treeText (t : ToolTree) : String :=
  String.join (t.files.map fun f => s!"{f.path}\t{f.size}\t{f.sha256}\n")

/-- Total size in bytes. -/
def treeBytes (t : ToolTree) : Nat := (t.files.map (·.size)).sum

end Noema.Tool
