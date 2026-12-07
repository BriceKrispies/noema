import Noema.Graph.Canon
/-!
# Canonical encoding on byte arrays (WG-6436)

`Noema.Canon.Bytes` is `List UInt8`: the *specification* of every encoding, and the type every round-trip
theorem is about.  A list cell costs 24 bytes and a pointer chase per byte, so an encoder or a decoder over
a list handled the bytes of a 65 MB store at about 3 MB/s.

This module computes the same bytes on a `ByteArray` (a packed buffer, appended to in place).  Nothing in the
specification changes: each function below has a theorem that its result *is* the specification's, byte for
byte (`encObjectBA_bytes` and the theorems it is built from), so every encoding, persistence and round-trip
theorem about lists holds of the buffers by that correspondence, and the content id of an object (a hash of
its canonical encoding) is unchanged.

The encoder is the only part that needs to be right for the bytes to be the specification's.  The decoder
(`decodeObjectBA`) is a *candidate* generator and needs no proof: its answer is accepted only when encoding
the decoded object gives the input back (`decodeObjectBA_bytes`), in which case the specification's decoder
returns that object (`decodeObject_encObject`); otherwise the specification's own decoder runs on the list.
-/
namespace Noema.Fast
open Noema Noema.Canon

/-! ## LEB128 and fixed-width integers -/

/-- Unsigned LEB128 of `n` appended to `acc` (`pVar`). -/
def pVarBA (n : Nat) (acc : ByteArray) : ByteArray :=
  if n < 128 then acc.push n.toUInt8 else pVarBA (n / 128) (acc.push (n % 128 + 128).toUInt8)
decreasing_by omega

theorem push_bytes (acc : ByteArray) (b : UInt8) : (acc.push b).bytes = acc.bytes ++ [b] := by
  simp [ByteArray.bytes, ByteArray.push]

theorem append_bytes (a b : ByteArray) : (a ++ b).bytes = a.bytes ++ b.bytes := by
  simp [ByteArray.bytes]

theorem pVarBA_bytes (n : Nat) (acc : ByteArray) : (pVarBA n acc).bytes = acc.bytes ++ DataVal.pVar n [] := by
  induction n using Nat.strongRecOn generalizing acc with
  | _ n ih =>
    rw [pVarBA, DataVal.pVar]
    by_cases h : n < 128
    · simp [h, push_bytes]
    · simp only [h, ↓reduceIte]
      rw [ih (n / 128) (by omega), push_bytes, DataVal.pVar_acc (n / 128) []]
      simp

/-- `k` bytes, little endian (`pFix`). -/
def pFixBA : Nat → Nat → ByteArray → ByteArray
  | 0, _, acc => acc
  | k + 1, n, acc => pFixBA k (n / 256) (acc.push (n % 256).toUInt8)

theorem pFixBA_bytes : (k n : Nat) → (acc : ByteArray) → (pFixBA k n acc).bytes = acc.bytes ++ DataVal.pFix k n []
  | 0, n, acc => by simp [pFixBA, DataVal.pFix]
  | k + 1, n, acc => by
    simp only [pFixBA, DataVal.pFix]
    rw [pFixBA_bytes k (n / 256), push_bytes, DataVal.pFix_acc k (n / 256) []]
    simp

/-- A string: its byte length, then its UTF-8 bytes (`pStr`). -/
def pStrBA (s : String) (acc : ByteArray) : ByteArray :=
  let u := s.toUTF8
  pVarBA u.size acc ++ u

theorem pStrBA_bytes (s : String) (acc : ByteArray) : (pStrBA s acc).bytes = acc.bytes ++ DataVal.pStr s [] := by
  simp only [pStrBA, append_bytes, pVarBA_bytes, DataVal.pStr, List.append_nil, List.append_assoc]
  rw [DataVal.pVar_acc s.toUTF8.size s.toUTF8.bytes]

/-- A byte buffer: its length, then its bytes (`pBytes`). -/
def pBytesBA (v : ByteArray) (acc : ByteArray) : ByteArray := pVarBA v.size acc ++ v

