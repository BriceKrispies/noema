import Noema.Graph.Hash
/-!
# zlib inflate, pure (WG-6554)

RFC 1950 (zlib wrapper, Adler-32) over RFC 1951 (deflate): stored, fixed-Huffman and dynamic-Huffman blocks.
Git compresses every loose object and every pack entry with zlib, so reading a git repository starts here.

The decoder is the canonical-code decoder of RFC 1951 section 3.2.2 (count of codes per length, symbols in
code order), reading the Huffman code one bit at a time from the least significant end of a bit buffer, as the
format specifies.  It is *bounded*: the caller states the exact size the stream must inflate to (a git object's
header, a pack entry's header), and a stream that would inflate to more, or ends with fewer, is refused.  Every
failure is a named `Except String`; nothing panics and nothing is approximated.

The audit class is the one of `Noema.Hash.sha256`: a transcription of the standard whose correctness is
checked by test vectors at compile time (`#guard`, below) and, against real deflate streams, by the
repository-reading check against git (`scripts/gitcheck.sh`).  Whatever inflate returns is further checked by
the caller against the object's SHA-1 name, so a decoder fault cannot yield an accepted wrong object.
-/
namespace Noema.Git.Inflate

/-- The bit reader: `pos` is the next unread input byte, `buf` holds `cnt` unread bits (least significant
first). -/
structure Bits where
  pos : Nat
  buf : Nat
  cnt : Nat

/-- Load input bytes until `want` bits are buffered or the input ends (`fuel` bounds the loop). -/
def fill (data : ByteArray) (want : Nat) : Nat → Bits → Bits
  | 0, b => b
  | f + 1, b =>
    if want ≤ b.cnt then b
    else if h : b.pos < data.size then
      fill data want f ⟨b.pos + 1, b.buf ||| ((data[b.pos]'h).toNat <<< b.cnt), b.cnt + 8⟩
    else b

/-- Read `n` bits as a number (least significant bit first), or `none` at the end of the input. -/
def readBits (data : ByteArray) (n : Nat) (b : Bits) : Option (Nat × Bits) :=
  let b := fill data n (n / 8 + 2) b
  if b.cnt < n then none
  else some (b.buf % 2 ^ n, ⟨b.pos, b.buf >>> n, b.cnt - n⟩)

/-- A canonical Huffman code: how many codes have each length 0..15, and the symbols ordered by code. -/
structure Huff where
  count : Array Nat
  symbol : Array Nat

/-- Build the code from the symbols' code lengths.  An over-subscribed set is refused; an incomplete set is
accepted only when every code is a single bit at most (a lone distance code, RFC 1951 section 3.2.7). -/
def Huff.build (lengths : Array Nat) : Except String Huff :=
  let count := Id.run do
    let mut c : Array Nat := Array.replicate 16 0
    for l in lengths do
      c := c.modify (l % 16) (· + 1)
    return c
  -- `left` is twice the number of unused codes after each length; negative means over-subscribed
  let leftAt : Except String Int := Id.run do
    let mut left : Int := 1
    for len in [1:16] do
      left := left * 2 - (count[len]?.getD 0 : Nat)
      if left < 0 then return .error "inflate: over-subscribed Huffman code"
    return .ok left
  match leftAt with
  | .error e => .error e
  | .ok left =>
    if left > 0 && lengths.size != (count[0]?.getD 0) + (count[1]?.getD 0) then
      .error "inflate: incomplete Huffman code"
    else
      -- offsets of each length's first symbol in the ordered symbol table
      let offs := Id.run do
        let mut o : Array Nat := Array.replicate 16 0
        for len in [1:15] do
          o := o.setIfInBounds (len + 1) ((o[len]?.getD 0) + (count[len]?.getD 0))
        return o
      let symbol := Id.run do
        let mut s : Array Nat := Array.replicate lengths.size 0
        let mut o := offs
        for sym in [0:lengths.size] do
          let l := (lengths[sym]?.getD 0) % 16
          if l != 0 then
            s := s.setIfInBounds (o[l]?.getD 0) sym
            o := o.modify l (· + 1)
        return s
      .ok ⟨count, symbol⟩

/-- Decode one symbol from the buffered bits: the canonical decoding loop, one code length per step. -/
def decodeLoop (h : Huff) (buf cnt : Nat) : Nat → Nat → Nat → Nat → Nat → Option (Nat × Nat)
  | 0, _, _, _, _ => none
  | f + 1, len, code, first, index =>
    if len > cnt || len > 15 then none
    else
      let code := code ||| ((buf >>> (len - 1)) % 2)
      let count := h.count[len]?.getD 0
      if code < first + count then
        match h.symbol[index + (code - first)]? with
        | some s => some (s, len)
        | none => none
      else decodeLoop h buf cnt f (len + 1) (code <<< 1) ((first + count) <<< 1) (index + count)

/-- The next symbol of the stream, with the bit reader advanced past its code. -/
def decodeSym (data : ByteArray) (h : Huff) (b : Bits) : Option (Nat × Bits) :=
  let b := fill data 15 3 b
  match decodeLoop h b.buf b.cnt 16 1 0 0 0 with
  | some (s, len) => some (s, ⟨b.pos, b.buf >>> len, b.cnt - len⟩)
  | none => none

def lenBase : Array Nat :=
  #[3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
def lenExtra : Array Nat :=
  #[0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
def distBase : Array Nat :=
  #[1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073,
    4097, 6145, 8193, 12289, 16385, 24577]
def distExtra : Array Nat :=
  #[0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]

/-- The fixed literal/length and distance codes of RFC 1951 section 3.2.6. -/
def fixedLit : Except String Huff :=
  Huff.build ((Array.replicate 144 8) ++ (Array.replicate 112 9) ++ (Array.replicate 24 7) ++ (Array.replicate 8 8))
/-- Symbols 30 and 31 are part of the fixed code but never valid (`codedBlock` refuses them). -/
def fixedDist : Except String Huff := Huff.build (Array.replicate 32 5)

/-- Append a match: `len` bytes copied from `dist` bytes back (the regions may overlap). -/
def copyMatch (out : ByteArray) (dist len : Nat) : Option ByteArray :=
  if dist == 0 || dist > out.size then none
  else some (Id.run do
    let mut o := out
    for _ in [0:len] do
      let i := o.size - dist
      o := o.push (if h : i < o.size then o[i]'h else 0)
    return o)

/-- Decode the symbols of one Huffman-coded block until its end-of-block symbol.  `limit` is the exact size
the whole stream must inflate to; going past it is refused. -/
def codedBlock (data : ByteArray) (lit dist : Huff) (limit : Nat) :
    Nat → Bits → ByteArray → Except String (Bits × ByteArray)
  | 0, _, _ => .error "inflate: stream does not end"
  | f + 1, b, out =>
    match decodeSym data lit b with
    | none => .error "inflate: invalid or truncated literal/length code"
    | some (sym, b) =>
      if sym < 256 then
        if out.size ≥ limit then .error "inflate: output exceeds the declared size"
        else codedBlock data lit dist limit f b (out.push sym.toUInt8)
      else if sym == 256 then .ok (b, out)
      else
        let li := sym - 257
        match lenBase[li]?, lenExtra[li]? with
        | some lb, some le =>
          match readBits data le b with
          | none => .error "inflate: truncated length extra bits"
          | some (ex, b) =>
            let len := lb + ex
            match decodeSym data dist b with
            | none => .error "inflate: invalid or truncated distance code"
            | some (ds, b) =>
              match distBase[ds]?, distExtra[ds]? with
              | some db, some de =>
                match readBits data de b with
                | none => .error "inflate: truncated distance extra bits"
                | some (dx, b) =>
                  if out.size + len > limit then .error "inflate: output exceeds the declared size"
                  else match copyMatch out (db + dx) len with
                    | none => .error "inflate: match distance reaches before the start of the output"
                    | some out => codedBlock data lit dist limit f b out
              | _, _ => .error "inflate: invalid distance symbol"
        | _, _ => .error "inflate: invalid length symbol"

/-- The order in which the code-length code's lengths are stored (RFC 1951 section 3.2.7). -/
def clOrder : Array Nat := #[16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

/-- Read `n` code lengths with the code-length code (symbols 0..15 literal, 16 repeat previous, 17/18 zeros). -/
def readLengths (data : ByteArray) (cl : Huff) (n : Nat) :
    Nat → Bits → Array Nat → Except String (Bits × Array Nat)
  | 0, _, _ => .error "inflate: code lengths do not end"
  | f + 1, b, acc =>
    if acc.size ≥ n then
      if acc.size == n then .ok (b, acc) else .error "inflate: code length repeat overruns the table"
    else
      match decodeSym data cl b with
      | none => .error "inflate: invalid code length code"
      | some (sym, b) =>
        if sym < 16 then readLengths data cl n f b (acc.push sym)
        else
          let rep : Except String (Nat × Nat × Bits) :=
            if sym == 16 then
              match acc.back?, readBits data 2 b with
              | some prev, some (x, b) => .ok (prev, 3 + x, b)
              | none, _ => .error "inflate: repeat with no previous length"
              | _, none => .error "inflate: truncated repeat count"
            else if sym == 17 then
              match readBits data 3 b with
              | some (x, b) => .ok (0, 3 + x, b)
              | none => .error "inflate: truncated repeat count"
            else
              match readBits data 7 b with
              | some (x, b) => .ok (0, 11 + x, b)
              | none => .error "inflate: truncated repeat count"
          match rep with
          | .error e => .error e
          | .ok (v, k, b) => readLengths data cl n f b (acc ++ Array.replicate k v)

/-- Read the code-length code's lengths (`hclen` of them, 3 bits each, in `clOrder`). -/
def readClLengths (data : ByteArray) (hclen : Nat) (b : Bits) : Except String (Bits × Array Nat) :=
  let r := Id.run do
    let mut b := b
    let mut ls : Array Nat := Array.replicate 19 0
    for i in [0:hclen] do
      match readBits data 3 b with
      | none => return Except.error "inflate: truncated dynamic block header"
      | some (v, b') =>
        b := b'
        ls := ls.setIfInBounds (clOrder[i]?.getD 0) v
    return Except.ok (b, ls)
  r

/-- The literal/length and distance codes of a dynamic block (RFC 1951 section 3.2.7). -/
def dynamicCodes (data : ByteArray) (b : Bits) : Except String (Bits × Huff × Huff) :=
  match readBits data 5 b with
  | none => .error "inflate: truncated dynamic block header"
  | some (hlit, b) =>
  match readBits data 5 b with
  | none => .error "inflate: truncated dynamic block header"
  | some (hdist, b) =>
  match readBits data 4 b with
  | none => .error "inflate: truncated dynamic block header"
  | some (hclen, b) =>
    let nlen := hlit + 257
    let ndist := hdist + 1
    if nlen > 286 || ndist > 30 then .error "inflate: too many length or distance codes"
    else
    match readClLengths data (hclen + 4) b with
    | .error e => .error e
    | .ok (b, cls) =>
    match Huff.build cls with
    | .error e => .error e
    | .ok cl =>
    match readLengths data cl (nlen + ndist) (nlen + ndist + 1) b #[] with
    | .error e => .error e
    | .ok (b, ls) =>
      if (ls[256]?.getD 0) == 0 then .error "inflate: no end-of-block code"
      else
      match Huff.build (ls.extract 0 nlen), Huff.build (ls.extract nlen (nlen + ndist)) with
      | .ok lit, .ok dist => .ok (b, lit, dist)
      | .error e, _ => .error e
      | _, .error e => .error e

/-- A stored block: skip to the byte boundary, read `LEN` and its complement, copy `LEN` bytes. -/
def storedBlock (data : ByteArray) (limit : Nat) (b : Bits) (out : ByteArray) : Except String (Bits × ByteArray) :=
  -- whole bytes may be buffered beyond the partial one being read (`decodeSym` looks ahead); they are
  -- unread input, so the byte boundary is `pos` minus the buffered whole bytes
  let p := b.pos - b.cnt / 8
  if p + 4 > data.size then .error "inflate: truncated stored block header"
  else
    let len := (data[p]?.getD 0).toNat + 256 * (data[p + 1]?.getD 0).toNat
    let nlen := (data[p + 2]?.getD 0).toNat + 256 * (data[p + 3]?.getD 0).toNat
    if len + nlen != 65535 then .error "inflate: stored block length check fails"
    else if p + 4 + len > data.size then .error "inflate: truncated stored block"
    else if out.size + len > limit then .error "inflate: output exceeds the declared size"
    else .ok (⟨p + 4 + len, 0, 0⟩, out ++ data.extract (p + 4) (p + 4 + len))

/-- All blocks of a deflate stream, up to and including the final one. -/
def blocks (data : ByteArray) (limit : Nat) : Nat → Bits → ByteArray → Except String (Bits × ByteArray)
  | 0, _, _ => .error "inflate: stream does not end"
  | f + 1, b, out =>
    match readBits data 3 b with
    | none => .error "inflate: truncated block header"
    | some (hdr, b) =>
      let final := hdr % 2 == 1
      let step : Except String (Bits × ByteArray) :=
        match hdr / 2 with
        | 0 => storedBlock data limit b out
        | 1 =>
          match fixedLit, fixedDist with
          | .ok lit, .ok dist => codedBlock data lit dist limit (8 * data.size + 8) b out
          | .error e, _ => .error e
          | _, .error e => .error e
        | 2 =>
          match dynamicCodes data b with
          | .error e => .error e
          | .ok (b, lit, dist) => codedBlock data lit dist limit (8 * data.size + 8) b out
        | _ => .error "inflate: reserved block type"
      match step with
      | .error e => .error e
      | .ok (b, out) => if final then .ok (b, out) else blocks data limit f b out

/-- Adler-32 of a byte string (RFC 1950 section 8.2). -/
def adler32 (data : ByteArray) : Nat := Id.run do
  let mut a := 1
  let mut b := 0
  for x in data do
    a := (a + x.toNat) % 65521
    b := (b + a) % 65521
  return b * 65536 + a

/-- Inflate the raw deflate stream starting at byte `start`; it may not produce more than `limit` bytes.
Returns the bytes and the position after the stream's last byte. -/
def inflateRaw (data : ByteArray) (start limit : Nat) : Except String (ByteArray × Nat) :=
  match blocks data limit (data.size * 8 + 8) ⟨start, 0, 0⟩ ByteArray.empty with
  | .error e => .error e
  | .ok (b, out) => .ok (out, b.pos - b.cnt / 8)

/-- Inflate the zlib stream starting at byte `start` (at most `limit` bytes of output), check its
Adler-32, and return the bytes with the position after the stream. -/
def zlibUpTo (data : ByteArray) (start limit : Nat) : Except String (ByteArray × Nat) :=
  if start + 2 > data.size then .error "zlib: truncated header"
  else
    let cmf := (data[start]?.getD 0).toNat
    let flg := (data[start + 1]?.getD 0).toNat
    if cmf % 16 != 8 then .error "zlib: compression method is not deflate"
    else if cmf / 16 > 7 then .error "zlib: window size too large"
    else if (cmf * 256 + flg) % 31 != 0 then .error "zlib: header check fails"
    else if (flg / 32) % 2 == 1 then .error "zlib: preset dictionary not supported"
    else
      match inflateRaw data (start + 2) limit with
      | .error e => .error e
      | .ok (out, p) =>
        if p + 4 > data.size then .error "zlib: truncated Adler-32 trailer"
        else
          let want := (data[p]?.getD 0).toNat * 16777216 + (data[p + 1]?.getD 0).toNat * 65536
            + (data[p + 2]?.getD 0).toNat * 256 + (data[p + 3]?.getD 0).toNat
          if adler32 out != want then .error "zlib: Adler-32 mismatch"
          else .ok (out, p + 4)

/-- Inflate the zlib stream starting at byte `start`, which must produce exactly `size` bytes. -/
def zlib (data : ByteArray) (start size : Nat) : Except String (ByteArray × Nat) :=
  match zlibUpTo data start size with
  | .error e => .error e
  | .ok (out, p) =>
    if out.size != size then .error s!"inflate: produced {out.size} bytes, expected {size}" else .ok (out, p)

/-- The most bytes a deflate stream of `n` input bytes can produce (a block of `n` bits is at least one
symbol of length 1..258 per bit, so 258 bytes per 1 bit at most; zlib's own bound is 1032 per byte). -/
def maxExpansion (n : Nat) : Nat := 258 * 8 * n + 258

/-! ### Test vectors (checked at compile time)

Streams produced by the reference zlib (`scripts/gitcheck/gen-inflate-vectors.mjs`): a fixed-Huffman block, a
dynamic-Huffman block, a stored block, overlapping matches, a stream of several blocks with empty stored blocks
between them; and corrupted variants that must be refused.  Real deflate streams from git repositories are
checked against git by `scripts/gitcheck.sh`. -/

/-- The bytes of a hexadecimal string (test vectors only). -/
def unhex (s : String) : ByteArray := Id.run do
  let digit (c : Char) : Nat := if c.toNat ≥ 97 then c.toNat - 87 else c.toNat - 48
  let cs := s.toList.toArray
  let mut out := ByteArray.empty
  for i in [0:cs.size / 2] do
    out := out.push (UInt8.ofNat (16 * digit (cs[2 * i]?.getD '0') + digit (cs[2 * i + 1]?.getD '0')))
  return out

def testText (n : Nat) : String :=
  String.join ((List.range n).map fun i => s!"line {i} of {i * i % 97}\n")

def inflatesTo (z : String) (expect : ByteArray) : Bool :=
  match zlib (unhex z) 0 expect.size with
  | .ok (out, p) => out == expect && p == (unhex z).size
  | .error _ => false

def refused (z : ByteArray) (size : Nat) : Bool :=
  match zlib z 0 size with | .ok _ => false | .error _ => true

#guard inflatesTo "789c030000000001" ByteArray.empty
#guard inflatesTo "789ccb48cdc9c957c84027b90070be08bb" "hello hello hello hello\n".toUTF8
#guard inflatesTo "7801010300fcff616263024d0127" "abc".toUTF8
#guard inflatesTo "789c4b4c1c05a360140c7790340a880600a4e0edd0"
  (String.ofList (List.replicate 1000 'a' ++ List.replicate 300 'b')).toUTF8
#guard inflatesTo "789c4dd2490a03310c04c07b5e314f186d5e1e94402024ffbf05b75aa09b1a2f2a79e6f3fe3eaffbfabdaefbf139b59c5ab2d6537bd676ea9db563cfc81027686418271857268ef3cc3a61f0b27dc26217417b63407fe53e49c16482612a131415a0b0ba118c516b706c0a0510ab76904cceae9008cf2928c19d0acae6680a8a93a9a0ec7a3558bccec1b26b272c51fd60590ca00c320d14e5e406cae24e0325eac380a2441b288b8f6ea00cc22cbf4e7500456a2d291ccfd2c2e4b038bb3b2cc67e0e8bd41a2c752c5f85efe0a02c36775066fd4fa0cc5a0365d6b9dd53dc7d6748bf25b47708ebddc31b2ca29b63f47962f65963f57788cd37fa03f384db56"
  (testText 60).toUTF8
#guard inflatesTo "789c3490c10d03310804ff57854b38b0c1a6a0448a744afaff452ccb6f4706efd8cfe7fb1af7f8bdc77d3d9925b354d6ccabf2cc1c951766bcc012d40a3c61f264639d3b27c17959241cb608ea2701fdca3929834d82c356122c1a6031fb4668789fc123682810995d0793cdb72b4c847b0a15e3a44225f83485caa2a64225fad7e0b27a0f2ed19370b1ee83cb2140c5edfa030000ffff34d1410ec3300844d17d4e912304b01dfb40ad54296aefbfabfc19768c0ce1d9793edfd7799dbff7791dcfae6dd796b5efba651dbb5e59377a4686be83f70c6387d0c9cdb866e60e431f5b3b4c6d31d68702fb5d7d96825b09c3ed4a282aa088fa228c516738968406246a1d925b777724a63987d2d5e95096aee6509a980e65d5ab61693587655527965efbb04c052843cc80e2ba794099ea0c28bd7e0c14173aa04c3d7a40198245fe9dda00c5ea2c29ba5ea445a96169dadeb084f6352c5667586a2c5f258e3f000000ffff2a49cccc01000000ffff0300b6bc111e"
  (testText 30 ++ testText 45 ++ "tail").toUTF8

-- refusals: a wrong declared size, a flipped bit in the data, a flipped Adler-32, a truncated stream, a bad header
#guard refused (unhex "789ccb48cdc9c957c84027b90070be08bb") 23
#guard refused (unhex "789ccb48cdc9c957c84027b90070be08bb") 25
#guard refused (unhex "789ccb48cdc9c957c84027b90070be08bc") 24
#guard refused (unhex "789ccb48cdc9c957c84027b90070be08") 24
#guard refused (unhex "789ccb48cdc9c957c84027b90070be") 24
#guard refused (unhex "78dccb48cdc9c957c84027b90070be08bb") 24
#guard refused (unhex "789ccb48cdc9c957c84027b900") 24
#guard refused (unhex "7801010300fdff616263024d0127") 3
#guard refused (unhex "789ccb48cdc9c957c84027b94070be08bb") 24

end Noema.Git.Inflate
