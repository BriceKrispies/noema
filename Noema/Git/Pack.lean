import Noema.Git.Object
/-!
# Git packfiles and their version 2 indexes, pure (WG-6554)

`Pack` pairs a pack's index (`.idx`, version 2: fan-out table, sorted object names, CRC-32s, 32-bit offsets with
a 64-bit overflow table) with its data (`.pack`, version 2 or 3).  `Pack.find?` looks an object name up in the
index; `Pack.entryAt` reads the entry at an offset: a whole object, or an OFS_DELTA / REF_DELTA entry with its
delta; `applyDelta` rebuilds an object from its base and a delta.  Chains are resolved in `Noema.Git.Repo`
(a REF_DELTA base may live outside the pack).  Every total function: malformed input is a named refusal.
-/
namespace Noema.Git

/-- Big-endian unsigned integer of `n` bytes at `i` (bytes past the end read as zero; callers check sizes). -/
def beNat (b : ByteArray) (i n : Nat) : Nat :=
  (List.range n).foldl (fun acc k => acc * 256 + (b[i + k]?.getD 0).toNat) 0

structure Pack where
  idx : ByteArray
  data : ByteArray
  /-- The number of objects. -/
  count : Nat

/-- Where the tables of a version 2 index of `n` objects start. -/
def Pack.shaAt (i : Nat) : Nat := 1032 + 20 * i
def Pack.off32At (n i : Nat) : Nat := 1032 + 24 * n + 4 * i
def Pack.off64At (n j : Nat) : Nat := 1032 + 28 * n + 8 * j

/-- Check an index and its pack against each other and build the `Pack`.  `name` is for messages. -/
def Pack.ofBytes (name : String) (idx data : ByteArray) : Except String Pack :=
  if idx.size < 1032 + 40 then .error s!"pack {name}: index too short"
  else if beNat idx 0 4 != 0xff744f63 then .error s!"pack {name}: index is not version 2 (no magic header)"
  else if beNat idx 4 4 != 2 then .error s!"pack {name}: index version {beNat idx 4 4} is not supported"
  else
    let n := beNat idx (8 + 255 * 4) 4
    if idx.size < 1032 + 28 * n + 40 then .error s!"pack {name}: index is shorter than its object count needs"
    else if data.size < 32 then .error s!"pack {name}: data too short"
    else if data.extract 0 4 != "PACK".toUTF8 then .error s!"pack {name}: bad pack signature"
    else if beNat data 4 4 != 2 && beNat data 4 4 != 3 then
      .error s!"pack {name}: pack version {beNat data 4 4} is not supported"
    else if beNat data 8 4 != n then .error s!"pack {name}: pack and index disagree on the object count"
    else if data.extract (data.size - 20) data.size != idx.extract (idx.size - 40) (idx.size - 20) then
      .error s!"pack {name}: pack checksum in the index is not the pack's trailer"
    else .ok ⟨idx, data, n⟩

/-- Compare the name stored at table position `i` with the 20-byte `id`. -/
def Pack.cmp (p : Pack) (i : Nat) (id : ByteArray) : Ordering :=
  let base := Pack.shaAt i
  let rec go : Nat → Nat → Ordering
    | 0, _ => .eq
    | f + 1, k =>
      let a := p.idx[base + k]?.getD 0
      let b := id[k]?.getD 0
      if a < b then .lt else if a > b then .gt else go f (k + 1)
  go 20 0

/-- The offset of the entry for the 20-byte name `id`, if the index lists it. -/
def Pack.find? (p : Pack) (id : ByteArray) : Option Nat :=
  let b := (id[0]?.getD 0).toNat
  let lo := if b == 0 then 0 else beNat p.idx (8 + (b - 1) * 4) 4
  let hi := beNat p.idx (8 + b * 4) 4
  let rec search : Nat → Nat → Nat → Option Nat
    | 0, _, _ => none
    | f + 1, lo, hi =>
      if lo ≥ hi then none
      else
        let mid := (lo + hi) / 2
        match p.cmp mid id with
        | .eq =>
          let o := beNat p.idx (Pack.off32At p.count mid) 4
          if o < 2147483648 then some o
          else some (beNat p.idx (Pack.off64At p.count (o - 2147483648)) 8)
        | .lt => search f (mid + 1) hi
        | .gt => search f lo mid
  search 64 lo hi