theorem pBytesBA_bytes (v : ByteArray) (acc : ByteArray) :
    (pBytesBA v acc).bytes = acc.bytes ++ DataVal.pBytes v.bytes [] := by
  have hsz : v.size = v.bytes.length := ByteArray.size_eq_length v
  simp only [pBytesBA, append_bytes, pVarBA_bytes, DataVal.pBytes, List.append_nil, List.append_assoc]
  rw [hsz, DataVal.pVar_acc v.bytes.length v.bytes]

/-! ## The constructor table without building a signature per node -/

/-- Whether the signature `(t, k, n)` is the table entry `x` (the integers first: they differ most often). -/
@[inline] def sigIs (t : String) (k n : Nat) (x : DataVal.Sig) : Bool := x.2.1 == k && x.2.2 == n && x.1 == t

theorem sigIs_iff (t : String) (k n : Nat) (x : DataVal.Sig) : sigIs t k n x = true ↔ x = (t, k, n) := by
  obtain ⟨a, b, c⟩ := x
  simp [sigIs, Prod.ext_iff, and_comm]

/-- `DataVal.sigIdx (t, k, n) tb`. -/
def sigIdxF (t : String) (k n : Nat) : List DataVal.Sig → Nat
  | [] => 0
  | x :: xs => if sigIs t k n x then 0 else sigIdxF t k n xs + 1

theorem sigIdxF_eq (t : String) (k n : Nat) : (tb : List DataVal.Sig) → sigIdxF t k n tb = DataVal.sigIdx (t, k, n) tb
  | [] => rfl
  | x :: xs => by
    simp only [sigIdxF, DataVal.sigIdx, sigIdxF_eq t k n xs]
    by_cases h : x = (t, k, n)
    · subst h; simp [(sigIs_iff t k n _).2 rfl]
    · have : sigIs t k n x = false := by
        cases hh : sigIs t k n x
        · rfl
        · exact absurd ((sigIs_iff t k n x).1 hh) h
      simp [h, this]

/-- `DataVal.addSig acc (t, k, n)`. -/
def addSigF (acc : List DataVal.Sig) (t : String) (k n : Nat) : List DataVal.Sig :=
  if acc.any (sigIs t k n) then acc else acc ++ [(t, k, n)]

theorem addSigF_eq (acc : List DataVal.Sig) (t : String) (k n : Nat) :
    addSigF acc t k n = DataVal.addSig acc (t, k, n) := by
  unfold addSigF DataVal.addSig
  by_cases h : (t, k, n) ∈ acc
  · have : acc.any (sigIs t k n) = true := by
      rw [List.any_eq_true]
      exact ⟨_, h, (sigIs_iff t k n _).2 rfl⟩
    simp [this, h]
  · have : acc.any (sigIs t k n) = false := by
      cases hh : acc.any (sigIs t k n)
      · rfl
      · rw [List.any_eq_true] at hh
        obtain ⟨x, hx, hx2⟩ := hh
        exact absurd ((sigIs_iff t k n x).1 hx2 ▸ hx) h
    simp [this, h]

mutual
/-- `DataVal.collect`, with `addSigF`. -/
def collectF : DataVal → List DataVal.Sig → List DataVal.Sig
  | .lit _, acc => acc
  | .con t k as, acc => collectListF as (addSigF acc t k as.length)
def collectListF : List DataVal → List DataVal.Sig → List DataVal.Sig
  | [], acc => acc
  | a :: as, acc => collectListF as (collectF a acc)
end

mutual
theorem collectF_eq : (d : DataVal) → (acc : List DataVal.Sig) → collectF d acc = DataVal.collect d acc
  | .lit _, acc => rfl
  | .con t k as, acc => by
    simp only [collectF, DataVal.collect, addSigF_eq]; exact collectListF_eq as _
theorem collectListF_eq : (ds : List DataVal) → (acc : List DataVal.Sig) →
    collectListF ds acc = DataVal.collectList ds acc
  | [], acc => rfl
  | d :: ds, acc => by
    simp only [collectListF, DataVal.collectList, collectF_eq d]
    exact collectListF_eq ds _
