import DataFormats.Value
import Std.Data.HashSet
import Noema.Api.Json
import Noema.Layer1.SourceSeq

/-! Isolated Git rule files (WG-7036). All queries are relative to the file's
directory, case-sensitive and independent of the host, index, filters, global
attributes or other rule files. The supported fragment has literal parent
segments, at most one star in the final component and positive patterns.
A second interpreter enumerates candidate prefixes from the original patterns.
Neither interpreter sends a pattern to Git or opens a target file. -/
namespace DataFormats.GitRules
open Noema Noema.Layer1
open Noema.Json (J)

private def line := "data.git.Line"
private def attr := "data.git.Attribute"

def types : List (ObjId × SemObject) :=
  [(attr,.type ⟨0,[⟨"Set",[.str]⟩,⟨"Unset",[.str]⟩,⟨"Unspecified",[.str]⟩,⟨"Value",[.str,.str]⟩]⟩),
   (line,.type ⟨0,[⟨"Blank",[.str]⟩,⟨"Comment",[.str,.str]⟩,
     ⟨"Rule",[.bool,.bool,SourceSeq.ty .str,.str,.bool,.str,SourceSeq.ty (.adt attr []),.str]⟩]⟩)]

private structure Attr where
  name : String
  state : Nat
  val : String := ""
  deriving BEq

private structure Rule where
  anchored : Bool
  directory : Bool
  parents : List String
  left : String
  star : Bool
  right : String
  attributes : List Attr
  deriving BEq

private def simple (s : String) := s.toList.all fun c => c.isAlphanum || ['.','_','-'].contains c

private def attributeOf (s : String) : Except String Attr := do
  let (name,state,v) ← match s.toList with
    | '-' :: cs => pure (String.ofList cs,1,"")
    | '!' :: cs => pure (String.ofList cs,2,"")
    | _ => match s.splitOn "=" with
      | [k] => pure (k,0,"")
      | [k,v] => do
        unless simple v && !v.isEmpty do throw "unsupported Git attribute value"
        pure (k,3,v)
      | _ => throw "invalid Git attribute assignment"
  if name.isEmpty || name.startsWith "-" || !simple name || name == "binary" then
    throw "invalid attribute name or unsupported Git attribute macro"
  return ⟨name,state,v⟩

private def ruleOf (attrs : Bool) (s : String) : Except String Rule := do
  let word :: args := s.splitOn " " | throw "empty Git rule"
  if attrs == args.isEmpty then throw "expected a Git pattern with the appropriate attribute list"
  let anchored := word.startsWith "/"
  let directory := word.endsWith "/"
  if directory && attrs then throw "Git directory-only attribute pattern is unsupported"
  let parts := ((word.drop (if anchored then 1 else 0)).dropEnd (if directory then 1 else 0)).toString.splitOn "/"
  let parents := parts.dropLast
  unless parents.all (fun k => !k.isEmpty && k != "." && k != ".." && simple k) do
    throw "expected literal Git pattern directories"
  let leaf := parts.getLastD ""
  let (l,star,r) ← match leaf.splitOn "*" with
    | [l] => pure (l,false,"")
    | [l,r] => pure (l,true,r)
    | _ => throw "only one Git wildcard per basename is supported"
  if leaf.isEmpty || leaf == "." || leaf == ".." || !simple l || !simple r then
    throw "unsupported Git pattern, negation or escape"
  let assignments ← args.mapM attributeOf
  let keys := assignments.map (·.name)
  unless keys.eraseDups == keys do throw "duplicate attribute on one Git pattern"
  return ⟨anchored,directory,parents,l,star,r,assignments⟩

private def stateName (a : Attr) : String :=
  match a.state with | 0 => "set" | 1 => "unset" | 2 => "unspecified" | _ => "value"

private def toValue (r : Rule) : Value :=
  .obj [(.str "anchored",.bool r.anchored),(.str "directory",.bool r.directory),
    (.str "parents",.arr (r.parents.map Value.str)),(.str "left",.str r.left),
    (.str "wildcard",.bool r.star),(.str "right",.str r.right),
    (.str "attributes",.arr (r.attributes.map fun a => .obj [
      (.str "name",.str a.name),(.str "state",.str (stateName a)),
      (.str "value",if a.state == 3 then .str a.val else .null)]))]

