import DataFormats.Json
import Noema.Layer1.SourceSeq
import Std.Data.HashSet

/-! Ordered numeric configuration. Decimal values preserve scale, including
the sign of zero. Application-specific settings and their effects remain
outside the interpretation of this data language. -/
namespace DataFormats.Assignments
open Noema Noema.Layer1

private def row := "data.assignments.Line"
private def decimal := "data.assignments.Decimal"

def types : List (ObjId × SemObject) :=
  [(decimal,.type ⟨0,[⟨"Decimal",[.bool,.int,.int]⟩]⟩),
   (row,.type ⟨0,[⟨"Trivia",[.str,.bool,.str,.str]⟩,
     ⟨"Setting",[.str,.str,.str,.str,.adt decimal [],.str,.bool,.str,.str]⟩]⟩)]

private def ws (c : Char) := c == ' ' || c == '\t'
private def ident (c : Char) := c.isAlphanum || c == '_'

private def readDecimal (raw : String) : Except String DataVal := do
  let negative := raw.startsWith "-"
  let body := if negative then (raw.drop 1).toString else raw
  let (whole,frac) ← match body.splitOn "." with
    | [w] => pure (w,"")
    | [w,f] => do
      if f.isEmpty then throw "expected fractional digits"
      pure (w,f)
    | _ => throw "invalid decimal setting"
  if whole.isEmpty || (whole.length > 1 && whole.startsWith "0") ||
      whole.length + frac.length > 128 then throw "invalid or oversized decimal setting"
  let some coeff := (whole ++ frac).toNat? | throw "expected decimal digits"
  return .con decimal 0 [.lit (.bool negative),natD coeff,natD frac.length]

private def printDecimal (d : DataVal) : Option String := do
  let .con _ 0 [.lit (.bool neg),.lit (.int (.ofNat coeff)),.lit (.int (.ofNat scale))] := d | none
  guard (scale < 128)
  let digits := toString coeff
  let padded := String.ofList (List.replicate (scale+1-digits.length) '0') ++ digits
  let n := padded.length - scale
  let s := if scale == 0 then padded else (padded.take n).toString ++ "." ++ (padded.drop n).toString
  return if neg then "-" ++ s else s

def readDocument (bytes : ByteArray) : Except String (ValueDecl × Value) := do
  let some s := String.fromUTF8? bytes | throw "invalid numeric settings encoding"
  let lines := (s.splitOn "\n").toArray
  let mut rows := #[]
  let mut pairs := #[]
  let mut seen : Std.HashSet String := {}
  for h : i in [:lines.size] do
    let raw := lines[i]
    let last := i+1 == lines.size
    if last && raw.isEmpty then break
    let cr := !last && raw.endsWith "\r"
    let e := strD (if last then "" else if cr then "\r\n" else "\n")
    let line := if cr then (raw.dropEnd 1).toString else raw
    if line.contains '\r' || line.contains '\x00' then throw "invalid settings control character"
    let (content,comment) := line.toList.span (· != '#')
    let marked := DataVal.lit (.bool (!comment.isEmpty))
    let msg := strD (String.ofList (comment.drop 1))
    let (indent,rest) := content.span ws
    let w := strD (String.ofList indent)
    if rest.isEmpty then rows := rows.push (.con row 0 [w,marked,msg,e])
    else
      let (name,tail) := rest.span ident
      let k := String.ofList name
      unless name.head?.any (fun c => !c.isDigit) do throw s!"invalid assignment name on line {i+1}"
      if seen.contains k then throw s!"duplicate assignment {k}"
      seen := seen.insert k
      let (before,'=' :: rhs) := tail.span ws | throw s!"missing assignment delimiter on line {i+1}"
      let (after,number) := rhs.span ws
      let (digits,gap) := number.span (!ws ·)
      unless gap.all ws do throw "unexpected trailing settings tokens"
      let rawNumber := String.ofList digits
      let d ← readDecimal rawNumber
      rows := rows.push (.con row 1 [w,strD k,strD (String.ofList before),strD (String.ofList after),
        d,strD (String.ofList gap),marked,msg,e])
      pairs := pairs.push (Key.str k,Value.num rawNumber)
  if pairs.isEmpty then throw "no numeric assignments"
  return (⟨SourceSeq.ty (.adt row []),SourceSeq.pack rows⟩,.obj pairs.toList)

def write (v : ValueDecl) : Option ByteArray := do
  let mut s := ""
  for d in ← SourceSeq.unpack v.val do
    match d with
    | .con _ 0 [.lit (.str ws),.lit (.bool mark),.lit (.str msg),.lit (.str e)] =>
      s := s ++ ws ++ (if mark then "#" ++ msg else "") ++ e
    | .con _ 1 [.lit (.str ws),.lit (.str k),.lit (.str l),.lit (.str r),n,.lit (.str gap),
        .lit (.bool mark),.lit (.str msg),.lit (.str e)] =>
      s := s ++ ws ++ k ++ l ++ "=" ++ r ++ (← printDecimal n) ++ gap ++ (if mark then "#" ++ msg else "") ++ e
    | _ => none
  return s.toUTF8

/-- Independently frame assignments by separators and validate their numeric
values with the JSON decimal grammar. No coefficient or scale parser is shared. -/
def reference (b : ByteArray) : Except String Value := do
  let some s := String.fromUTF8? b | throw "invalid settings encoding"
  let mut pairs := #[]
  for line in s.crlfToLf.splitOn "\n" do
    let code := ((line.splitOn "#").headD "").trimAscii.toString
    if code.isEmpty then continue
    let [l,r] := code.splitOn "=" | throw "invalid settings assignment"
    let key := l.trimAscii.toString
    let val := r.trimAscii.toString
    if key.isEmpty || val.contains 'e' || val.contains 'E' || !Json.isJsonNumber val.toList then
      throw "expected a decimal assignment"
    pairs := pairs.push (Key.str key,Value.num val)
  return .obj pairs.toList

end DataFormats.Assignments