end

/-! ## Literals and nodes -/

open DataVal in
/-- `pLit`, appended to `acc`. -/
def pLitBA (n : Nat) : Lit → ByteArray → ByteArray
  | .int v, acc => pVarBA (zz v) (pVarBA 0 acc)
  | .bool false, acc => pVarBA 1 acc
  | .bool true, acc => pVarBA 2 acc
  | .str s, acc => pStrBA s (pVarBA 3 acc)
  | .unit, acc => pVarBA 4 acc
  | .u64 v, acc => pVarBA v.toNat (pVarBA 5 acc)
  | .u8 v, acc => pVarBA v.toNat (pVarBA 6 acc)
  | .u16 v, acc => pVarBA v.toNat (pVarBA 7 acc)
  | .u32 v, acc => pVarBA v.toNat (pVarBA 8 acc)
  | .i32 v, acc => pVarBA v.toNat (pVarBA 9 acc)
  | .i64 v, acc => pVarBA v.toNat (pVarBA 10 acc)
  | .f32 v, acc => pFixBA 4 v.toNat (pVarBA 11 acc)
  | .f64 v, acc => pFixBA 8 v.toNat (pVarBA 12 acc)
  | .bytes v, acc => pBytesBA v (pVarBA 13 acc)
  | .i8 v, acc => pVarBA v.toNat (pVarBA (litTags + n + 0) acc)
  | .i16 v, acc => pVarBA v.toNat (pVarBA (litTags + n + 1) acc)
  | .u128 lo hi, acc => pVarBA (lo.toNat + 2 ^ 64 * hi.toNat) (pVarBA (litTags + n + 2) acc)
  | .i128 lo hi, acc => pVarBA (lo.toNat + 2 ^ 64 * hi.toNat) (pVarBA (litTags + n + 3) acc)
  | .char c, acc => pVarBA c.val.toNat (pVarBA (litTags + n + 4) acc)

theorem pVar_pVar (a b : Nat) : DataVal.pVar a (DataVal.pVar b []) = DataVal.pVar a [] ++ DataVal.pVar b [] := by
  rw [DataVal.pVar_acc a (DataVal.pVar b [])]

theorem pLitBA_bytes (n : Nat) (l : Lit) (acc : ByteArray) :
    (pLitBA n l acc).bytes = acc.bytes ++ DataVal.pLit n l [] := by
  cases l with
  | bool b => cases b <;> simp [pLitBA, DataVal.pLit, pVarBA_bytes]
  | str s =>
    simp only [pLitBA, DataVal.pLit, pStrBA_bytes, pVarBA_bytes]
    rw [DataVal.pVar_acc 3 (DataVal.pStr s [])]; simp
  | bytes v =>
    simp only [pLitBA, DataVal.pLit, pBytesBA_bytes, pVarBA_bytes]
    rw [DataVal.pVar_acc 13 (DataVal.pBytes v.bytes [])]; simp
  | f32 v =>
    simp only [pLitBA, DataVal.pLit, pFixBA_bytes, pVarBA_bytes]
    rw [DataVal.pVar_acc 11 (DataVal.pFix 4 v.toNat [])]; simp
  | f64 v =>
    simp only [pLitBA, DataVal.pLit, pFixBA_bytes, pVarBA_bytes]
    rw [DataVal.pVar_acc 12 (DataVal.pFix 8 v.toNat [])]; simp
  | unit => simp [pLitBA, DataVal.pLit, pVarBA_bytes]
  | _ =>
    simp only [pLitBA, DataVal.pLit, pVarBA_bytes]
    rw [pVar_pVar]; simp

mutual
/-- A node, given the constructor table `tb`, appended to `acc` (`encD`, left to right). -/
def encDBA (tb : List DataVal.Sig) : DataVal → ByteArray → ByteArray
  | .lit l, acc => pLitBA tb.length l acc
  | .con t k as, acc => encDsBA tb as (pVarBA (DataVal.litTags + sigIdxF t k as.length tb) acc)
