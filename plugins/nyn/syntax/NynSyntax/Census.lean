import NynSyntax.Parse
/-!
# The census of the valley's nyn sources (WG-6469): pure parts

The valley build is ten programs; each one's `build.nyn` names its source directories
(`program.add_source_directory("...")`) and its root module (`root_module = "..."`), and nyn's driver compiles
every `.nyn` file beneath those directories.  `buildDecl` reads both from a `build.nyn`; `resolveDir` makes the
directory path; `reachable` follows `import`s from the root module over the module names the files declare.
-/
namespace NynSyntax

structure BuildDecl where
  root : String
  dirs : Array String

/-- The text of a string token without its quotes. -/
def unquote (s : String) : String :=
  if s.length ≥ 2 && s.startsWith "\"" && s.endsWith "\"" then ((s.drop 1).dropEnd 1).toString else s

/-- `root_module = "m"` and every `<x>.add_source_directory("d")` of a `build.nyn`. -/
def buildDecl (b : ByteArray) : BuildDecl := Id.run do
  let toks := (lex b).filter fun t => !isTrivia t.kind
  let mut root := ""
  let mut dirs : Array String := #[]
  for i in [0:toks.size] do
    let t := (toks[i]?.getD default)
    if t.kind == kIdent && t.str == "root_module" && (toks[i + 1]?.map (·.isP "=")) == some true then
      match toks[i + 2]? with
      | some s => if s.kind == kString then root := unquote s.str
      | none => pure ()
    if t.kind == kIdent && t.str == "add_source_directory" && (toks[i + 1]?.map (·.isP "(")) == some true then
      match toks[i + 2]? with
      | some s => if s.kind == kString then dirs := dirs.push (unquote s.str)
      | none => pure ()
  return { root, dirs }

/-- `base/rel` with `.` and `..` segments resolved; `/` separators. -/
def resolveDir (rel : String) (dir : String) : String :=
  let segs := (rel ++ "/" ++ dir).splitOn "/"
  let out := segs.foldl (fun (acc : List String) s =>
    if s == "" || s == "." then acc
    else if s == ".." then acc.drop 1
    else s :: acc) []
  "/".intercalate out.reverse

/-- The module an import names: the longest prefix of its path that is a declared module. -/
def importTarget (mods : String → Bool) (path : String) : Option String := Id.run do
  let segs := path.splitOn "."
  let mut res : Option String := none
  for k in [0:segs.length] do
    if res.isNone then
      let cand := ".".intercalate (segs.take (segs.length - k))
      if mods cand then res := some cand
  return res

end NynSyntax