/-! ### Entries -/

/-- A pack entry: a whole object, or a delta against a base named by offset or by object name. -/
inductive Raw where
  | base (kind : Kind) (content : ByteArray)
  | ofsDelta (distance : Nat) (delta : ByteArray)
  | refDelta (baseId : String) (delta : ByteArray)

/-- The type-and-size header of an entry: (type number, size, position after the header). -/
def entryHeader (d : ByteArray) (off : Nat) : Except String (Nat × Nat × Nat) :=
  match d[off]? with
  | none => .error "pack entry: offset past the end of the pack"
  | some c0 =>
    let ty := (c0.toNat / 16) % 8
    let rec more : Nat → Nat → Nat → Nat → Except String (Nat × Nat)
      | 0, _, _, _ => .error "pack entry: size field too long"
      | f + 1, i, shift, size =>
        match d[i]? with
        | none => .error "pack entry: truncated size field"
        | some c =>
          let size := size + (c.toNat % 128) * 2 ^ shift
          if c.toNat ≥ 128 then more f (i + 1) (shift + 7) size else .ok (size, i + 1)
    if c0.toNat < 128 then .ok (ty, c0.toNat % 16, off + 1)
    else
      match more 10 (off + 1) 4 (c0.toNat % 16) with
      | .ok (size, p) => .ok (ty, size, p)
      | .error e => .error e