def encDsBA (tb : List DataVal.Sig) : List DataVal → ByteArray → ByteArray
  | [], acc => acc
  | a :: as, acc => encDsBA tb as (encDBA tb a acc)
end

mutual
theorem encDBA_bytes (tb : List DataVal.Sig) : (d : DataVal) → (acc : ByteArray) →
    (encDBA tb d acc).bytes = acc.bytes ++ DataVal.encD tb d []
  | .lit l, acc => by
    simp only [encDBA, DataVal.encD]; exact pLitBA_bytes _ _ _
  | .con t k as, acc => by
    simp only [encDBA, DataVal.encD, sigIdxF_eq]
    rw [encDsBA_bytes tb as, pVarBA_bytes, DataVal.pVar_acc _ (DataVal.encDs tb as [])]
    simp
theorem encDsBA_bytes (tb : List DataVal.Sig) : (ds : List DataVal) → (acc : ByteArray) →
    (encDsBA tb ds acc).bytes = acc.bytes ++ DataVal.encDs tb ds []
  | [], acc => by simp [encDsBA, DataVal.encDs]
  | d :: ds, acc => by
    simp only [encDsBA, DataVal.encDs]
    rw [encDsBA_bytes tb ds, encDBA_bytes tb d, DataVal.encD_acc tb d (DataVal.encDs tb ds [])]
    simp
end

/-! ## Whole values -/

/-- The constructor table (`pSigs`), appended to `acc`. -/
def pSigsBA : List DataVal.Sig → ByteArray → ByteArray
  | [], acc => acc
  | (t, k, n) :: ss, acc => pSigsBA ss (pVarBA n (pVarBA k (pStrBA t acc)))

theorem pSigsBA_bytes : (ss : List DataVal.Sig) → (acc : ByteArray) →
    (pSigsBA ss acc).bytes = acc.bytes ++ DataVal.pSigs ss []
  | [], acc => by simp [pSigsBA, DataVal.pSigs]
  | (t, k, n) :: ss, acc => by
    simp only [pSigsBA, DataVal.pSigs]
    rw [pSigsBA_bytes ss, pVarBA_bytes, pVarBA_bytes, pStrBA_bytes,
      DataVal.pStr_acc t (DataVal.pVar k (DataVal.pVar n (DataVal.pSigs ss []))),
      DataVal.pVar_acc k (DataVal.pVar n (DataVal.pSigs ss [])),
      DataVal.pVar_acc n (DataVal.pSigs ss [])]
    simp

/-- The canonical compact encoding of a data value, appended to `acc` (`DataVal.encode`). -/
def encodeBA (d : DataVal) (acc : ByteArray) : ByteArray :=
  let tb := collectF d []
  encDBA tb d (pSigsBA tb (pVarBA tb.length (pVarBA DataVal.formatVersion acc)))

theorem encodeBA_bytes (d : DataVal) (acc : ByteArray) : (encodeBA d acc).bytes = acc.bytes ++ DataVal.encode d := by
  have e : DataVal.encode d = DataVal.pVar DataVal.formatVersion [] ++
      (DataVal.pVar (DataVal.table d).length [] ++ (DataVal.pSigs (DataVal.table d) [] ++
        DataVal.encD (DataVal.table d) d [])) := by
    simp only [DataVal.encode, DataVal.encodeAcc]
    conv => lhs; rw [DataVal.pVar_acc DataVal.formatVersion, DataVal.pVar_acc (DataVal.table d).length,
      DataVal.pSigs_acc, DataVal.encD_acc]
    simp
  have ht : collectF d [] = DataVal.table d := collectF_eq d []
  simp only [encodeBA]
  rw [ht]
  rw [encDBA_bytes, pSigsBA_bytes, pVarBA_bytes, pVarBA_bytes, e]
  simp

/-! ## Objects -/

