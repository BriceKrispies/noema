import Noema.Query.Index
/-!
# The fact file: how a link step hands relations to the store (WG-6596)

A plugin's extractor reads its own front end's output and writes a **fact file**, tab-separated, one fact per line
(`#` starts a comment; a field holds no tab or line break, `\t`, `\n` and `\\` stand for them):

```
edge    <rel> <src> <dst>  <how>    <path> <site>
unknown <rel> <src> <hint> <reason> <path> <site>
row     <relation> <col1> ... <colN> <path> <site>
```

A `row` line is a resolver row (`Noema.Query.Relations`, which reads them); `parseFile` reads the other two kinds.

* `path` is the file's path in the ingested repository; `site` is `SL:SC-EL:EC` (lines and columns from 1) or `bLO-HI`
  (byte offsets into the file's bytes, `HI` excluded; columns are then counted in bytes).
* `src` is a construct name `<dialect>:<key>`, or `@enclosing`: the innermost construct, of any dialect, whose layer-1
  node in `path` holds the site.  A site that no construct holds (a `const`, a field attribute, top-level code) has the file itself as its source, `file:<path>`:
  the fact keeps its place and is not dropped.

`resolve` turns a line into a `Fact`: the site is checked against the stored file (it must exist in layer 1), byte
ranges become lines and columns, `@enclosing` becomes a name.  Pure; the caller supplies the file's bytes.
-/
namespace Noema.Query
open Noema Noema.Layer1

structure Raw where
  unknown : Bool
  rel : String
  src : String
  x : String
  y : String
  path : String
  site : String
  deriving Repr, Inhabited

def unescape (s : String) : String := Id.run do
  let mut out := ""
  let mut esc := false
  for c in s.toList do
    if esc then
      out := out.push (if c == 't' then '\t' else if c == 'n' then '\n' else c)
      esc := false
    else if c == '\\' then esc := true
    else out := out.push c
  return out

def escape (s : String) : String :=
  s.foldl (fun acc c => if c == '\t' then acc ++ "\\t" else if c == '\n' then acc ++ "\\n" else if c == '\\' then acc ++ "\\\\" else acc.push c) ""

/-- One line of a fact file; `none` for a blank line or a comment. -/
def parseLine (line : String) : Except String (Option Raw) :=
  if line.trimAscii.isEmpty || line.startsWith "#" then .ok none
  else if line.startsWith "row\t" then .ok none
  else
    match (line.splitOn "\t").map unescape with
    | [k, rel, src, x, y, path, site] =>
      if k == "edge" then .ok (some ⟨false, rel, src, x, y, path, site⟩)
      else if k == "unknown" then .ok (some ⟨true, rel, src, x, y, path, site⟩)
      else .error s!"unknown fact kind `{k}`"
    | fs => .error s!"a fact has 7 fields, this has {fs.length}"

def parseFile (text : String) : Except String (List Raw) :=
  (text.splitOn "\n").foldlM (fun acc l => do
    match ← (parseLine (l.dropEnd (if l.endsWith "\r" then 1 else 0)).toString) with
    | some r => pure (acc ++ [r])
    | none => pure acc) []

/-- The byte offsets where each line of the bytes starts. -/
def lineStarts (b : ByteArray) : Array Nat := Id.run do
  let mut s : Array Nat := #[0]
  for i in [0:b.size] do
    if b.data[i]?.getD 0 == 10 then s := s.push (i + 1)
  return s

/-- Line and column (from 1) of a byte offset. -/
def lineCol (starts : Array Nat) (off : Nat) : Nat × Nat := Id.run do
  let mut lo := 0
  let mut hi := starts.size
  -- the last line whose start is at most `off`
  for _ in [0:64] do
    if lo + 1 < hi then
      let mid := (lo + hi) / 2
      if starts.getD mid 0 ≤ off then lo := mid else hi := mid
  return (lo + 1, off - starts.getD lo 0 + 1)

def parseNat (s : String) : Except String Nat :=
  match s.toNat? with
  | some n => .ok n
  | none => .error s!"`{s}` is not a number"

/-- The span a site names, as `(sl, sc, el, ec)`. -/
def spanOfSite (bytes : ByteArray) (site : String) : Except String (Nat × Nat × Nat × Nat) :=
  if site.startsWith "b" then
    match (site.drop 1).toString.splitOn "-" with
    | [a, b] => do
      let lo ← parseNat a
      let hi ← parseNat b
      if hi > bytes.size || lo > hi then .error s!"byte range {lo}..{hi} is outside the file ({bytes.size} bytes)"
      else
        let st := lineStarts bytes
        let (sl, sc) := lineCol st lo
        let (el, ec) := lineCol st hi
        .ok (sl, sc, el, ec)
    | _ => .error s!"bad byte site `{site}`"
  else
    match site.splitOn "-" with
    | [a, b] =>
      match a.splitOn ":", b.splitOn ":" with
      | [sl, sc], [el, ec] => do .ok (← parseNat sl, ← parseNat sc, ← parseNat el, ← parseNat ec)
      | _, _ => .error s!"bad site `{site}`"
    | _ => .error s!"bad site `{site}`"

def posLe (a b : Nat × Nat) : Bool := a.1 < b.1 || (a.1 == b.1 && a.2 ≤ b.2)

/-- The innermost construct of the index whose node in `path` holds the span. -/
def Index.enclosing (ix : Index) (path : String) (sl sc el ec : Nat) : Option Construct :=
  ix.constructs.foldl (fun best c =>
    if c.file == path && c.sl > 0 && posLe (c.sl, c.sc) (sl, sc) && posLe (el, ec) (c.el, c.ec) then
      match best with
      | none => some c
      | some b => if posLe (b.sl, b.sc) (c.sl, c.sc) && posLe (c.el, c.ec) (b.el, b.ec) then some c else best
    else best) none

/-- A raw fact as a fact of the store.  `siteId` is the layer-1 object of a path; `bytes` its exact bytes. -/
def resolve (ix : Index) (siteId : String → String) (bytes : String → Option ByteArray) (r : Raw) : Except String Fact := do
  let id := siteId r.path
  unless ix.files.contains r.path do throw s!"{r.path}: not a file of layer 1 ({id})"
  let some bs := bytes r.path | throw s!"{r.path}: no bytes to read the site from"
  let (sl, sc, el, ec) ← spanOfSite bs r.site
  let a : Site := ⟨id, r.path, sl, sc, el, ec⟩
  let src ←
    if r.src == "@enclosing" then
      match ix.enclosing r.path sl sc el ec with
      | some c => pure c.name
      | none => pure ("file:" ++ r.path)
    else pure r.src
  if r.unknown then pure (.unknown r.rel src r.x r.y a) else pure (.edge r.rel src r.x r.y a)


/-- A route template with its parameters replaced by `{}`: `/reports/fees/{memberId:long}` is `/reports/fees/{}`. -/
def normRoute (p : String) : String := Id.run do
  let mut out := ""
  let mut depth := 0
  for c in p.toList do
    if c == '{' then
      if depth == 0 then out := out ++ "{}"
      depth := depth + 1
    else if c == '}' then depth := depth - 1
    else if depth == 0 then out := out.push c
  return out

end Noema.Query
