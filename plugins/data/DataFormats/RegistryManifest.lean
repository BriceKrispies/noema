import DataFormats.Oracle
import DataFormats.TomlSource
import Noema.Persist.Hex
import Std.Data.HashMap

/-! Ordered package/version/SHA-256 declarations. The comparison establishes
equality with the complete registry subset of a Cargo lock, independent of
row order. It makes no assertion about a vendor directory or downloaded code. -/
namespace DataFormats.RegistryManifest
open Noema Noema.Layer1

private def line := "data.registry.Line"
private def comparison := "data.registry.LockComparison"

def types : List (ObjId × SemObject) :=
  [(line,.type ⟨0,[⟨"Blank",[.str]⟩,⟨"Comment",[.str,.str]⟩,⟨"Package",[.str,.str,.bytes,.str]⟩]⟩),
   (comparison,.type ⟨0,[⟨"Compared",[.str,.str,.str,.int]⟩]⟩)]

private def packageValue (name version hash : String) : Value :=
  .obj [(.str "name",.str name),(.str "version",.str version),(.str "sha256",.str hash)]

private def validName (s : String) : Bool :=
  !s.isEmpty && s.toList.all (fun c => c.isAlphanum || c == '-' || c == '_')

private def validVersion (s : String) : Bool :=
  !s.isEmpty && s.toList.all (fun c => c.isAlphanum || ['-','_','+','.'].contains c)

def readDocument (b : ByteArray) : Except String (ValueDecl × Value) := do
  let some text := String.fromUTF8? b | throw "expected a UTF-8 registry manifest"
  let lines := (text.splitOn "\n").toArray
  let mut rows := #[]
  let mut entries := #[]
  let mut seen : Std.HashSet (String × String) := {}
  for h : i in [:lines.size] do
    let raw := lines[i]
    let last := i+1 == lines.size
    if last && raw.isEmpty then break
    let cr := !last && raw.endsWith "\r"
    let s := if cr then (raw.dropEnd 1).toString else raw
    let e := strD (if last then "" else if cr then "\r\n" else "\n")
    if s.contains '\r' || s.contains '\x00' then throw "invalid manifest control character"
    if s.isEmpty then rows := rows.push (.con line 0 [e])
    else if s.startsWith "#" then rows := rows.push (.con line 1 [strD (s.drop 1).toString,e])
    else
      let [name,version,sha] := s.splitOn " " | throw "expected name, version and registry checksum"
      unless validName name && validVersion version do throw "invalid manifest name or version"
      if seen.contains (name,version) then throw s!"duplicate registry package {name} {version}"
      seen := seen.insert (name,version)
      let some digest := Persist.unhex sha | throw "expected a lowercase registry checksum"
      unless digest.length == 32 do throw "registry checksum must be 32 bytes"
      rows := rows.push (.con line 2 [strD name,strD version,bytesD ⟨digest.toArray⟩,e])
      entries := entries.push (packageValue name version sha)
  if entries.isEmpty then throw "empty registry manifest"
  return (⟨SourceSeq.ty (.adt line []),SourceSeq.pack rows⟩,.arr entries.toList)

def write (v : ValueDecl) : Option ByteArray := do
  let mut s := ""
  for row in ← SourceSeq.unpack v.val do
    match row with
    | .con _ 0 [.lit (.str e)] => s := s ++ e
    | .con _ 1 [.lit (.str msg),.lit (.str e)] => s := s ++ "#" ++ msg ++ e
    | .con _ 2 [.lit (.str name),.lit (.str version),.lit (.bytes digest),.lit (.str e)] =>
      guard (digest.size == 32)
      s := s ++ name ++ " " ++ version ++ " " ++ Persist.hexStr digest.data.toList ++ e
    | _ => none
  return s.toUTF8

/-- Independently identify the fixed-width hexadecimal column from the end
of the record and split the remaining label at its first space. -/
def reference (bytes : ByteArray) : Except String Value := do
  let some text := String.fromUTF8? bytes | throw "invalid manifest encoding"
  let mut values := #[]
  for s in text.crlfToLf.splitOn "\n" do
    if s.isEmpty || s.startsWith "#" then continue
    let (revHash,' ' :: label) := s.toList.reverse.splitAt 64 | throw "invalid checksum column"
    let (name,' ' :: version) := label.reverse.span (· != ' ') | throw "missing package version"
    unless revHash.all (fun c => Json.unhexC c |>.isSome) do throw "invalid hex digit in manifest"
    values := values.push (packageValue (String.ofList name) (String.ofList version) (String.ofList revHash.reverse))
  return .arr values.toList

private def stringField (fields : List (Key × Value)) (k : String) : Except String String := do
  let some (.str s) := Toml.findVal fields k | throw s!"missing or malformed package field {k}"
  return s

/-- A traced lock blob must be understood by both TOML frontends before it
can establish registry coverage. Each identity is consumed exactly once. -/
def compare (manifest : ByteArray) (lockPath : String) (lock : ByteArray) :
    Except String ((ObjId × SemObject) × Nat) := do
  let (source,decoded) ← TomlSource.readDocument lock
  unless TomlSource.write source == some lock do throw "lock source differs on replay"
  let some text := String.fromUTF8? lock | throw "invalid lock encoding"
  let independent ← Toml.decodeDocument text
  let some typed := Oracle.encode 260 decoded | throw "lock data exceeds nesting limit"
  unless Oracle.encode 260 independent == some typed do throw "lock decoders disagree"
  let .obj top := decoded | throw "expected a TOML lock table"
  let some (.num version) := Toml.findVal top "version" | throw "missing Cargo lock version"
  unless ["3","4"].contains version do throw "unsupported Cargo lock version"
  let some (.arr packages) := Toml.findVal top "package" | throw "missing Cargo lock package list"
  let mut expected : Std.HashMap (String × String) String := {}
  for package in packages do
    let .obj fields := package | throw "invalid Cargo lock package"
    let name ← stringField fields "name"
    let ver ← stringField fields "version"
    match Toml.findVal fields "source" with
    | none =>
      if (Toml.findVal fields "checksum").isSome then throw "unsourced package has a checksum"
    | some (.str src) =>
      unless src.startsWith "registry+" && src.length > 9 do
        if src.startsWith "git+" && (Toml.findVal fields "checksum").isNone then continue
        throw "unsupported Cargo lock source"
      if expected.contains (name,ver) then throw s!"ambiguous registry identity {name} {ver}"
      expected := expected.insert (name,ver) (← stringField fields "checksum")
    | _ => throw "invalid Cargo lock source"
  let .arr entries ← reference manifest | throw "expected package declarations"
  for entry in entries do
    let .obj fields := entry | throw "malformed manifest entry"
    let name ← stringField fields "name"
    let ver ← stringField fields "version"
    let hash ← stringField fields "sha256"
    unless expected[(name,ver)]? == some hash do throw s!"unmatched registry checksum for {name} {ver}"
    expected := expected.erase (name,ver)
  unless expected.isEmpty do throw s!"manifest omits {expected.size} registry packages"
  let evidence := SemObject.value ⟨.adt comparison [],.con comparison 0 [
    strD (Hash.sha256HexBA manifest),strD lockPath,strD (Hash.sha256HexBA lock),natD entries.length]⟩
  return (("data.registry.compared:" ++ (Hash.contentIdOfBA evidence).hex,evidence),entries.length)

end DataFormats.RegistryManifest