/-- The backwards distance of an OFS_DELTA entry (git's offset encoding), with the position after it. -/
def ofsDistance (d : ByteArray) (i : Nat) : Except String (Nat × Nat) :=
  let rec go : Nat → Nat → Nat → Except String (Nat × Nat)
    | 0, _, _ => .error "pack entry: delta offset too long"
    | f + 1, i, acc =>
      match d[i]? with
      | none => .error "pack entry: truncated delta offset"
      | some c =>
        let acc := acc * 128 + c.toNat % 128
        if c.toNat ≥ 128 then go f (i + 1) (acc + 1)
        else .ok (acc, i + 1)
  match d[i]? with
  | none => .error "pack entry: truncated delta offset"
  | some c => if c.toNat ≥ 128 then go 10 (i + 1) (c.toNat % 128 + 1) else .ok (c.toNat % 128, i + 1)

/-- Read the entry at `off`: its payload is inflated to exactly the size its header declares. -/
def Pack.entryAt (p : Pack) (off : Nat) : Except String Raw :=
  match entryHeader p.data off with
  | .error e => .error e
  | .ok (ty, size, pos) =>
    let inflated (pos : Nat) : Except String ByteArray :=
      match Inflate.zlib p.data pos size with
      | .ok (out, _) => .ok out
      | .error e => .error s!"pack entry at {off}: {e}"
    match ty with
    | 1 => (inflated pos).map (Raw.base .commit)
    | 2 => (inflated pos).map (Raw.base .tree)
    | 3 => (inflated pos).map (Raw.base .blob)
    | 4 => (inflated pos).map (Raw.base .tag)
    | 6 =>
      match ofsDistance p.data pos with
      | .error e => .error e
      | .ok (dist, pos) => (inflated pos).map (Raw.ofsDelta dist)
    | 7 =>
      if pos + 20 > p.data.size then .error "pack entry: truncated base name"
      else (inflated (pos + 20)).map (Raw.refDelta (hexOf (p.data.extract pos (pos + 20))))
    | _ => .error s!"pack entry at {off}: unknown entry type {ty}"

/-! ### Deltas -/

/-- A delta's variable-length size: seven bits per byte, least significant group first. -/
def deltaSize (d : ByteArray) (i : Nat) : Except String (Nat × Nat) :=
  let rec go : Nat → Nat → Nat → Nat → Except String (Nat × Nat)
    | 0, _, _, _ => .error "delta: size field too long"
    | f + 1, i, shift, acc =>
      match d[i]? with
      | none => .error "delta: truncated size field"
      | some c =>
        let acc := acc + (c.toNat % 128) * 2 ^ shift
        if c.toNat ≥ 128 then go f (i + 1) (shift + 7) acc else .ok (acc, i + 1)
  go 10 i 0 0

/-- Little-endian number from the bytes of `d` at `i` selected by the low bits of `flags`
(bit `k` set means byte `k` is present), `n` candidate bytes; with the position after them. -/
def deltaField (d : ByteArray) (flags : Nat) (n : Nat) (i : Nat) : Option (Nat × Nat) :=
  let rec go : Nat → Nat → Nat → Nat → Option (Nat × Nat)
    | 0, _, i, acc => some (acc, i)
    | f + 1, k, i, acc =>
      if (flags / 2 ^ k) % 2 == 1 then
        match d[i]? with
        | none => none
        | some c => go f (k + 1) (i + 1) (acc + c.toNat * 256 ^ k)
      else go f (k + 1) i acc
  go n 0 i 0

/-- Rebuild an object from its base content and a delta (copy and insert instructions). -/
def applyDelta (base delta : ByteArray) : Except String ByteArray :=
  match deltaSize delta 0 with
  | .error e => .error e
  | .ok (srcSize, i) =>
  match deltaSize delta i with
  | .error e => .error e
  | .ok (dstSize, i) =>
    if srcSize != base.size then .error s!"delta: expects a base of {srcSize} bytes, the base has {base.size}"
    else
      let rec go : Nat → Nat → ByteArray → Except String ByteArray
        | 0, _, _ => .error "delta: too many instructions"
        | f + 1, i, out =>
          match delta[i]? with
          | none => if out.size == dstSize then .ok out else .error s!"delta: result is {out.size} bytes, expected {dstSize}"
          | some c =>
            if c.toNat ≥ 128 then
              match deltaField delta (c.toNat % 16) 4 (i + 1) with
              | none => .error "delta: truncated copy instruction"
              | some (off, j) =>
              match deltaField delta ((c.toNat / 16) % 8) 3 j with
              | none => .error "delta: truncated copy instruction"
              | some (sz, j) =>
                let sz := if sz == 0 then 65536 else sz
                if off + sz > base.size then .error "delta: copy reaches past the base"
                else if out.size + sz > dstSize then .error "delta: result exceeds its declared size"
                else go f j (out ++ base.extract off (off + sz))
            else if c == 0 then .error "delta: reserved instruction 0"
            else
              let n := c.toNat
              if i + 1 + n > delta.size then .error "delta: truncated insert"
              else if out.size + n > dstSize then .error "delta: result exceeds its declared size"
              else go f (i + 1 + n) (out ++ delta.extract (i + 1) (i + 1 + n))
      go (delta.size + 1) i ByteArray.empty

-- A copy of base bytes 2..5 and an insert of "XY" turn "abcdefg" into "cdeXY"
#guard match applyDelta "abcdefg".toUTF8 ⟨#[7, 5, 0x91, 2, 3, 2, 88, 89]⟩ with
  | .ok o => o == "cdeXY".toUTF8
  | .error _ => false
#guard match applyDelta "abc".toUTF8 ⟨#[7, 5, 0x91, 2, 3, 2, 88, 89]⟩ with | .ok _ => false | .error _ => true
#guard match applyDelta "abcdefg".toUTF8 ⟨#[7, 5, 0x91, 6, 3, 2, 88, 89]⟩ with | .ok _ => false | .error _ => true
#guard match applyDelta "abcdefg".toUTF8 ⟨#[7, 6, 0x91, 2, 3, 2, 88, 89]⟩ with | .ok _ => false | .error _ => true

end Noema.Git