/-- The canonical encoding of a semantic object as a buffer.  A value object (the large kind: a whole
syntax tree or table) is encoded on the buffer; the other kinds are small and take the specification's
encoder. -/
def encObjectBA : SemObject → ByteArray
  | .value d => encodeBA d.val ((encNat 14 ++ encTy d.ty).toByteArray)
  | o => (encObject o).toByteArray

/-- **The buffer is the specification's bytes.** -/
theorem encObjectBA_bytes (o : SemObject) : (encObjectBA o).bytes = encObject o := by
  cases o with
  | value d =>
    simp only [encObjectBA, encObject]
    rw [encodeBA_bytes]
    simp [ByteArray.bytes]
  | _ => simp [encObjectBA, ByteArray.bytes, encObject]

/-! ## Decoding: candidates, accepted only when they encode back

The decoders below return a value and the index after it in one object (`R`, not an `Option` of a pair),
and read the common one-byte integer inline: a node of a syntax tree costs one allocation for its result. -/

/-- A decoded value and the index after it, or failure. -/
inductive R (α : Type) where
  | fail
  | ok (v : α) (next : Nat)

/-- The continuation bytes of a LEB128 integer: the value and the index after it. -/
def dVarSlow (b : ByteArray) (i : Nat) (mul : Nat) (acc : Nat) : R Nat :=
  if h : i < b.size then
    let x := b[i]
    if x < 128 then .ok (acc + x.toNat * mul) (i + 1)
    else dVarSlow b (i + 1) (mul * 128) (acc + (x.toNat - 128) * mul)
  else .fail
termination_by b.size - i

/-- LEB128 at byte `i`. -/
@[inline] def dVarAt (b : ByteArray) (i : Nat) : R Nat :=
  if h : i < b.size then
    let x := b[i]
    if x < 128 then .ok x.toNat (i + 1) else dVarSlow b (i + 1) 128 (x.toNat - 128)
  else .fail

/-- The `n` little-endian bytes at `i`. -/
def dFixAt (b : ByteArray) (i : Nat) (n : Nat) (acc : Nat) (mul : Nat) : R Nat :=
  match n with
  | 0 => .ok acc i
  | k + 1 => if h : i < b.size then dFixAt b (i + 1) k (acc + (b[i]).toNat * mul) (mul * 256) else .fail

/-- A string of the given byte length at `i`. -/
def dStrAt (b : ByteArray) (i : Nat) : R String :=
  match dVarAt b i with
  | .ok n j =>
    if j + n ≤ b.size then
      match String.fromUTF8? (b.extract j (j + n)) with
      | some s => .ok s (j + n)
      | none => .fail
    else .fail
  | .fail => .fail

@[inline] def mapR {α β : Type} (f : α → β) : R α → R β
  | .ok v i => .ok (f v) i
  | .fail => .fail

/-- A natural number payload turned into a literal by `f`. -/
@[inline] def dNatLit (b : ByteArray) (i : Nat) (f : Nat → Option Lit) : R Lit :=
  match dVarAt b i with
  | .ok n j => match f n with
    | some l => .ok l j
    | none => .fail
  | .fail => .fail

def dLitAt (b : ByteArray) (h : Nat) (i : Nat) : R Lit :=
  match h with
  | 0 => dNatLit b i fun n => some (.int (DataVal.unzz n))
  | 1 => .ok (.bool false) i
  | 2 => .ok (.bool true) i
  | 3 => mapR Lit.str (dStrAt b i)
  | 4 => .ok .unit i
  | 5 => dNatLit b i fun n => if n < UInt64.size then some (.u64 (UInt64.ofNat n)) else none
  | 6 => dNatLit b i fun n => if n < UInt8.size then some (.u8 (UInt8.ofNat n)) else none
  | 7 => dNatLit b i fun n => if n < UInt16.size then some (.u16 (UInt16.ofNat n)) else none
  | 8 => dNatLit b i fun n => if n < UInt32.size then some (.u32 (UInt32.ofNat n)) else none
  | 9 => dNatLit b i fun n => if n < UInt32.size then some (.i32 (UInt32.ofNat n)) else none
  | 10 => dNatLit b i fun n => if n < UInt64.size then some (.i64 (UInt64.ofNat n)) else none
  | 11 => match dFixAt b i 4 0 1 with
    | .ok n j => if n < UInt32.size then .ok (.f32 (UInt32.ofNat n)) j else .fail
    | .fail => .fail
  | 12 => match dFixAt b i 8 0 1 with
    | .ok n j => if n < UInt64.size then .ok (.f64 (UInt64.ofNat n)) j else .fail
    | .fail => .fail
  | 13 => match dVarAt b i with
    | .ok n j => if j + n ≤ b.size then .ok (.bytes (b.extract j (j + n))) (j + n) else .fail
    | .fail => .fail
  | _ => .fail

