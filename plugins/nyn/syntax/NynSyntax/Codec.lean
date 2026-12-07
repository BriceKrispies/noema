/-!
# A byte-oriented context-mixing coder (WG-6480)

The seed's compressor and decompressor.  Bitwise arithmetic coding of a byte stream, the probability of each bit a
logistic mix of hashed-context counters.  Integer arithmetic only, so encoding and decoding replay the same model
exactly.  `run` is the one function both directions share: in encode mode it reads the bits from the data, in decode
mode from the code, and the model sees only the bytes already coded.

`model 0` is the general-purpose model (orders 0 to 4 and 6).  `model 1` is not defined here: the name-and-structure
model of WG-6480 is added in `NynSyntax/Model.lean` as extra contexts, so that its source is a separate, chargeable
diff against the decoder pinned with model 0.
-/
namespace NynSyntax.Codec

def sq33 : Array Nat :=
  #[1, 2, 3, 6, 10, 16, 27, 45, 73, 120, 194, 310, 488, 747, 1101, 1546, 2047, 2549, 2994, 3348, 3607, 3785, 3901,
    3975, 4022, 4050, 4068, 4079, 4085, 4089, 4092, 4093, 4094]

/-- The logistic function, 12-bit probability of an 8-bit-fraction stretch value. -/
def squash (d : Int) : Nat :=
  if d > 2047 then 4095
  else if d < -2047 then 0
  else
    let w := (d % 128).toNat
    let i := ((d + 2048) / 128).toNat
    ((sq33.getD i 4095) * (128 - w) + (sq33.getD (i + 1) 4095) * w + 64) / 128

/-- The inverse of `squash` as a table over 12-bit probabilities. -/
def mkStretch : Array Int := Id.run do
  let mut t : Array Int := Array.replicate 4096 2047
  let mut pi := 0
  for x in [0:4095] do
    let xv : Int := (x : Int) - 2047
    let v := squash xv
    for i in [pi:v + 1] do t := t.setIfInBounds i xv
    pi := v + 1
  return t

/-- 65536 / (n + 1.6): the learning rate of a counter that has seen `n` bits. -/
def mkRate : Array Nat := Id.run do
  let mut t : Array Nat := #[]
  for n in [0:1024] do t := t.push (655360 / (10 * n + 16))
  return t

structure Params where
  /-- extra context hashes beyond the general ones, computed per byte by the model addition -/
  nExtra : Nat := 0
  lr : Nat := 12
  limit : Nat := 255
  /-- add a match model: the longest earlier occurrence of the last bytes predicts the next byte -/
  useMatch : Bool := false
  matchMin : Nat := 6
  /-- encode only: byte offsets where measurement segments start; the cost of segment `i` is `costs[8 + i]` -/
  segs : Array Nat := #[]
  deriving Inhabited

/-- Per-byte context state of a model addition: what it has seen, updated after each coded byte. -/
class Extra (σ : Type) where
  init : σ
  /-- after byte `c` was coded: the new state -/
  update : σ → UInt8 → σ
  /-- the extra context hashes, `nExtra` of them -/
  ctx : σ → Array UInt32
  /-- the mixer weight set selector (below 256) in addition to the partial byte -/
  sel : σ → Nat

/-- No addition. -/
instance : Extra Unit where
  init := ()
  update _ _ := ()
  ctx _ := #[]
  sel _ := 0

def tabBits : Nat := 22
def tabSize : Nat := 1 <<< tabBits

