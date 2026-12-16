import Noema.Ingest.Repo
import Noema.Layer1.SourceSeq
import NoemaShell.Plugin

/-! A revision's root .noemaignore is a literal path language. An optional
leading slash anchors the spelling explicitly. A trailing slash selects a
directory, and therefore its descendants. No platform glob semantics. -/
namespace NoemaShell.Ignore
open Noema Noema.Layer1 Noema.Ingest

def file := ".noemaignore"

structure Policy where
  files : Std.HashSet String := {}
  dirs : Std.HashSet String := {}

def Policy.skip (policy : Policy) (path : String) (dir : Bool) : Bool :=
  if dir then policy.dirs.contains path else policy.files.contains path

def Policy.excludesSubtree (policy : Policy) (path : String) : Bool :=
  policy.dirs.toList.any fun dir => path == dir || path.startsWith (dir ++ "/")

def Policy.rules (policy : Policy) : List String :=
  ((policy.files.toArray ++ policy.dirs.toArray.map (· ++ "/")).qsort (· < ·)).toList

private def row := "ingest.ignore.Line"
private def doc := "ingest.ignore.Policy"
private def key (sha : String) := "ingest.ignore:" ++ sha
private def types : List (ObjId × SemObject) :=
  [SourceSeq.object,
   (row,.type ⟨0,[⟨"Space",[.str,.str]⟩,⟨"Comment",[.str,.str]⟩,
     ⟨"Path",[.str,.bool,.bool,.str]⟩]⟩),
   (doc,.type ⟨0,[⟨"Policy",[.bool,SourceSeq.ty (.adt row [])]⟩]⟩)]

def parse (bytes : ByteArray) : Except String (Policy × ValueDecl) := do
  let some raw := String.fromUTF8? bytes | throw ".noemaignore must be UTF-8"
  let bom := raw.startsWith "\uFEFF"
  let text := if bom then (raw.drop 1).toString else raw
  let lines := text.splitOn "\n"
  let mut policy : Policy := {}
  let mut rows := #[]
  for line in lines, i in [:lines.length] do
    let last := i+1 == lines.length
    if last && line.isEmpty then break
    let cr := !last && line.endsWith "\r"
    let s := if cr then (line.dropEnd 1).toString else line
    let eol := strD (if last then "" else if cr then "\r\n" else "\n")
    let err := s!".noemaignore line {i+1}"
    if s.contains '\r' || s.contains '\x00' then throw s!"{err}: invalid character"
    if s.trimAscii.isEmpty then
      rows := rows.push (.con row 0 [strD s,eol])
    else if s.startsWith "#" then
      rows := rows.push (.con row 1 [strD (s.drop 1).toString,eol])
    else
      let anchored := s.startsWith "/"
      let dir := s.endsWith "/"
      let p := (s.drop (if anchored then 1 else 0) |>.dropEnd (if dir then 1 else 0)).toString
      unless safePath p && p != file && s.trimAscii.toString == s &&
          !s.startsWith "!" && !['*','?','[',']'].any (s.contains ·) do
        throw s!"{err}: expected a literal repository-relative file or directory"
      if dir then policy := {policy with dirs := policy.dirs.insert p}
      else policy := {policy with files := policy.files.insert p}
      rows := rows.push (.con row 2 [strD p,.lit (.bool anchored),.lit (.bool dir),eol])
  return (policy,⟨.adt doc [],.con doc 0 [.lit (.bool bom),SourceSeq.pack rows]⟩)

private def render (v : ValueDecl) : Except String ByteArray := do
  let .con _ 0 [.lit (.bool bom),xs] := v.val | throw "invalid ignore policy"
  let some lines := SourceSeq.unpack xs | throw "invalid ignore lines"
  let mut s := if bom then "\uFEFF" else ""
  for line in lines do
    match line with
    | .con _ 0 [.lit (.str space),.lit (.str nl)] => s := s ++ space ++ nl
    | .con _ 1 [.lit (.str comment),.lit (.str nl)] => s := s ++ "#" ++ comment ++ nl
    | .con _ 2 [.lit (.str p),.lit (.bool anchor),.lit (.bool dir),.lit (.str nl)] =>
      s := s ++ (if anchor then "/" else "") ++ p ++ (if dir then "/" else "") ++ nl
    | _ => throw "invalid ignore rule"
  let bytes := s.toUTF8
  unless (← parse bytes).2 == v do throw "stored ignore policy changed"
  return bytes

def elaborator : SourceElaborator where
  name := "repository-ignore"
  claims := (· == file)
  read := fun _ _ bytes => pure do
    let (policy,v) ← parse bytes
    let output ← render v
    unless (← parse output).1.rules == policy.rules do throw "ignore rules changed during reconstruction"
    return {
      objects := types ++ [(key (Hash.sha256HexBA bytes),.value v)]
      level := .meaning
      reason := s!"Applied {policy.rules.length} root-relative exclusions to the pinned Git tree and replayed the policy"}
  writer := fun snap path sha => do
    guard (path == file)
    let o ← snap.get? (key sha)
    return do
      let .value v := o | throw "missing ignore policy"
      let bytes ← render v
      unless Hash.sha256HexBA bytes == sha do throw "ignore policy digest mismatch"
      return bytes

end NoemaShell.Ignore
