import NynSyntax.Print
import NynSyntax.Codec
/-!
# The seed of the canonical nyn sources (WG-6480)

A seed is the context-mixing code (`Codec.lean`) of one byte stream, the token stream of the canonical sources:

```
stream  = record*
record  = "P" path "\n" (token "\n")* "\n"          canonical: a .nyn file as its tokens, no layout, no comments
        | "L" path "\n" (gap 0x00 token "\n")* gap 0x00 "\n"
                                                    lossless: the tokens, and before each token (and after the last)
                                                    the trivia of the original: empty when it is what the canonical
                                                    printer puts there, 0x02 when it is empty, else its bytes
        | "R" path "\n" length "\n" bytes "\n"      a file kept as bytes (the `nyn.package` files)
seed    = "NSD2" model(1 byte) flavor(1 byte) length(4 bytes, little endian) code
```

A canonical seed has no layout and no comments in the stream: the decoder prints the tokens with the canonical printer
(`Print.lean`), so the layout costs no bits (owner decision of 2026-12-07, `docs/VISION.md`, "Seeds").  A lossless seed
(the default) carries the original's trivia as the difference from that printing.
-/
namespace NynSyntax.Seed

open NynSyntax

def nl : UInt8 := 10

/-- Cost classes: 0 names, 1 structure, 2 literals, 3 the manifest (paths, lengths, raw files), 4 comments, 5 layout. -/
def classOfKind (k : Nat) : UInt8 :=
  if k == kIdent then 0
  else if k == kInteger || k == kFloat || k == kString || k == kRune then 2
  else 1

private def natText (n : Nat) : ByteArray := (toString n).toUTF8

/-- The separators the canonical printer puts before each token and after the last (`tokens.size + 1`). -/
def canonGaps (toks : Array ByteArray) : Array ByteArray := Id.run do
  let joined := toks.foldl (fun o t => (o.append t).push 32) ByteArray.empty
  let out := canon joined
  let mut gaps : Array ByteArray := #[]
  let mut cur := ByteArray.empty
  for t in lex out do
    if t.kind == kWs then cur := cur ++ t.text
    else
      gaps := gaps.push cur
      cur := ByteArray.empty
  return gaps.push cur

/-- The significant tokens of a file and the trivia before each and after the last. -/
def splitTrivia (b : ByteArray) : Array Tok × Array ByteArray := Id.run do
  let mut toks : Array Tok := #[]
  let mut gaps : Array ByteArray := #[]
  let mut cur := ByteArray.empty
  for t in lex b do
    if isTrivia t.kind then cur := cur ++ t.text
    else
      toks := toks.push t
      gaps := gaps.push cur
      cur := ByteArray.empty
  return (toks, gaps.push cur)

/-- File kinds of the stream: 0 canonical source, 1 lossless source, 2 raw bytes. -/
def buildStream (files : Array (String × ByteArray × Nat)) : Except String (ByteArray × ByteArray) := do
  let mut s := ByteArray.empty
  let mut c := ByteArray.empty
  for (path, bytes, fk) in files do
    let head := (if fk == 0 then "P" else if fk == 1 then "L" else "R").toUTF8 ++ path.toUTF8
    s := s ++ head |>.push nl
    c := c ++ ByteArray.mk (Array.replicate (head.size + 1) 3)
    if fk == 2 then
      let len := natText bytes.size
      s := (s ++ len |>.push nl) ++ bytes |>.push nl
      c := c ++ ByteArray.mk (Array.replicate (len.size + 1 + bytes.size + 1) 3)
    else
      let (toks, gaps) := splitTrivia bytes
      for t in toks do
        if t.text.data.contains nl then throw s!"{path}: a token holds a line break"
      let cg := canonGaps (toks.map (·.text))
      for i in [0:toks.size + 1] do
        if fk == 1 then
          let g := gaps.getD i ByteArray.empty
          if g.data.contains 0 || g.data == #[2] then throw s!"{path}: trivia holds a reserved byte"
          let code := if g == cg.getD i ByteArray.empty then ByteArray.empty else if g.isEmpty then ByteArray.mk #[2] else g
          s := s ++ code |>.push 0
          -- the comment bytes and the layout bytes of the code
          for t in lex code do
            c := c ++ ByteArray.mk (Array.replicate t.text.size (if t.kind == kWs then 5 else 4))
          if code.size == 1 && code[0]?.getD 0 == 2 then
            if h : c.size - 1 < c.size then c := c.set (c.size - 1) 5 h
          c := c.push 5
        if h : i < toks.size then
          let t := toks[i]
          s := s ++ t.text |>.push nl
          c := c ++ ByteArray.mk (Array.replicate (t.text.size + 1) (classOfKind t.kind))
      s := s.push nl
      c := c.push 3
  return (s, c)