/-- Encode or decode `n` bytes.  Encode: `src` is the data, the result the code.  Decode: `src` is the code, the
result the data.  `cls` gives each data byte a class in `[0:8)` for the cost table (encode only; ignored when
decoding).  The cost table is the ideal code length in bits per class. -/
def run {σ : Type} [Extra σ] (p : Params) (enc : Bool) (src : ByteArray) (n : Nat) (cls : ByteArray) :
    ByteArray × Array Float := Id.run do
  let stretchT := mkStretch
  let rate := mkRate
  let nGen := 6
  let nCtx := nGen + p.nExtra
  let nIn := nCtx + 1 + (if p.useMatch then 1 else 0)
  let mut t : Array UInt32 := Array.replicate (nCtx * tabSize) 0x80000000
  let mut w : Array Int := Array.replicate (80 * 17 * 256 * nIn) 16384
  let mut idxs : Array Nat := Array.replicate nCtx 0
  let mut sts : Array Int := Array.replicate nIn 0
  let mut bases : Array UInt32 := Array.replicate nCtx 0
  let mut costs : Array Float := Array.replicate (8 + p.segs.size) 0.0
  let mut seg := 0
  let mut out := ByteArray.empty
  let mut hist : UInt64 := 0
  -- match model state
  let mut hbuf : ByteArray := ByteArray.empty
  let mut mtab : Array Nat := if p.useMatch then Array.replicate (1 <<< 22) 0 else #[]
  let mut mptr : Nat := 0
  let mut mlen : Nat := 0
  let mut mrate : Array Nat := Array.replicate 64 2048
  let mut st : σ := Extra.init
  -- arithmetic coder
  let mut x1 : Nat := 0
  let mut x2 : Nat := 0xffffffff
  let mut x : Nat := 0
  let mut pos := 0
  if !enc then
    for _ in [0:4] do
      x := (x <<< 8) ||| (src[pos]?.getD 0).toNat
      pos := pos + 1
  for bi in [0:n] do
    while seg + 1 < p.segs.size && bi ≥ p.segs.getD (seg + 1) 0 do seg := seg + 1
    -- the per-byte context hashes
    let ex := Extra.ctx st
    let sel := Extra.sel st
    for i in [1:nGen] do
      let nb := if i == 5 then 6 else i
      let o : UInt64 := hist &&& (((1 : UInt64) <<< (8 * nb).toUInt64) - 1)
      let lo : UInt32 := o.toUInt32
      let hi : UInt32 := (o >>> (32 : UInt64)).toUInt32
      let k1 : UInt32 := 0x2F0B4C27
      let k2 : UInt32 := 0x61C88647
      let k3 : UInt32 := 0x3C6EF372
      let k4 : UInt32 := 0x9E3779B1
      let h : UInt32 := (lo * k1 + hi * k2 + (UInt32.ofNat i) * k3) * k4
      bases := bases.setIfInBounds i h
    for j in [0:p.nExtra] do
      bases := bases.setIfInBounds (nGen + j) (((ex[j]?.getD 0) + UInt32.ofNat (nGen + j) * (0x3C6EF372 : UInt32)) * (0x9E3779B1 : UInt32))
    let pbyte : Nat := if p.useMatch && mlen > 0 then (hbuf[mptr]?.getD 0).toNat else 0
    let mb : Nat := if mlen > 31 then 31 else mlen
    let mut c0 : Nat := 1
    let dataByte : Nat := if enc then (src[bi]?.getD 0).toNat else 0
    for bit in [0:8] do
      -- the counters' predictions
      for i in [0:nCtx] do
        let idx :=
          if i == 0 then c0
          else (((bases.getD i 0 + (UInt32.ofNat c0) * (0x6F4F2A55 : UInt32)) * (0x9E3779B1 : UInt32)) >>> (UInt32.ofNat (32 - tabBits))).toNat
        let ix := i * tabSize + idx
        idxs := idxs.setIfInBounds i ix
        let v := t.getD ix 0x80000000
        sts := sts.setIfInBounds i (stretchT.getD ((v >>> 20).toNat) 0)
      sts := sts.setIfInBounds nCtx 256
      let mut expBit : Nat := 2
      if p.useMatch then
        if mlen > 0 && ((pbyte ||| 256) >>> (8 - bit)) == c0 then
          expBit := (pbyte >>> (7 - bit)) &&& 1
          let pc := stretchT.getD (mrate.getD mb 2048) 0
          sts := sts.setIfInBounds (nCtx + 1) (if expBit == 1 then pc else -pc)
        else sts := sts.setIfInBounds (nCtx + 1) 0
      let msel : Nat := if p.useMatch && expBit != 2 then (if mb > 15 then 15 else mb) + 1 else 0
      let wbase := ((sel + 80 * msel) * 256 + c0) * nIn
      let mut dot : Int := 0
      for i in [0:nIn] do dot := dot + w.getD (wbase + i) 16384 * sts.getD i 0
      let pr0 := squash (dot >>> 16)
      let pr := if pr0 < 1 then 1 else if pr0 > 4095 then 4095 else pr0
      let xmid := x1 + ((x2 - x1) >>> 12) * pr
      let y : Nat :=
        if enc then (dataByte >>> (7 - bit)) &&& 1
        else if x ≤ xmid then 1 else 0
      if enc then
        let py : Float := if y == 1 then pr.toFloat / 4096.0 else 1.0 - pr.toFloat / 4096.0
        let k := (cls[bi]?.getD 0).toNat % 8
        costs := costs.setIfInBounds k (costs.getD k 0.0 - Float.log2 py)
        if p.segs.size > 0 then costs := costs.setIfInBounds (8 + seg) (costs.getD (8 + seg) 0.0 - Float.log2 py)
      if y == 1 then x2 := xmid else x1 := xmid + 1
      while ((x1 ^^^ x2) &&& 0xff000000) == 0 do
        if enc then out := out.push (x2 >>> 24).toUInt8
        else
          x := ((x <<< 8) &&& 0xffffffff) ||| (src[pos]?.getD 0).toNat
          pos := pos + 1
        x1 := (x1 <<< 8) &&& 0xffffffff
        x2 := ((x2 <<< 8) &&& 0xffffffff) ||| 255
      -- learn
      let err : Int := ((y : Int) <<< 12) - (pr : Int)
      for i in [0:nIn] do
        w := w.setIfInBounds (wbase + i) (w.getD (wbase + i) 16384 + ((sts.getD i 0 * err) >>> p.lr))
      for i in [0:nCtx] do
        let ix := idxs.getD i 0
        let v := t.getD ix 0x80000000
        let cnt := (v &&& 1023).toNat
        let p22 := (v >>> 10).toNat
        let r := rate.getD cnt 0
        let p22' :=
          if y == 1 then p22 + (((4194303 - p22) * r) >>> 16)
          else p22 - ((p22 * r) >>> 16)
        let cnt' := if cnt < p.limit then cnt + 1 else cnt
        t := t.setIfInBounds ix (UInt32.ofNat ((p22' <<< 10) ||| cnt'))
      if expBit != 2 then
        -- the match counter: how often a match of this length predicts the bit
        let cur := mrate.getD mb 2048
        mrate := mrate.setIfInBounds mb (if expBit == y then cur + (4095 - cur) / 32 else cur - cur / 32)
      c0 := (c0 <<< 1) ||| y
    let byte := (c0 &&& 255).toUInt8
    if !enc then out := out.push byte
    hist := (hist <<< 8) ||| byte.toUInt64
    if p.useMatch then
      hbuf := hbuf.push byte
      let n1 := hbuf.size
      if mlen > 0 && (hbuf[mptr]?.getD 0) == byte then
        mlen := mlen + 1
        mptr := mptr + 1
      else mlen := 0
      if n1 ≥ p.matchMin then
        let mut hh : UInt32 := 0
        for k in [0:p.matchMin] do
          hh := (hh + (hbuf[n1 - 1 - k]?.getD 0).toUInt32 + 1) * (0x2F0B4C27 : UInt32)
        let hix := (hh >>> 10).toNat
        if mlen == 0 then
          let cand := mtab.getD hix 0
          if cand > 0 then
            -- verify and measure the match backwards
            let mut l := 0
            for k in [0:32] do
              if k < cand && (hbuf[cand - 1 - k]?.getD 1) == (hbuf[n1 - 1 - k]?.getD 2) && l == k then l := l + 1
            if l ≥ p.matchMin then
              mlen := l
              mptr := cand
        mtab := mtab.setIfInBounds hix n1
    st := Extra.update st byte
  if enc then
    out := out.push (x1 >>> 24).toUInt8
    out := out.push ((x1 >>> 16) &&& 255).toUInt8
    out := out.push ((x1 >>> 8) &&& 255).toUInt8
    out := out.push (x1 &&& 255).toUInt8
  return (out, costs)

end NynSyntax.Codec