def dLitXAt (b : ByteArray) (m : Nat) (i : Nat) : R Lit :=
  match dVarAt b i with
  | .fail => .fail
  | .ok n j =>
    match m with
    | 0 => if n < UInt8.size then .ok (.i8 (UInt8.ofNat n)) j else .fail
    | 1 => if n < UInt16.size then .ok (.i16 (UInt16.ofNat n)) j else .fail
    | 2 => if n < 2 ^ 128 then .ok (.u128 (UInt64.ofNat n) (UInt64.ofNat (n / 2 ^ 64))) j else .fail
    | 3 => if n < 2 ^ 128 then .ok (.i128 (UInt64.ofNat n) (UInt64.ofNat (n / 2 ^ 64))) j else .fail
    | 4 => match charOfNat n with
      | .ok c => .ok (.char c) j
      | .error _ => .fail
    | _ => .fail

mutual
/-- A node at byte `i` (fuel: the number of bytes left). -/
def decDAt (b : ByteArray) (tb : Array DataVal.Sig) (f : Nat) (i : Nat) : R DataVal :=
  match f with
  | 0 => .fail
  | f + 1 =>
    match dVarAt b i with
    | .fail => .fail
    | .ok h j =>
      if h < DataVal.litTags then
        match dLitAt b h j with
        | .ok l k => .ok (.lit l) k
        | .fail => .fail
      else match tb[h - DataVal.litTags]? with
        | some (t, k, n) =>
          match decRepAt b tb f n j with
          | .ok as e => .ok (.con t k as) e
          | .fail => .fail
        | none =>
          match dLitXAt b (h - DataVal.litTags - tb.size) j with
          | .ok l k => .ok (.lit l) k
          | .fail => .fail
termination_by (f, 0, 0)
/-- `n` consecutive nodes. -/
def decRepAt (b : ByteArray) (tb : Array DataVal.Sig) (f : Nat) (n : Nat) (i : Nat) : R (List DataVal) :=
  match n with
  | 0 => .ok [] i
  | n + 1 =>
    match decDAt b tb f i with
    | .ok a j =>
      match decRepAt b tb f n j with
      | .ok as e => .ok (a :: as) e
      | .fail => .fail
    | .fail => .fail
termination_by (f, 1, n)
end

def dSigsAt (b : ByteArray) : Nat → Nat → List DataVal.Sig → Option (List DataVal.Sig × Nat)
  | 0, i, acc => some (acc.reverse, i)
  | m + 1, i, acc =>
    match dStrAt b i with
    | .fail => none
    | .ok t i =>
      match dVarAt b i with
      | .fail => none
      | .ok k i =>
        match dVarAt b i with
        | .fail => none
        | .ok n i => dSigsAt b m i ((t, k, n) :: acc)

/-- A compact data value at byte `i`; the index after it. -/
def decDataValAt (b : ByteArray) (i : Nat) : Option (DataVal × Nat) :=
  match dVarAt b i with
  | .ok v i =>
    if v = DataVal.formatVersion then
      match dVarAt b i with
      | .ok m i =>
        match dSigsAt b m i [] with
        | some (tb, i) =>
          match decDAt b tb.toArray (b.size - i) i with
          | .ok d e => some (d, e)
          | .fail => none
        | none => none
      | .fail => none
    else none
  | .fail => none