private def encode (r : Rule) (eol : String) : DataVal :=
  let attrs := r.attributes.toArray.map fun a =>
    DataVal.con attr a.state (if a.state == 3 then [strD a.name,strD a.val] else [strD a.name])
  .con line 2 [.lit (.bool r.anchored),.lit (.bool r.directory),SourceSeq.pack (r.parents.toArray.map strD),
    strD r.left,.lit (.bool r.star),strD r.right,SourceSeq.pack attrs,strD eol]

private def parse (attrs : Bool) (bytes : ByteArray) : Except String (ValueDecl × List Rule) := do
  let some s := String.fromUTF8? bytes | throw "expected UTF-8 Git rules"
  let parts := (s.splitOn "\n").toArray
  let mut rows := #[]
  let mut rules := #[]
  for h : i in [:parts.size] do
    let raw := parts[i]
    let last := i+1 == parts.size
    if last && raw.isEmpty then break
    let cr := !last && raw.endsWith "\r"
    let body := if cr then (raw.dropEnd 1).toString else raw
    if body.contains '\x00' || body.contains '\r' then throw "invalid control character in Git rule file"
    let eol := if last then "" else if cr then "\r\n" else "\n"
    if body.isEmpty then rows := rows.push (.con line 0 [strD eol])
    else if body.startsWith "#" then rows := rows.push (.con line 1 [strD (body.drop 1).toString,strD eol])
    else
      let r ← (ruleOf attrs body).mapError (fun msg => s!"Git rule {i+1}: {msg}")
      rows := rows.push (encode r eol)
      rules := rules.push r
  return (⟨SourceSeq.ty (.adt line []), SourceSeq.pack rows⟩,rules.toList)

def readDocument (attrs : Bool) (b : ByteArray) : Except String (ValueDecl × Value) := do
  let (doc,rules) ← parse attrs b
  return (doc,.arr (rules.map toValue))

private def printAttr : DataVal → Option String
  | .con _ 0 [.lit (.str k)] => some k
  | .con _ 1 [.lit (.str k)] => some ("-" ++ k)
  | .con _ 2 [.lit (.str k)] => some ("!" ++ k)
  | .con _ 3 [.lit (.str k),.lit (.str v)] => some (k ++ "=" ++ v)
  | _ => none

def write (doc : ValueDecl) : Option ByteArray := do
  let mut out := ""
  for d in ← SourceSeq.unpack doc.val do
    match d with
    | .con _ 0 [.lit (.str eol)] => out := out ++ eol
    | .con _ 1 [.lit (.str s),.lit (.str eol)] => out := out ++ "#" ++ s ++ eol
    | .con _ 2 [.lit (.bool root),.lit (.bool dir),ps,.lit (.str l),.lit (.bool star),.lit (.str r),as,
        .lit (.str eol)] =>
      if root then out := out ++ "/"
      for p in ← SourceSeq.unpack ps do
        let .lit (.str s) := p | none
        out := out ++ s ++ "/"
      out := out ++ l ++ (if star then "*" else "") ++ r ++ (if dir then "/" else "")
      for a in ← SourceSeq.unpack as do out := out ++ " " ++ (← printAttr a)
      out := out ++ eol
    | _ => none
  return out.toUTF8

/-- Read a rule independently by delimiters from right to left. Retain
the uncompiled pattern for the prefix-enumerating reference matcher. -/
private def rawRules (b : ByteArray) : Except String (List (String × Rule)) := do
  let some s := String.fromUTF8? b | throw "invalid Git rule encoding"
  let mut result := #[]
  for row in s.crlfToLf.splitOn "\n" do
    if row.isEmpty || row.startsWith "#" then continue
    let (pat,rest) := row.toList.span (· != ' ')
    let mut assignments := #[]
    for a in (String.ofList rest).splitOn " " do
      if a.isEmpty then continue
      let (key,tail) := a.toList.span (· != '=')
      let k := String.ofList key
      let v := String.ofList (tail.drop 1)
      let (name,state) := if k.startsWith "!" then ((k.drop 1).toString,2)
        else if k.startsWith "-" then ((k.drop 1).toString,1) else (k,if tail.isEmpty then 0 else 3)
      assignments := assignments.push (Attr.mk name state v)
    let dir := pat.getLast? == some '/'
    let root := pat.head? == some '/'
    let body := String.ofList ((if dir then pat.dropLast else pat).drop (if root then 1 else 0))
    let last :: ancestors := (body.splitOn "/").reverse | throw "no Git pattern"
    let (rhs,left) := last.toList.reverse.span (· != '*')
    let star := !left.isEmpty
    let l := if star then String.ofList (left.drop 1).reverse else last
    let r := if star then String.ofList rhs.reverse else ""
    result := result.push (String.ofList pat,Rule.mk root dir ancestors.reverse l star r assignments.toList)
  return result.toList

