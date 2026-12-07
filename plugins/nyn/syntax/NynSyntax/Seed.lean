import NynSyntax.Print
import NynSyntax.Codec
/-!
# The seed of the canonical nyn sources (WG-6480)

A seed is the context-mixing code (`Codec.lean`) of one byte stream, the token stream of the canonical sources:

```
stream  = record*
record  = "P" path "\n" (token "\n")* "\n"          a .nyn file: its tokens, no layout
        | "R" path "\n" length "\n" bytes "\n"      a file kept as bytes (the `nyn.package` files)
seed    = "NSD1" model(1 byte) length(4 bytes, little endian) code
```

Layout is not in the stream: the decoder prints the tokens with the canonical printer (`Print.lean`), so the layout
costs no bits.  Comments are not in the stream either (owner decision of 2026-12-07, `docs/VISION.md`, "Seeds").
-/
namespace NynSyntax.Seed

open NynSyntax

def nl : UInt8 := 10

/-- Cost classes: 0 names, 1 structure, 2 literals, 3 the manifest (paths, lengths, raw files). -/
def classOfKind (k : Nat) : UInt8 :=
  if k == kIdent then 0
  else if k == kInteger || k == kFloat || k == kString || k == kRune then 2
  else 1

private def natText (n : Nat) : ByteArray := (toString n).toUTF8

/-- The stream of the canonical files `(path, bytes, isSource)` and the class of every stream byte. -/
def buildStream (files : Array (String × ByteArray × Bool)) : Except String (ByteArray × ByteArray) := do
  let mut s := ByteArray.empty
  let mut c := ByteArray.empty
  for (path, bytes, isSrc) in files do
    let head := (if isSrc then "P" else "R").toUTF8 ++ path.toUTF8
    s := s ++ head |>.push nl
    c := c ++ ByteArray.mk (Array.replicate (head.size + 1) 3)
    if isSrc then
      for t in lex bytes do
        if t.kind == kLineComment || t.kind == kBlockComment then throw s!"{path}: the canonical text has a comment"
        if t.kind != kWs then
          if t.text.data.contains nl then throw s!"{path}: a token holds a line break"
          s := s ++ t.text |>.push nl
          c := c ++ ByteArray.mk (Array.replicate (t.text.size + 1) (classOfKind t.kind))
      s := s.push nl
      c := c.push 3
    else
      let len := natText bytes.size
      s := (s ++ len |>.push nl) ++ bytes |>.push nl
      c := c ++ ByteArray.mk (Array.replicate (len.size + 1 + bytes.size + 1) 3)
  return (s, c)

private def splitLine (b : ByteArray) (i : Nat) : Option (ByteArray × Nat) :=
  match (List.range (b.size - i)).find? (fun k => b[i + k]? == some nl) with
  | some k => some (b.extract i (i + k), i + k + 1)
  | none => none

/-- The files `(path, canonical bytes)` of a stream: sources are printed by the canonical printer. -/
def parseStream (b : ByteArray) : Except String (Array (String × ByteArray)) := do
  let mut out : Array (String × ByteArray) := #[]
  let mut i := 0
  for _ in [0:b.size + 1] do
    if i < b.size then
      let some (head, i1) := splitLine b i | throw "truncated record"
      i := i1
      let tag := head[0]?.getD 0
      let path := (String.fromUTF8? (head.extract 1 head.size)).getD ""
      if tag == 'P'.toNat.toUInt8 then
        let mut toks : ByteArray := ByteArray.empty
        let mut fin := false
        for _ in [0:b.size + 1] do
          if !fin then
            let some (tk, i2) := splitLine b i | throw "truncated file"
            i := i2
            if tk.isEmpty then fin := true else toks := (toks ++ tk).push 32
        out := out.push (path, canon toks)
      else if tag == 'R'.toNat.toUInt8 then
        let some (lenText, i2) := splitLine b i | throw "truncated length"
        let some len := (String.fromUTF8? lenText).bind String.toNat? | throw "bad length"
        out := out.push (path, b.extract i2 (i2 + len))
        i := i2 + len + 1
      else throw "unknown record"
  return out

def magic : ByteArray := "NSD1".toUTF8

def pack (model : UInt8) (n : Nat) (code : ByteArray) : ByteArray :=
  let h := magic.push model
  let h := h.push (n &&& 255).toUInt8 |>.push ((n >>> 8) &&& 255).toUInt8 |>.push ((n >>> 16) &&& 255).toUInt8
    |>.push ((n >>> 24) &&& 255).toUInt8
  h ++ code

def unpack (b : ByteArray) : Except String (UInt8 × Nat × ByteArray) := do
  if b.size < 9 || b.extract 0 4 != magic then throw "not a seed"
  let n := (b[5]!).toNat ||| ((b[6]!).toNat <<< 8) ||| ((b[7]!).toNat <<< 16) ||| ((b[8]!).toNat <<< 24)
  return (b[4]!, n, b.extract 9 b.size)

end NynSyntax.Seed