/-- Candidate decoding of a value object: the type from the leading bytes (checked below), the data from
the byte array. `none` whenever anything is unexpected. -/
def decValueCandidate (b : ByteArray) : Option SemObject :=
  -- the type is small: decode it from a prefix window of the list form, then find where it ended by
  -- re-encoding it; the data follows
  let window := (b.extract 0 (min b.size 4096)).bytes
  match decNat window with
  | some (14, r) =>
    match decTy r with
    | some (ty, _) =>
      let hdr := (encNat 14 ++ encTy ty).toByteArray
      if hdr.size ≤ b.size then
        match decDataValAt b hdr.size with
        | some (d, e) => if e = b.size then some (.value ⟨ty, d⟩) else none
        | none => none
      else none
    | none => none
  | _ => none

/-- The semantic object whose canonical encoding is exactly `b`, if there is one.  A candidate (from the
array for a value object, from the list for any other kind) is accepted only when it encodes back to `b`;
`decodeCanonicalBA_spec` says what that means for the specification. -/
def decodeCanonicalBA (b : ByteArray) : Option SemObject :=
  let accept := fun (o : SemObject) => if encObjectBA o == b then some o else none
  match decValueCandidate b with
  | some o => accept o
  | none =>
    match decodeObject b.bytes with
    | some o => accept o
    | none => none

/-- **Accepted means canonical**: the specification's decoder returns the object from the bytes and the
specification's encoder returns the bytes from the object. -/
theorem decodeCanonicalBA_spec {b : ByteArray} {o : SemObject} (h : decodeCanonicalBA b = some o) :
    decodeObject b.bytes = some o ∧ encObject o = b.bytes := by
  have key : ∀ o' : SemObject, (if encObjectBA o' == b then some o' else none) = some o →
      decodeObject b.bytes = some o ∧ encObject o = b.bytes := by
    intro o' h'
    split at h'
    · next hb =>
      have e : o' = o := Option.some.inj h'
      subst e
      have hb' : encObjectBA o' = b := by simpa using hb
      have hbytes : encObject o' = b.bytes := by rw [← hb', encObjectBA_bytes]
      exact ⟨by rw [← hbytes]; exact decodeObject_encObject o', hbytes⟩
    · contradiction
  unfold decodeCanonicalBA at h
  cases hc : decValueCandidate b with
  | some o' => rw [hc] at h; exact key o' h
  | none =>
    rw [hc] at h
    cases hd : decodeObject b.bytes with
    | some o' => rw [hd] at h; have := key o' h; rw [hd] at this; exact this
    | none => rw [hd] at h; contradiction

/-! ## Data values given as bytes (the JSON API carries them as hex of their compact encoding) -/

/-- `DataVal.decode` of a byte array: a candidate decoded from the array and accepted when it encodes back to
the array (`DataVal.decode_encode`); otherwise the specification's decoder on the list. -/
def decodeDataBA (b : ByteArray) : Option DataVal :=
  match decDataValAt b 0 with
  | some (d, _) => if encodeBA d ByteArray.empty == b then some d else DataVal.decode b.bytes
  | none => DataVal.decode b.bytes

theorem decodeDataBA_eq (b : ByteArray) : decodeDataBA b = DataVal.decode b.bytes := by
  unfold decodeDataBA
  cases h : decDataValAt b 0 with
  | none => rfl
  | some p =>
    obtain ⟨d, e⟩ := p
    simp only
    split
    · next hb =>
      have hb' : encodeBA d ByteArray.empty = b := by simpa using hb
      have : DataVal.encode d = b.bytes := by
        rw [← hb', encodeBA_bytes]; simp [ByteArray.bytes]
      rw [← this, DataVal.decode_encode]
    · rfl

/-- `DataVal.encode`, as a byte array. -/
def encodeDataBA (d : DataVal) : ByteArray := encodeBA d ByteArray.empty

theorem encodeDataBA_bytes (d : DataVal) : (encodeDataBA d).bytes = DataVal.encode d := by
  simp [encodeDataBA, encodeBA_bytes, ByteArray.bytes]

end Noema.Fast