def reference (b : ByteArray) : Except String Value := do
  return .arr ((← rawRules b).map (fun x => toValue x.2))

private def hit (attrs : Bool) (parts : List String) (r : Rule) : Bool := Id.run do
  let nameOK := fun (s : String) =>
    if r.star then s.startsWith r.left && s.endsWith r.right && s.length >= r.left.length + r.right.length
    else s == r.left
  if r.anchored || !r.parents.isEmpty then
    let n := r.parents.length
    unless parts.take n == r.parents do return false
    if attrs && parts.length != n+1 then return false
    if r.directory && parts.length == n+1 then return false
    return (parts[n]?).any nameOK
  if attrs then return parts.getLast?.any nameOK
  return (if r.directory then parts.dropLast else parts).any nameOK

private def rawHit (attrs : Bool) (parts : List String) (pattern : String) : Bool := Id.run do
  let dir := pattern.endsWith "/"
  let p := if dir then (pattern.dropEnd 1).toString else pattern
  let exactPath := p.contains '/'
  let body := if p.startsWith "/" then (p.drop 1).toString else p
  let mut path := ""
  for part in parts, i in [:parts.length] do
    path := if path.isEmpty then part else path ++ "/" ++ part
    if attrs && i+1 < parts.length || dir && i+1 == parts.length then continue
    let target := if exactPath then path else part
    match body.splitOn "*" with
    | [k] => if target == k then return true
    | [l,r] =>
      if target.startsWith l then
        let rest := (target.drop l.length).toString
        if !rest.contains '/' && rest.endsWith r then return true
    | _ => return false
  return false

private def decidePath (attrs : Bool) (rules : List Rule) (raw : List (String × Rule))
    (path : String) : Except String (List Attr × Bool) := do
  let parts := path.splitOn "/"
  if path.contains '\x00' || parts.any (fun s => s.isEmpty || s == "." || s == "..") then
    throw "expected a relative file path beneath this rule file"
  let selected := rules.filter (hit attrs parts)
  let checked := (raw.filter (fun (pattern,_) => rawHit attrs parts pattern)).map Prod.snd
  unless selected == checked do throw s!"Git matchers disagree for {path}"
  let applied := selected.flatMap (·.attributes)
  let final := applied.foldl (fun acc a => a :: acc.filter (fun prev => prev.name != a.name)) []
  let mut seen : Std.HashSet String := {}
  let mut expected := #[]
  for a in (checked.flatMap (·.attributes)).reverse do
    unless seen.contains a.name do
      seen := seen.insert a.name
      expected := expected.push a
  unless final == expected.toList do throw "Git attribute precedence mismatch"
  return (final,!selected.isEmpty)

/-- Cross-check in-scope files and distinguishing cases, including ignored
ancestors, anchoring and wildcard boundaries. -/
def verify (attrs : Bool) (b : ByteArray) (paths : Array String) : Except String Unit := do
  let (_,rules) ← parse attrs b
  let raw ← rawRules b
  unless rules == raw.map Prod.snd do throw "Git rule decoders disagree"
  for path in paths do discard <| decidePath attrs rules raw path
  for r in rules do
    for middle in ["","x"] do
      let leaf := r.left ++ middle ++ r.right
      if leaf.isEmpty || leaf == "." || leaf == ".." then continue
      let name := "/".intercalate (r.parents ++ [leaf])
      for path in [name,name ++ "/file","parent/" ++ name,"parent/" ++ name ++ "/file",name ++ ".x"] do
        discard <| decidePath attrs rules raw path

def query (attrs : Bool) (b : ByteArray) (path : String) : Except String J := do
  let (_,rules) ← parse attrs b
  let (assignments,matched) ← decidePath attrs rules (← rawRules b) path
  if !attrs then return .obj [("ignored",.bool matched)]
  let fields := assignments.map fun a =>
    (a.name,J.obj [("state",.str (stateName a)),("value",if a.state == 3 then .str a.val else .null)])
  return .obj [("attributes",.obj fields)]

end DataFormats.GitRules
