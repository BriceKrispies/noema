import DataFormats.Json
import Noema.Layer1.SourceSeq
import Noema.Persist.Hex

/-! SHA-256 declarations and ordered sha256sum manifests. File names are
labels, never paths to open. A digest declaration alone supplies no evidence
about the existence or content of the named input. -/
namespace DataFormats.Checksum
open Noema Noema.Layer1

private def row := "data.sha256.Row"

def types : List (ObjId × SemObject) :=
  [(row,.type ⟨0,[⟨"Digest",[.bytes,.bool,.str]⟩,⟨"File",[.bytes,.bool,.bool,.str,.str]⟩]⟩)]

private def item (digest : String) (file : Option (Bool × String)) : Value :=
  .obj [(.str "sha256",.str digest),
    (.str "file",match file with | none => .null | some (_,s) => .str s),
    (.str "mode",match file with | none => .null | some (b,_) => .str (if b then "binary" else "text"))]

def readDocument (bytes : ByteArray) : Except String (ValueDecl × Value) := do
  let some text := String.fromUTF8? bytes | throw "expected a UTF-8 SHA-256 manifest"
  let lines := (text.splitOn "\n").toArray
  let mut rows := #[]
  let mut items := #[]
  let mut labels : Std.HashSet String := {}
  let mut bare := false
  for h : i in [:lines.size] do
    let raw := lines[i]
    let last := i+1 == lines.size
    if last && raw.isEmpty then break
    if bare then throw "a bare SHA-256 digest must be the only declaration"
    let cr := !last && raw.endsWith "\r"
    let line := if cr then (raw.dropEnd 1).toString else raw
    let eol := strD (if last then "" else if cr then "\r\n" else "\n")
    let spelling := (line.take 64).toString
    let digest := spelling.toLower
    let some bs := Persist.unhex digest | throw "invalid SHA-256 hexadecimal digits"
    unless bs.length == 32 do throw "expected a 32-byte SHA-256 digest"
    let upper := spelling != digest
    if upper && spelling != digest.toUpper then throw "mixed-case SHA-256 spelling is unsupported"
    let bd := bytesD ⟨bs.toArray⟩
    let ud := DataVal.lit (.bool upper)
    match (line.drop 64).toString.toList with
    | [] =>
      unless i == 0 do throw "missing file name in SHA-256 manifest"
      bare := true
      rows := rows.push (.con row 0 [bd,ud,eol])
      items := items.push (item digest none)
    | ' ' :: mode :: rest =>
      unless mode == ' ' || mode == '*' do throw "unknown SHA-256 mode"
      let name := String.ofList rest
      if name.isEmpty || name.contains '\x00' || name.contains '\r' || name.contains '\\' then
        throw "empty or escaped SHA-256 file name"
      if labels.contains name then throw "duplicate SHA-256 file name"
      labels := labels.insert name
      let binary := mode == '*'
      rows := rows.push (.con row 1 [bd,ud,.lit (.bool binary),strD name,eol])
      items := items.push (item digest (some (binary,name)))
    | _ => throw "expected a sha256sum separator"
  if rows.isEmpty then throw "empty SHA-256 declaration"
  return (⟨SourceSeq.ty (.adt row []),SourceSeq.pack rows⟩,.arr items.toList)

private def digestText (b : ByteArray) (upper : Bool) : Option String := do
  guard (b.size == 32)
  let s := Persist.hexStr b.data.toList
  return if upper then s.toUpper else s

def write (source : ValueDecl) : Option ByteArray := do
  let mut s := ""
  for r in ← SourceSeq.unpack source.val do
    match r with
    | .con _ 0 [.lit (.bytes b),.lit (.bool upper),.lit (.str eol)] =>
      s := s ++ (← digestText b upper) ++ eol
    | .con _ 1 [.lit (.bytes b),.lit (.bool upper),.lit (.bool binary),.lit (.str name),.lit (.str eol)] =>
      s := s ++ (← digestText b upper) ++ (if binary then " *" else "  ") ++ name ++ eol
    | _ => none
  return s.toUTF8

/-- Independent byte framing and a base-16 integer decoder, including
leading zero nibbles. No use of the source reader's byte-pair codec. -/
def reference (bytes : ByteArray) : Except String Value := do
  let mut start := 0
  let mut items := #[]
  for i in [:bytes.size+1] do
    if bytes[i]?.isSome && bytes[i]? != some 10 then continue
    if start == bytes.size then break
    let stop := if i > start && bytes[i-1]? == some 13 then i-1 else i
    if stop < start+64 then throw "truncated SHA-256 record"
    let mut n := 0
    for c in (bytes.extract start (start+64)).data do
      let some d := Json.unhexC (Char.ofNat c.toNat).toLower | throw "invalid SHA-256 digit"
      n := n*16+d
    let digits := Nat.toDigits 16 n
    let hash := String.ofList (List.replicate (64-digits.length) '0' ++ digits)
    let label ← if stop == start+64 then pure none else do
      unless bytes[start+64]? == some 32 && stop > start+66 do throw "missing SHA-256 mode or name"
      let some mode := bytes[start+65]? | throw "missing SHA-256 mode"
      unless mode == 32 || mode == 42 do throw "invalid SHA-256 mode"
      let some name := String.fromUTF8? (bytes.extract (start+66) stop) | throw "invalid file label"
      pure (some (mode == 42,name))
    items := items.push (item hash label)
    start := i+1
  return .arr items.toList

end DataFormats.Checksum