private def findByte (b : ByteArray) (sep : UInt8) : Nat → Nat → Option Nat
  | 0, _ => none
  | f + 1, i => if i < b.size then (if (b[i]?.getD 0) == sep then some i else findByte b sep f (i + 1)) else none

private def splitAt (b : ByteArray) (i : Nat) (sep : UInt8) : Option (ByteArray × Nat) :=
  match findByte b sep (b.size - i) i with
  | some k => some (b.extract i k, k + 1)
  | none => none

/-- The files `(path, bytes)` of a stream: canonical sources are printed by the canonical printer, lossless ones are
the original bytes. -/
def parseStream (b : ByteArray) : Except String (Array (String × ByteArray)) := do
  let mut out : Array (String × ByteArray) := #[]
  let mut i := 0
  for _ in [0:b.size + 1] do
    if i < b.size then
      let some (head, i1) := splitAt b i nl | throw "truncated record"
      i := i1
      let tag := head[0]?.getD 0
      let path := (String.fromUTF8? (head.extract 1 head.size)).getD ""
      if tag == 'P'.toNat.toUInt8 then
        let mut toks : ByteArray := ByteArray.empty
        let mut fin := false
        for _ in [0:b.size + 1] do
          if !fin then
            let some (tk, i2) := splitAt b i nl | throw "truncated file"
            i := i2
            if tk.isEmpty then fin := true else toks := (toks ++ tk).push 32
        out := out.push (path, canon toks)
      else if tag == 'L'.toNat.toUInt8 then
        let mut toks : Array ByteArray := #[]
        let mut gaps : Array ByteArray := #[]
        let mut fin := false
        for _ in [0:b.size + 1] do
          if !fin then
            let some (g, i2) := splitAt b i 0 | throw "truncated trivia"
            let some (tk, i3) := splitAt b i2 nl | throw "truncated file"
            i := i3
            gaps := gaps.push g
            if tk.isEmpty then fin := true else toks := toks.push tk
        let cg := canonGaps toks
        let mut o := ByteArray.empty
        for k in [0:toks.size + 1] do
          let g := gaps.getD k ByteArray.empty
          o := o ++ (if g.isEmpty then cg.getD k ByteArray.empty else if g.data == #[2] then ByteArray.empty else g)
          if h : k < toks.size then o := o ++ toks[k]
        out := out.push (path, o)
      else if tag == 'R'.toNat.toUInt8 then
        let some (lenText, i2) := splitAt b i nl | throw "truncated length"
        let some len := (String.fromUTF8? lenText).bind String.toNat? | throw "bad length"
        out := out.push (path, b.extract i2 (i2 + len))
        i := i2 + len + 1
      else throw "unknown record"
  return out

def magic : ByteArray := "NSD2".toUTF8

def pack (model flavor : UInt8) (n : Nat) (code : ByteArray) : ByteArray :=
  let h := (magic.push model).push flavor
  let h := h.push (n &&& 255).toUInt8 |>.push ((n >>> 8) &&& 255).toUInt8 |>.push ((n >>> 16) &&& 255).toUInt8
    |>.push ((n >>> 24) &&& 255).toUInt8
  h ++ code

/-- Model, flavor (0 lossless, 1 canonical), stream length and code. -/
def unpack (b : ByteArray) : Except String (UInt8 × UInt8 × Nat × ByteArray) := do
  if b.size < 10 || b.extract 0 4 != magic then throw "not a seed"
  let n := (b[6]?.getD 0).toNat ||| ((b[7]?.getD 0).toNat <<< 8) ||| ((b[8]?.getD 0).toNat <<< 16) ||| ((b[9]?.getD 0).toNat <<< 24)
  return (b[4]?.getD 0, b[5]?.getD 0, n, b.extract 10 b.size)

end NynSyntax.Seed
